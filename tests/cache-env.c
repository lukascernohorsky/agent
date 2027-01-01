/* SPDX-License-Identifier: Apache-2.0 */
/* Test-only launcher: run the adjacent built agent with an explicitly empty
 * cache option. Fixed local arguments; no external provider is contacted. */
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

int main(int argc, char **argv)
{
    if(argc!=3 || (strcmp(argv[1],"ollama") && strcmp(argv[1],"llama"))) return 125;
#ifdef _WIN32
    WCHAR path[32768], value[2], command[128];
    DWORD n=GetModuleFileNameW(NULL,path,(DWORD)(sizeof(path)/sizeof(path[0])));
    if(!n || n>=sizeof(path)/sizeof(path[0])) return 125;
    WCHAR *name=wcsrchr(path,L'\\');
    if(!name || (size_t)(name-path)+sizeof(L"\\agent.exe")/sizeof(WCHAR)>sizeof(path)/sizeof(path[0])) return 125;
    wcscpy(name,L"\\agent.exe");
    if(!SetEnvironmentVariableW(L"AGENT_CACHE_DETAILS",L"")) return 125;
    SetLastError(ERROR_SUCCESS);
    if(GetEnvironmentVariableW(L"AGENT_CACHE_DETAILS",value,2)!=0 || GetLastError()!=ERROR_SUCCESS) return 125;
    /* argv[0] is irrelevant to the program; the absolute application path
     * is supplied separately and native inherited handles retain Tcl IO. */
    wcscpy(command,!strcmp(argv[1],"ollama") ?
        L"agent.exe ollama http://127.0.0.1:1/no-chat abc --interactive" :
        L"agent.exe llama http://127.0.0.1:1/no-chat abc --interactive");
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
    if(setenv("AGENT_CACHE_DETAILS","",1)!=0) return 125;
    char *args[]={argv[2],argv[1],"http://127.0.0.1:1/no-chat","abc","--interactive",NULL};
    execv(args[0],args);
    perror("execv");
    return 125;
#endif
}
