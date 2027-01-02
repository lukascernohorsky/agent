/* SPDX-License-Identifier: Apache-2.0 */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
/* Native headers expose these required descriptor-safe interfaces only
 * with their platform feature namespace enabled under strict C17. */
#if defined(__NetBSD__) && !defined(_NETBSD_SOURCE)
#define _NETBSD_SOURCE 1
#endif
#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)
#define _DARWIN_C_SOURCE 1
#endif
#endif
#include "workspace.h"
#include <stdio.h>
#include <string.h>
#ifndef _WIN32
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#define WS_PATH_MAX 4096u
#define WS_DEPTH_MAX 64u
#define WS_ENTRY_MAX 256u
#define WS_BYTES_MAX 1048576u
#define WS_ROWS_MAX 20000u

static int fail(const char *message)
{
    fprintf(stderr,"Workspace: %s\n",message);
    return 2;
}

/* Walk from a previously opened directory. No path normalization or
 * following symlinks, including components of the explicitly chosen root.
 * The caller owns the returned descriptor, even when a name is renamed. */
static int walk(int fd, const char *path, int file)
{
    size_t length=strlen(path),depth=0;
    if(length>WS_PATH_MAX || (!length && file)) goto invalid;
    if(!length) return fd;
    const char *p=path;
    while(*p) {
        const char *slash=strchr(p,'/');
        size_t n=slash?(size_t)(slash-p):strlen(p);
        if(!n || ++depth>WS_DEPTH_MAX || (n==1 && p[0]=='.') ||
            (n==2 && p[0]=='.' && p[1]=='.') || (slash && !slash[1]))
            goto invalid;
        char component[WS_PATH_MAX+1];
        memcpy(component,p,n);component[n]='\0';
        int flags=O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK;
        int leaf=file && !slash;
        struct stat before,after;
        if(leaf) {
            /* Refuse non-regular entries before opening; verify the
             * opened descriptor again before reading a single byte. */
            if(fstatat(fd,component,&before,AT_SYMLINK_NOFOLLOW)!=0 ||
                !S_ISREG(before.st_mode)) goto invalid;
        } else flags|=O_DIRECTORY;
        int next=openat(fd,component,flags);
        if(next<0) goto invalid;
        if(leaf && (fstat(next,&after)!=0 || !S_ISREG(after.st_mode) ||
            before.st_dev!=after.st_dev || before.st_ino!=after.st_ino)) {
            close(next);goto invalid;
        }
        close(fd);fd=next;
        if(!slash) return fd;
        p=slash+1;
    }
invalid:
    close(fd);return -1;
}

static int selected_root(const char *path)
{
    if(path[0]!='/' || strlen(path)>WS_PATH_MAX) return -1;
    int fd=open("/",O_RDONLY|O_DIRECTORY|O_CLOEXEC);
    if(fd<0) return -1;
    return walk(fd,path+1,0);
}

/* Listing output is an escaped byte representation, not a command or
 * shell syntax. Newlines and control bytes in names cannot forge rows. */
static void name_output(const char *name)
{
    for(const unsigned char *p=(const unsigned char *)name;*p;++p) {
        if(*p>=32 && *p<=126 && *p!='\\') putchar(*p);
        else printf("\\x%02X",(unsigned)*p);
    }
}
static int list_directory(int fd)
{
    DIR *dir=fdopendir(fd);
    if(!dir) {close(fd);return fail("cannot enumerate directory");}
    size_t count=0;int status=0;
    /* Read at most 256 entries plus one probe (plus dot entries). */
    for(;;) {
        errno=0;
        struct dirent *entry=readdir(dir);
        if(!entry) {if(errno) status=fail("directory enumeration failed");break;}
        const char *name=entry->d_name;
        if(!strcmp(name,".") || !strcmp(name,"..")) continue;
        if(count==WS_ENTRY_MAX) {
            fputs("Workspace: listing limited to 256 entries\n",stderr);
            status=3;break;
        }
        struct stat s;
        const char *kind="unavailable";
        if(fstatat(dirfd(dir),name,&s,AT_SYMLINK_NOFOLLOW)==0) {
            kind=S_ISREG(s.st_mode)?"file":S_ISDIR(s.st_mode)?"directory":
                S_ISLNK(s.st_mode)?"symlink":"unsupported";
        }
        if(strlen(name)>WS_PATH_MAX) {status=fail("directory entry exceeds path limit");break;}
        printf("%s\t",kind);name_output(name);putchar('\n');++count;
    }
    if(closedir(dir)!=0 || fflush(stdout)!=0 || ferror(stdout)) return fail("listing incomplete");
    return status;
}

/* Decode strictly, rejecting overlong, surrogate and out-of-range values. */
static size_t scalar(const unsigned char *p,size_t n,uint32_t *value)
{
    uint32_t v=p[0];size_t k=1;
    if(v>=0xc2 && v<=0xdf) {v&=31;k=2;}
    else if(v>=0xe0 && v<=0xef) {v&=15;k=3;}
    else if(v>=0xf0 && v<=0xf4) {v&=7;k=4;}
    else if(v>=0x80) return 0;
    if(k>n) return 0;
    for(size_t i=1;i<k;++i) {
        if((p[i]&0xc0)!=0x80) return 0;
        v=(v<<6)|(p[i]&63);
    }
    if((k==2 && v<0x80) || (k==3 && v<0x800) ||
        (k==4 && v<0x10000) || (v>=0xd800 && v<=0xdfff) ||
        v>0x10ffff || !v) return 0;
    *value=v;return k;
}
static int preview_file(int fd)
{
    struct stat before,after;
    if(fstat(fd,&before)!=0 || !S_ISREG(before.st_mode) || before.st_size<0 ||
        (uintmax_t)before.st_size>WS_BYTES_MAX) {
        close(fd);return fail("select a regular file of at most 1 MiB");
    }
    unsigned char *bytes=malloc(WS_BYTES_MAX+1u);
    if(!bytes) {close(fd);return fail("preview allocation failed");}
    size_t used=0;int result=2;
    const char *message="preview read failed";
    while(used<WS_BYTES_MAX+1u) {
        ssize_t n=read(fd,bytes+used,WS_BYTES_MAX+1u-used);
        if(n<0 && errno==EINTR) continue;
        if(n<0) goto done;
        if(!n) break;
        used+=(size_t)n;
    }
    if(used>WS_BYTES_MAX) {message="file exceeds 1 MiB";goto done;}
    if(fstat(fd,&after)!=0 || after.st_size!=before.st_size ||
        (uintmax_t)before.st_size!=used || before.st_mtime!=after.st_mtime ||
        before.st_ctime!=after.st_ctime) {message="file changed during preview";goto done;}
    size_t lines=used && bytes[used-1]!='\n'?1:0;
    for(size_t i=0;i<used;) {
        uint32_t v;size_t k=scalar(bytes+i,used-i,&v);
        if(!k) {message="file is not NUL-free UTF-8 text";goto done;}
        if(v=='\n' && ++lines>WS_ROWS_MAX) {message="file exceeds 20000 logical rows";goto done;}
        i+=k;
    }
    /* Render only after validation. Escape control characters, except LF,
     * and escape directional format controls instead of interpreting them. */
    for(size_t i=0;i<used;) {
        uint32_t v;size_t k=scalar(bytes+i,used-i,&v);
        if(v=='\\') fputs("\\\\",stdout);
        else if(v=='\t') fputs("\\t",stdout);
        else if(v=='\r') fputs("\\r",stdout);
        else if((v<32 && v!='\n') || (v>=127 && v<=159) ||
            (v>=0x202a && v<=0x202e) || (v>=0x2066 && v<=0x2069) ||
            v==0x061c || v==0x200e || v==0x200f)
            printf("\\u{%04X}",(unsigned)v);
        else if(fwrite(bytes+i,1,k,stdout)!=k) {message="preview output failed";goto done;}
        i+=k;
    }
    if(fflush(stdout)!=0 || ferror(stdout)) {message="preview output failed";goto done;}
    result=0;
done:
    free(bytes);
    if(close(fd)!=0 && result==0) {message="preview close failed";result=2;}
    return result?fail(message):0;
}
#endif

int agent_workspace(int argc,char **argv)
{
#ifdef _WIN32
    (void)argc;(void)argv;
    fputs("Workspace: native read-only workspace is unavailable on Windows\n",stderr);
    return 2;
#else
    int file=argc==3 && !strcmp(argv[0],"preview");
    int list=(argc==2 || argc==3) && !strcmp(argv[0],"list");
    if(!list && !file)
        return fail("usage: agent --workspace list ABS_ROOT [REL_DIR] | preview ABS_ROOT REL_FILE");
    int fd=selected_root(argv[1]);
    if(fd<0) return fail("select an absolute directory without symbolic links");
    if(argc==3) {
        if(!argv[2][0] || argv[2][0]=='/') {close(fd);return fail("use a nonempty relative path");}
        fd=walk(fd,argv[2],file);
        if(fd<0) return fail("invalid or unavailable workspace path");
    }
    return file?preview_file(fd):list_directory(fd);
#endif
}


/* Internal frontend protocol: hex arguments cannot be interpreted as
 * Tcl pipeline operators or redirects. Decode only bounded non-NUL paths;
 * the normal native workspace dispatcher enforces the same path rules. */
#ifndef _WIN32
static int hex_value(unsigned char c)
{
    if(c>='0' && c<='9') return c-'0';
    if(c>='a' && c<='f') return c-'a'+10;
    if(c>='A' && c<='F') return c-'A'+10;
    return -1;
}
static int wire_path(const char *hex,char path[WS_PATH_MAX+1])
{
    size_t n=strlen(hex);
    if(!n || n%2 || n>2*WS_PATH_MAX) return 0;
    for(size_t i=0;i<n;i+=2) {
        int a=hex_value((unsigned char)hex[i]),b=hex_value((unsigned char)hex[i+1]);
        if(a<0 || b<0 || (!a && !b)) return 0;
        path[i/2]=(char)(a*16+b);
    }
    path[n/2]=0;
    return 1;
}
#endif
int agent_workspace_wire(int argc,char **argv)
{
#ifdef _WIN32
    return agent_workspace(argc,argv);
#else
    char root[WS_PATH_MAX+1],relative[WS_PATH_MAX+1];
    if((argc!=2 && argc!=3) ||
        (strcmp(argv[0],"list") && strcmp(argv[0],"preview")) ||
        !wire_path(argv[1],root) ||
        (argc==3 && !wire_path(argv[2],relative)))
        return fail("invalid workspace frontend arguments");
    char *args[]={argv[0],root,relative};
    return agent_workspace(argc,args);
#endif
}
