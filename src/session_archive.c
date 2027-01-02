/* SPDX-License-Identifier: Apache-2.0 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif
#include "session_archive.h"
#include <stdint.h>
#include <stdlib.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#ifdef _WIN32
#include <io.h>
#else
#include <unistd.h>
#endif
static const unsigned char magic[8]={'A','G','S','E','S','S','1','\n'};
static int provider_byte(const char *provider)
{
    if(!provider) return 0;
    if(!strcmp(provider,"ollama")) return 'O';
    if(!strcmp(provider,"llama")) return 'L';
    return 0;
}
static size_t model_size(const char *model)
{
    if(!model) return 0;
    size_t n=0;
    while(n<=AGENT_ARCHIVE_MODEL_MAX && model[n]) ++n;
    return n<=AGENT_ARCHIVE_MODEL_MAX?n:0;
}
static int put_bytes(FILE *f,const void *p,size_t n)
{return fwrite(p,1,n,f)==n?0:-1;}
static int get_bytes(FILE *f,void *p,size_t n)
{return fread(p,1,n,f)==n?0:-1;}
static int put_u32(FILE *f,uint32_t n)
{
    unsigned char b[4];
    for(size_t i=0;i<4;i++) b[i]=(unsigned char)(n>>(24-8*i));
    return put_bytes(f,b,sizeof b);
}
static int get_u32(FILE *f,uint32_t *n)
{
    unsigned char b[4];
    if(get_bytes(f,b,sizeof b)) return -1;
    *n=0;
    for(size_t i=0;i<4;i++) *n=(*n<<8)|b[i];
    return 0;
}
static int valid_archive_session(const agent_session *s)
{
    if(agent_session_validate(s)) return 0;
    for(size_t i=0;i<s->count;i+=2) {
        agent_session_entry e=s->entries[i];
        if(memchr(s->bytes+e.offset,0,e.length)) return 0;
    }
    return 1;
}
size_t agent_archive_size(const agent_session *s,const char *provider,const char *model)
{
    size_t m=model_size(model);
    if(!provider_byte(provider) || !m || !valid_archive_session(s)) return 0;
    return sizeof magic+1u+4u+m+4u+4u*s->count+s->used;
}
agent_archive_result agent_archive_write(FILE *f,const agent_session *s,
    const char *provider,const char *model)
{
    size_t m=model_size(model);
    int id=provider_byte(provider);
    if(!f || !id || !m || !valid_archive_session(s)) return AGENT_ARCHIVE_INVALID;
    if(put_bytes(f,magic,sizeof magic) || fputc(id,f)==EOF ||
       put_u32(f,(uint32_t)m) || put_bytes(f,model,m) || put_u32(f,(uint32_t)s->count))
        return AGENT_ARCHIVE_IO;
    for(size_t i=0;i<s->count;i++) {
        agent_session_entry e=s->entries[i];
        if(put_u32(f,(uint32_t)e.length) || put_bytes(f,s->bytes+e.offset,e.length))
            return AGENT_ARCHIVE_IO;
    }
    return AGENT_ARCHIVE_OK;
}
/* Parse into caller-owned scratch, which is not the active session. */
static agent_archive_result parse(FILE *f,agent_session *next,
    const char *provider,const char *model)
{
    size_t wanted=model_size(model);
    int id=provider_byte(provider);
    if(!f || !id || !wanted) return AGENT_ARCHIVE_INVALID;
    unsigned char found[sizeof magic],saved_model[AGENT_ARCHIVE_MODEL_MAX];
    uint32_t m=0,count=0;
    if(get_bytes(f,found,sizeof found)) return ferror(f)?AGENT_ARCHIVE_IO:AGENT_ARCHIVE_INVALID;
    if(memcmp(found,magic,sizeof magic)) return AGENT_ARCHIVE_INVALID;
    int saved_provider=fgetc(f);
    if(saved_provider!='O' && saved_provider!='L') return ferror(f)?AGENT_ARCHIVE_IO:AGENT_ARCHIVE_INVALID;
    if(get_u32(f,&m)) return ferror(f)?AGENT_ARCHIVE_IO:AGENT_ARCHIVE_INVALID;
    if(!m || m>AGENT_ARCHIVE_MODEL_MAX) return AGENT_ARCHIVE_INVALID;
    if(get_bytes(f,saved_model,m)) return ferror(f)?AGENT_ARCHIVE_IO:AGENT_ARCHIVE_INVALID;
    if(memchr(saved_model,0,m)) return AGENT_ARCHIVE_INVALID;
    if(saved_provider!=id || wanted!=m || memcmp(saved_model,model,m)) return AGENT_ARCHIVE_IDENTITY;
    if(get_u32(f,&count)) return ferror(f)?AGENT_ARCHIVE_IO:AGENT_ARCHIVE_INVALID;
    if(count>AGENT_SESSION_MESSAGES || count%2u) return AGENT_ARCHIVE_INVALID;
    for(uint32_t i=0;i<count;i++) {
        uint32_t n=0;
        if(get_u32(f,&n)) return ferror(f)?AGENT_ARCHIVE_IO:AGENT_ARCHIVE_INVALID;
        if(n>AGENT_SESSION_BYTES-next->used || (!(i%2u) && !n)) return AGENT_ARCHIVE_INVALID;
        if(get_bytes(f,next->bytes+next->used,n)) return ferror(f)?AGENT_ARCHIVE_IO:AGENT_ARCHIVE_INVALID;
        next->entries[next->count++]=(agent_session_entry){next->used,n};
        next->used+=n;
    }
    if(fgetc(f)!=EOF) return AGENT_ARCHIVE_INVALID;
    if(ferror(f)) return AGENT_ARCHIVE_IO;
    return valid_archive_session(next)?AGENT_ARCHIVE_OK:AGENT_ARCHIVE_INVALID;
}
agent_archive_result agent_archive_read(FILE *f,agent_session *out,
    const char *provider,const char *model)
{
    if(!out) return AGENT_ARCHIVE_INVALID;
    agent_session *next=calloc(1,sizeof *next);
    if(!next) return AGENT_ARCHIVE_IO;
    agent_archive_result r=parse(f,next,provider,model);
    if(r==AGENT_ARCHIVE_OK) *out=*next;
    free(next);
    return r;
}
static int valid_path(const char *path)
{
    if(!path || !*path) return 0;
    size_t n=0;
    while(n<=AGENT_ARCHIVE_PATH_MAX && path[n]) ++n;
    return n<=AGENT_ARCHIVE_PATH_MAX;
}
agent_archive_result agent_archive_save(const char *path,const agent_session *s,
    const char *provider,const char *model)
{
    if(!valid_path(path) || !provider_byte(provider) || !model_size(model) || !valid_archive_session(s))
        return AGENT_ARCHIVE_INVALID;
#ifdef _WIN32
    int fd=_open(path,_O_WRONLY|_O_CREAT|_O_EXCL|_O_BINARY|_O_NOINHERIT,_S_IREAD|_S_IWRITE);
#else
    int fd=open(path,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC,0600);
#endif
    if(fd<0) return errno==EEXIST?AGENT_ARCHIVE_EXISTS:AGENT_ARCHIVE_IO;
#ifdef _WIN32
    FILE *f=_fdopen(fd,"wb");
    if(!f) {_close(fd);return AGENT_ARCHIVE_IO;}
#else
    FILE *f=fdopen(fd,"wb");
    if(!f) {close(fd);return AGENT_ARCHIVE_IO;}
#endif
    agent_archive_result r=agent_archive_write(f,s,provider,model);
    if(fclose(f)) r=AGENT_ARCHIVE_IO;
    return r;
}
agent_archive_result agent_archive_load(const char *path,agent_session *out,
    const char *provider,const char *model)
{
    if(!valid_path(path) || !out || !provider_byte(provider) || !model_size(model)) return AGENT_ARCHIVE_INVALID;
#ifdef _WIN32
    int fd=_open(path,_O_RDONLY|_O_BINARY|_O_NOINHERIT);
    struct _stat64 st;
    if(fd<0) return AGENT_ARCHIVE_IO;
    if(_fstat64(fd,&st) || (st.st_mode&_S_IFMT)!=_S_IFREG) {_close(fd);return AGENT_ARCHIVE_INVALID;}
    FILE *f=_fdopen(fd,"rb");
    if(!f) {_close(fd);return AGENT_ARCHIVE_IO;}
#else
    int fd=open(path,O_RDONLY|O_NONBLOCK|O_CLOEXEC);
    struct stat st;
    if(fd<0) return AGENT_ARCHIVE_IO;
    if(fstat(fd,&st) || !S_ISREG(st.st_mode)) {close(fd);return AGENT_ARCHIVE_INVALID;}
    FILE *f=fdopen(fd,"rb");
    if(!f) {close(fd);return AGENT_ARCHIVE_IO;}
#endif
    agent_session *next=calloc(1,sizeof *next);
    if(!next) {fclose(f);return AGENT_ARCHIVE_IO;}
    agent_archive_result r=parse(f,next,provider,model);
    if(fclose(f)) r=AGENT_ARCHIVE_IO;
    if(r==AGENT_ARCHIVE_OK) *out=*next;
    free(next);
    return r;
}
