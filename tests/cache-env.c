/* SPDX-License-Identifier: Apache-2.0 */
/* Test-only launcher. Set one allowlisted option to genuinely present-empty
 * and run the adjacent built agent; only fixed local fixture modes exist. */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#include <wchar.h>
#else
#include <unistd.h>
#endif

static int allowed_option(const char *name)
{
    static const char *const names[]={
        "AGENT_CACHE_DETAILS","AGENT_CONTEXT_TOKENS","AGENT_CONTEXT_RESERVE",
        "AGENT_OLLAMA_NUM_CTX","AGENT_OLLAMA_NUM_PREDICT","AGENT_LLAMA_MAX_TOKENS",
        "AGENT_TEMPERATURE_MILLI","AGENT_TOP_P_MILLI","AGENT_TOP_K","AGENT_SEED",
        "AGENT_RESPONSE_FORMAT","AGENT_STOP_1","AGENT_STOP_2","AGENT_STOP_3","AGENT_STOP_4"
    };
    for(size_t i=0;i<sizeof(names)/sizeof(names[0]);++i)
        if(!strcmp(name,names[i])) return 1;
    return 0;
}
static int local_base(const char *base)
{
    static const char prefix[]="http://127.0.0.1:";
    if(!base || strncmp(base,prefix,sizeof(prefix)-1)) return 0;
    const char *p=base+sizeof(prefix)-1;
    unsigned port=0, digits=0;
    while(*p) {
        if(*p<'0' || *p>'9' || ++digits>5) return 0;
        port=port*10+(unsigned)(*p++-'0');
    }
    return port>0 && port<=65535;
}
int main(int argc, char **argv)
{
    if(argc!=4 || (strcmp(argv[1],"ollama") && strcmp(argv[1],"llama")) ||
        !allowed_option(argv[2])) return 125;
    const char *provider=argv[1], *key=argv[2], *mode=argv[3], *model="abc";
    char endpoint[128];
    int interactive=1;
    if(!strcmp(mode,"local")) {
        strcpy(endpoint,"http://127.0.0.1:1/no-chat");
    } else if(!strcmp(mode,"generation")) {
        strcpy(endpoint,"http://127.0.0.1:1/api/chat");
        model="local-demo";
    } else if(!strcmp(mode,"sampling") || !strcmp(mode,"format") || !strcmp(mode,"stop")) {
        const char *base=getenv("IDE_TEST_ENDPOINT");
        if(!local_base(base)) return 125;
        int n=snprintf(endpoint,sizeof(endpoint),"%s/%s/%s/invalid",base,mode,provider);
        if(n<0 || (size_t)n>=sizeof(endpoint)) return 125;
        interactive=!strcmp(mode,"sampling");
    } else return 125;
#ifdef _WIN32
    WCHAR path[32768], value[2], command[256], wide_key[64];
    DWORD n=GetModuleFileNameW(NULL,path,(DWORD)(sizeof(path)/sizeof(path[0])));
    if(!n || n>=sizeof(path)/sizeof(path[0])) return 125;
    WCHAR *name=wcsrchr(path,L'\\');
    if(!name || (size_t)(name-path)+sizeof(L"\\agent.exe")/sizeof(WCHAR)>sizeof(path)/sizeof(path[0])) return 125;
    wcscpy(name,L"\\agent.exe");
    for(size_t i=0;i<=strlen(key);++i) wide_key[i]=(unsigned char)key[i];
    if(!SetEnvironmentVariableW(wide_key,L"")) return 125;
    SetLastError(ERROR_SUCCESS);
    if(GetEnvironmentVariableW(wide_key,value,2)!=0 || GetLastError()!=ERROR_SUCCESS) return 125;
    /* All fields are fixed ASCII or validated above. The executable's
     * absolute native path is separate from the command line. */
    char ascii[256];
    int length=snprintf(ascii,sizeof(ascii),"agent.exe %s %s %s%s",provider,endpoint,model,interactive?" --interactive":"");
    if(length<0 || (size_t)length>=sizeof(ascii)) return 125;
    for(int i=0;i<=length;++i) command[i]=(unsigned char)ascii[i];
    STARTUPINFOW startup={0};
    PROCESS_INFORMATION process={0};
    startup.cb=sizeof(startup);
    startup.dwFlags=STARTF_USESTDHANDLES;
    startup.hStdInput=GetStdHandle(STD_INPUT_HANDLE);
    startup.hStdOutput=GetStdHandle(STD_OUTPUT_HANDLE);
    startup.hStdError=GetStdHandle(STD_ERROR_HANDLE);
    if(!CreateProcessW(path,command,NULL,NULL,TRUE,0,NULL,NULL,&startup,&process)) return 125;
    CloseHandle(process.hThread);
    DWORD rc=125;
    if(WaitForSingleObject(process.hProcess,INFINITE)==WAIT_OBJECT_0) {
        if(!GetExitCodeProcess(process.hProcess,&rc)) rc=125;
    }
    CloseHandle(process.hProcess);
    return (int)rc;
#else
    /* Tcl invokes the launcher by absolute path; derive its sibling, never
     * accept an arbitrary executable from a fixture argument. */
    const char *slash=strrchr(argv[0],'/');
    if(argv[0][0]!='/' || !slash) return 125;
    size_t dir=(size_t)(slash-argv[0])+1;
    char *path=malloc(dir+sizeof("agent"));
    if(!path) return 125;
    memcpy(path,argv[0],dir);
    memcpy(path+dir,"agent",sizeof("agent"));
    if(setenv(key,"",1)!=0) {free(path);return 125;}
    char *args[]={path,argv[1],endpoint,(char *)model,interactive?"--interactive":NULL,NULL};
    execv(args[0],args);
    perror("execv");
    free(path);
    return 125;
#endif
}
