/* SPDX-License-Identifier: Apache-2.0 */
#include "agent.h"
#include "http.h"
#include "llama_provider.h"
#include "ollama_tags.h"
#include <stdio.h>
#include <string.h>
typedef struct {ide_provider provider; const char *model;} client;
static int receive(ide_provider_event e,ide_provider_text t,void *ctx)
{
    if(e==IDE_PROVIDER_DONE) return 0;
    return e==IDE_PROVIDER_CONTENT ? agent_append(ctx,t.data,t.len) : -1;
}
static int ask(void *ctx,const char *text,size_t n,answer *out)
{
    client *c=ctx;
    ide_provider_message msg={IDE_PROVIDER_USER,{text,n}};
    ide_provider_request req={.operation=IDE_PROVIDER_CHAT,
        .model={c->model,strlen(c->model)},.messages=&msg,.count=1};
    ide_provider_result r=ide_provider_execute(&c->provider,&req,receive,out);
    if(r!=IDE_PROVIDER_OK) fprintf(stderr,"%s\n",ide_provider_result_message(r));
    return r!=IDE_PROVIDER_OK;
}
int main(int argc,char **argv)
{
    static char prompt[AGENT_LIMIT+1],response[AGENT_LIMIT];
    if(argc==2 && !strcmp(argv[1],"--version")) {puts("agent 0.1.0-dev");return 0;}
    int interactive=argc==5 && !strcmp(argv[4],"--interactive");
    if((argc!=4 && !interactive) || (strcmp(argv[1],"ollama") && strcmp(argv[1],"llama")) ||
        !*argv[2] || !*argv[3]) {
        fputs("Usage: agent ollama|llama FULL_CHAT_URL MODEL [--interactive] < prompt.txt\n",stderr);
        return 2;
    }
    if(ide_http_init()) return 1;
    ide_ollama_config o={NULL,120000,argv[2]};
    ide_llama_config l={NULL,120000,argv[2]};
    client c={strcmp(argv[1],"ollama")?ide_llama_provider(&l):ide_ollama_provider(&o),argv[3]};
    answer result={response,0};
    int status=0;
    if(interactive) {
        for (;;) {
            size_t n=0;
            int ch, invalid=0;
            fputs("> ",stderr); fflush(stderr);
            while ((ch=fgetc(stdin))!=EOF && ch!='\n') {
                if(ch==0 || n==AGENT_LIMIT) invalid=1;
                else prompt[n++]=(char)ch;
            }
            if(ferror(stdin)) {status=2;break;}
            if(ch==EOF && !n && !invalid) break;
            if(invalid) {fputs("Invalid input line\n",stderr);status=2;continue;}
            if(n && prompt[n-1]=='\r') --n;
            if(n==5 && !memcmp(prompt,"/quit",5)) break;
            if(!n) continue;
            if(agent_ask(ask,&c,prompt,n,&result)) {status=1;continue;}
            if(fwrite(response,1,result.len,stdout)!=result.len || fputc('\n',stdout)==EOF || fflush(stdout)) {status=1;break;}
        }
    } else {
        size_t n=fread(prompt,1,sizeof prompt,stdin);
        if(ferror(stdin)||!n||n>AGENT_LIMIT||memchr(prompt,0,n)) status=2;
        else if(agent_ask(ask,&c,prompt,n,&result)) status=1;
        else if(fwrite(response,1,result.len,stdout)!=result.len || fflush(stdout)) status=1;
    }
    ide_http_cleanup();
    return status;
}
