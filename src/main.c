/* SPDX-License-Identifier: Apache-2.0 */
#include "agent.h"
#include "session.h"
#include "http.h"
#include "llama_provider.h"
#include "ollama_tags.h"
#ifdef AGENT_ENABLE_TOKEN_USAGE
#include "token_usage.h"
#include "context_display.h"
#endif
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <limits.h>
#include <string.h>
typedef struct {ide_provider provider; const char *model; agent_session *session; int history_incomplete; size_t context_capacity, context_reserve;
#ifdef AGENT_ENABLE_TOKEN_USAGE
    libai_token_usage last_usage;
#endif
} client;
#if defined(LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS) || defined(LIBAI_HAVE_LLAMA_GENERATION_OPTIONS)
static int positive_generation_limit(const char *s,size_t *out)
{
    size_t n=0;
    if(!s || !*s) return -1;
    for(;*s;s++) {
        if(*s<'0'||*s>'9'||n>((size_t)INT_MAX-(size_t)(*s-'0'))/10) return -1;
        n=n*10+(size_t)(*s-'0');
    }
    if(!n) return -1;
    *out=n;
    return 0;
}
#endif
static int receive(ide_provider_event e,ide_provider_text t,void *ctx)
{
    if(e==IDE_PROVIDER_DONE) return 0;
    return e==IDE_PROVIDER_CONTENT ? agent_append(ctx,t.data,t.len) : -1;
}
static int ask(void *ctx,const char *text,size_t n,answer *out)
{
    client *c=ctx;
    ide_provider_message msgs[AGENT_SESSION_MESSAGES+1];
    size_t count=0;
    if(c->session) {
        if(c->history_incomplete) {fputs("History incomplete; use /clear to reset\n",stderr); return 1;}
        if(c->session->count % 2 || c->session->count > AGENT_SESSION_MESSAGES-2 ||
           c->session->used > AGENT_SESSION_BYTES ||
           n >= AGENT_SESSION_BYTES-c->session->used) {
            fputs("History full; use /drop or /clear to free space\n",stderr);
            return 1;
        }
        for(size_t i=0;i<c->session->count;i++) {
            const char *data; size_t len;
            if(agent_session_get(c->session,i,&data,&len)) return 1;
            msgs[count++]=(ide_provider_message){i%2?IDE_PROVIDER_ASSISTANT:IDE_PROVIDER_USER,{data,len}};
        }
    }
    msgs[count++]=(ide_provider_message){IDE_PROVIDER_USER,{text,n}};
    ide_provider_request req={.operation=IDE_PROVIDER_CHAT,
        .model={c->model,strlen(c->model)},.messages=msgs,.count=count};
#ifdef AGENT_ENABLE_TOKEN_USAGE
    libai_token_usage usage={0};
    req.usage=&usage;
#endif
    ide_provider_result r=ide_provider_execute(&c->provider,&req,receive,out);
#ifdef AGENT_ENABLE_TOKEN_USAGE
    if(r==IDE_PROVIDER_OK && c->session) {
        c->last_usage=usage;
        if(usage.known & LIBAI_USAGE_INPUT) fprintf(stderr,"Input tokens: %zu\n",usage.input);
        if(usage.known & LIBAI_USAGE_OUTPUT) fprintf(stderr,"Output tokens: %zu\n",usage.output);
        if(c->context_capacity && (usage.known & LIBAI_USAGE_INPUT)) {
            size_t budget=c->context_capacity-c->context_reserve;
            if(usage.input>=budget)
                fputs("Context budget reached; use /trim or /drop before continuing.\n",stderr);
            else if(usage.input>=budget-budget/5)
                fputs("Context warning: at least 80% of input budget used.\n",stderr);
        }
    }
#endif
    if(r!=IDE_PROVIDER_OK) fprintf(stderr,"%s\n",ide_provider_result_message(r));
    if(r==IDE_PROVIDER_OK && c->session &&
       agent_session_append(c->session,text,n,out->data,out->len)) {
        fputs("Response not saved: history full; use /clear to reset\n",stderr);
        c->history_incomplete=1;
    }
    return r!=IDE_PROVIDER_OK;
}
/* Only an explicit /help followed by spaces or tabs selects a local topic. */
static void help_topic(FILE *stream,const char *topic,size_t length)
{
    static const struct { const char *name,*description; } topics[]={
        {"help","/help [COMMAND|all]: list commands, describe one, or show all descriptions."},
        {"history","/history: show complete turns, stored bytes by role and free local storage."},
        {"history-sizes","/history-sizes [N]: list byte counts for all or the newest N complete turns, without content."},
        {"status","/status: show cumulative exit status and stored history completeness."},
        {"context","/context: show diagnostic token budget and stored history; not verified runtime capacity."},
        {"provider","/provider: show configured provider and model without a request."},
        {"trim","/trim BYTES: discard oldest complete turns until the local byte limit is met."},
        {"trim-preview","/trim-preview BYTES: predict byte-limit trimming without changing history."},
        {"keep-turns","/keep-turns N: retain at most the newest N complete turns."},
        {"keep-preview","/keep-preview N: predict turn retention without changing history."},
        {"drop","/drop: discard the oldest complete turn."},
        {"undo","/undo: discard the latest complete turn."},
        {"clear","/clear: reset stored history; earlier exit errors remain."},
        {"quit","/quit: exit using the cumulative session status."},
#ifdef AGENT_ENABLE_TOKEN_USAGE
        {"usage","/usage: report the last measured token usage, when available."}
#else
        {"usage","/usage: token usage support is not compiled in."}
#endif
    };
    while(length && (*topic==' ' || *topic=='\t')) {++topic;--length;}
    while(length && (topic[length-1]==' ' || topic[length-1]=='\t')) --length;
    if(length && *topic=='/') {++topic;--length;}
    if(length==3 && !memcmp(topic,"all",3)) {
        for(size_t i=0;i<sizeof topics/sizeof topics[0];++i)
            fprintf(stream,"%s\n",topics[i].description);
        return;
    }
    for(size_t i=0;i<sizeof topics/sizeof topics[0];++i) {
        if(strlen(topics[i].name)==length && !memcmp(topic,topics[i].name,length)) {
            fprintf(stream,"%s\n",topics[i].description);
            return;
        }
    }
    fputs("Unknown help topic; use /help to list local commands.\n",stream);
}
/* Display only the requested suffix, preserving the original turn numbers. */
static void history_sizes(const agent_session *session,size_t limit)
{
    if(agent_session_validate(session)) {fputs("History unavailable\n",stderr);return;}
    size_t turns=session->count/2;
    if(!turns) {fputs("History turn sizes: no complete turns\n",stderr);return;}
    if(!limit) {fputs("History turn sizes: none requested\n",stderr);return;}
    size_t first=turns>limit?turns-limit:0;
    fputs("History turn sizes (oldest first; bytes, not tokens):\n",stderr);
    for(size_t i=first;i<turns;++i) {
        size_t u,a;
        if(agent_session_turn_sizes(session,i,&u,&a)) break;
        fprintf(stderr,"Turn %zu: user %zu, assistant %zu, total %zu bytes\n",i+1,u,a,u+a);
    }
}
int main(int argc,char **argv)
{
    static char prompt[AGENT_LIMIT+1],response[AGENT_LIMIT];
    if(argc==2 && !strcmp(argv[1],"--version")) {puts("agent 0.1.0-dev");return 0;}
    if(argc==2 && !strcmp(argv[1],"--help-commands")) {help_topic(stdout,"all",3);return 0;}
    if(argc==2 && !strcmp(argv[1],"--help")) {
        puts("Usage: agent ollama|llama FULL_CHAT_URL MODEL [--interactive] < prompt.txt");
        puts("       agent --help | --help-commands | --version");
        puts("Read a single prompt from stdin, or use --interactive for line-oriented conversations.");
        puts("Interactive commands: /help /history /drop /undo /clear /quit /context /trim BYTES /provider /trim-preview BYTES /history-sizes [N] /keep-turns N /keep-preview N /status");
#ifdef AGENT_ENABLE_TOKEN_USAGE
        puts("                      /usage");
#endif
        puts("Use /help COMMAND for a local description, or /help all for every description.");
        puts("Optional settings: AGENT_CONTEXT_TOKENS, AGENT_CONTEXT_RESERVE.");
#ifdef LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS
        puts("Ollama generation options: AGENT_OLLAMA_NUM_CTX, AGENT_OLLAMA_NUM_PREDICT.");
#else
        puts("Ollama generation options unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_LLAMA_GENERATION_OPTIONS
        puts("llama generation options: AGENT_LLAMA_MAX_TOKENS.");
#else
        puts("llama generation options unavailable in this libai build.");
#endif
        return 0;
    }
    int interactive=argc==5 && !strcmp(argv[4],"--interactive");
    if((argc!=4 && !interactive) || (strcmp(argv[1],"ollama") && strcmp(argv[1],"llama")) ||
        !*argv[2] || !*argv[3]) {
        fputs("Usage: agent ollama|llama FULL_CHAT_URL MODEL [--interactive] < prompt.txt\n",stderr);
        return 2;
    }
    size_t context_capacity=0;
    const char *configured=getenv("AGENT_CONTEXT_TOKENS");
    if(configured) {
        for(const char *p=configured;*p;p++) {
            if(*p<'0'||*p>'9'||context_capacity>(SIZE_MAX-(size_t)(*p-'0'))/10) {
                fputs("Invalid AGENT_CONTEXT_TOKENS\n",stderr);return 2;
            }
            context_capacity=context_capacity*10+(size_t)(*p-'0');
        }
        if(!context_capacity) {fputs("Invalid AGENT_CONTEXT_TOKENS\n",stderr);return 2;}
    }
    size_t context_reserve=0;
    const char *reserve=getenv("AGENT_CONTEXT_RESERVE");
    if(reserve) {
        if(!*reserve) {fputs("Invalid AGENT_CONTEXT_RESERVE\n",stderr);return 2;}
        for(const char *p=reserve;*p;p++) {
            if(*p<'0'||*p>'9'||context_reserve>(SIZE_MAX-(size_t)(*p-'0'))/10) {
                fputs("Invalid AGENT_CONTEXT_RESERVE\n",stderr);return 2;
            }
            context_reserve=context_reserve*10+(size_t)(*p-'0');
        }
        if(!context_capacity || context_reserve>=context_capacity) {
            fputs("Context reserve requires a larger configured capacity\n",stderr);return 2;
        }
    }
    size_t requested_ctx=0,requested_predict=0;
    const char *ctx_option=getenv("AGENT_OLLAMA_NUM_CTX");
    const char *predict_option=getenv("AGENT_OLLAMA_NUM_PREDICT");
    if(ctx_option || predict_option) {
        if(strcmp(argv[1],"ollama")) {
            fputs("Ollama generation settings require provider ollama\n",stderr);
            return 2;
        }
#ifdef LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS
        if(ctx_option && positive_generation_limit(ctx_option,&requested_ctx)) {
            fputs("Invalid AGENT_OLLAMA_NUM_CTX\n",stderr); return 2;
        }
        if(predict_option && positive_generation_limit(predict_option,&requested_predict)) {
            fputs("Invalid AGENT_OLLAMA_NUM_PREDICT\n",stderr); return 2;
        }
#else
        fputs("Ollama generation settings require a newer libai build\n",stderr);
        return 2;
#endif
    }
    size_t requested_llama_max=0;
    const char *llama_option=getenv("AGENT_LLAMA_MAX_TOKENS");
    if(llama_option) {
        if(strcmp(argv[1],"llama")) {
            fputs("llama generation settings require provider llama\n",stderr);
            return 2;
        }
#ifdef LIBAI_HAVE_LLAMA_GENERATION_OPTIONS
        if(positive_generation_limit(llama_option,&requested_llama_max)) {
            fputs("Invalid AGENT_LLAMA_MAX_TOKENS\n",stderr); return 2;
        }
#else
        fputs("llama generation settings require a newer libai build\n",stderr);
        return 2;
#endif
    }
    if(ide_http_init()) return 1;
    ide_ollama_config o={NULL,120000,argv[2]};
    ide_llama_config l={NULL,120000,argv[2]};
    client c={.provider=strcmp(argv[1],"ollama")?ide_llama_provider(&l):ide_ollama_provider(&o),.model=argv[3],.context_capacity=context_capacity,.context_reserve=context_reserve};
#ifdef LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS
    libai_ollama_generation_config generation={.transport=o,
        .generation={.context_tokens=requested_ctx,.output_tokens=requested_predict}};
    if(requested_ctx || requested_predict) c.provider=libai_ollama_provider_generation(&generation);
#endif
#ifdef LIBAI_HAVE_LLAMA_GENERATION_OPTIONS
    libai_llama_generation_config llama_generation={.transport=l,
        .generation={.output_tokens=requested_llama_max}};
    if(requested_llama_max) c.provider=libai_llama_provider_generation(&llama_generation);
#endif
    static agent_session session;
    c.session=interactive?&session:NULL;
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
            if(n>5 && !memcmp(prompt,"/help",5) && (prompt[5]==' ' || prompt[5]=='\t')) {
                help_topic(stderr,prompt+5,n-5);
                continue;
            }
            if(n==5 && !memcmp(prompt,"/help",5)) {
                fputs("/help /history /drop /undo /clear /quit /context /trim BYTES /provider /trim-preview BYTES /history-sizes [N] /keep-turns N /keep-preview N /status",stderr);
#ifdef AGENT_ENABLE_TOKEN_USAGE
                fputs(" /usage",stderr);
#endif
                fputc('\n',stderr);
                continue;
            }
#ifndef AGENT_ENABLE_TOKEN_USAGE
            if(n==6 && !memcmp(prompt,"/usage",6)) {
                fputs("Token usage support not compiled in\n",stderr);
                continue;
            }
#endif
            if(n==6 && !memcmp(prompt,"/clear",6)) {agent_session_clear(&session);c.history_incomplete=0;
#ifdef AGENT_ENABLE_TOKEN_USAGE
                c.last_usage=(libai_token_usage){0};
#endif
                continue;}
#ifdef AGENT_ENABLE_TOKEN_USAGE
            if(n==6 && !memcmp(prompt,"/usage",6)) {
                if(c.last_usage.known & LIBAI_USAGE_INPUT) fprintf(stderr,"Last input tokens: %zu\n",c.last_usage.input);
                if(c.last_usage.known & LIBAI_USAGE_OUTPUT) fprintf(stderr,"Last output tokens: %zu\n",c.last_usage.output);
                if(!c.last_usage.known) fputs("Token usage unavailable\n",stderr);
                continue;
            }
#endif
            size_t trim_prefix=0;
            int keep_turns=0; /* 1: retain, 2: preview, 3: display sizes */
            if(n>=5 && !memcmp(prompt,"/trim",5) &&
                (n==5 || prompt[5]==' ' || prompt[5]=='\t')) trim_prefix=5;
            else if(n>=13 && !memcmp(prompt,"/trim-preview",13) &&
                (n==13 || prompt[13]==' ' || prompt[13]=='\t')) trim_prefix=13;
            else if(n>=11 && !memcmp(prompt,"/keep-turns",11) &&
                (n==11 || prompt[11]==' ' || prompt[11]=='\t')) {
                trim_prefix=11;
                keep_turns=1;
            } else if(n>=13 && !memcmp(prompt,"/keep-preview",13) &&
                (n==13 || prompt[13]==' ' || prompt[13]=='\t')) {
                trim_prefix=13;
                keep_turns=2;
            } else if(n>14 && !memcmp(prompt,"/history-sizes",14) &&
                (prompt[14]==' ' || prompt[14]=='\t')) {
                trim_prefix=14;
                keep_turns=3;
            }
            if(trim_prefix) {
                size_t limit=0, i=trim_prefix;
                while(i<n && (prompt[i]==' ' || prompt[i]=='\t')) ++i;
                size_t start=i;
                int valid=1;
                while(i<n && prompt[i]>='0' && prompt[i]<='9') {
                    if(limit>(SIZE_MAX-(size_t)(prompt[i]-'0'))/10) {valid=0;break;}
                    limit=limit*10+(size_t)(prompt[i++]-'0');
                }
                if(i==start) valid=0;
                while(i<n && (prompt[i]==' ' || prompt[i]=='\t')) ++i;
                if(i!=n) valid=0;
                if(!valid || limit>(keep_turns?AGENT_SESSION_MESSAGES/2:AGENT_SESSION_BYTES))
                    fputs(keep_turns?"Invalid history turn limit\n":"Invalid history byte limit\n",stderr);
                else if(keep_turns==3) history_sizes(&session,limit);
                else if(keep_turns==2) {
                    size_t turns,retained;
                    if(agent_session_keep_preview(&session,limit,&turns,&retained))
                        fputs("History keep preview failed\n",stderr);
                    else fprintf(stderr,"History keep preview: %zu turns would be removed, %zu bytes would remain (unchanged)\n",turns,retained);
                }
                else if(keep_turns) {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                    size_t before=session.count;
#endif
                    if(agent_session_keep_turns(&session,limit))
                        fputs("History keep-turns failed\n",stderr);
                    else {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                        if(before!=session.count) c.last_usage=(libai_token_usage){0};
#endif
                        fprintf(stderr,"History retained: %zu bytes, %zu turns\n",session.used,session.count/2);
                    }
                }
                else if(trim_prefix==13) {
                    size_t turns,retained;
                    if(agent_session_trim_preview(&session,limit,&turns,&retained))
                        fputs("History trim preview failed\n",stderr);
                    else fprintf(stderr,"History trim preview: %zu turns would be removed, %zu bytes would remain (unchanged)\n",turns,retained);
                }
                else if(agent_session_trim(&session,limit)) fputs("History trim failed\n",stderr);
                else {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                    c.last_usage=(libai_token_usage){0};
#endif
                    fprintf(stderr,"History retained: %zu bytes, %zu turns\n",session.used,session.count/2);
                }
                continue;
            }
            if(n==9 && !memcmp(prompt,"/provider",9)) {
                fprintf(stderr,"Provider: %s\nModel: %s\n",argv[1],c.model);
                fputs("Chat endpoint: configured (not verified)\n"
                    "Model listing endpoint: not configured\n"
                    "CLI request mode: chat (non-streaming)\n",stderr);
                if(!strcmp(argv[1],"ollama")) {
                    if(requested_ctx) fprintf(stderr,"Requested Ollama num_ctx: %zu (not verified)\n",requested_ctx);
                    else fputs("Requested Ollama num_ctx: server default\n",stderr);
                    if(requested_predict) fprintf(stderr,"Requested Ollama num_predict: %zu (not verified)\n",requested_predict);
                    else fputs("Requested Ollama num_predict: server default\n",stderr);
                } else {
                    if(requested_llama_max) fprintf(stderr,"Requested llama max_tokens: %zu (not verified)\n",requested_llama_max);
                    else fputs("Requested llama max_tokens: server default\n",stderr);
                }
                continue;
            }
            if(n==7 && !memcmp(prompt,"/status",7)) {
                fprintf(stderr,"Session exit status so far: %d (%s)\n",status,
                    status==2?"invalid input":status==1?"request failed":"clean");
                if(c.history_incomplete)
                    fputs("History state: incomplete; use /clear to reset\n",stderr);
                else
                    fputs("History state: complete\n",stderr);
                fprintf(stderr,"Complete turns in memory: %zu; %zu bytes\n",
                    session.count/2,session.used);
                continue;
            }
            if(n==8 && !memcmp(prompt,"/context",8)) {
                fprintf(stderr,"History storage: %zu/%zu bytes\n",session.used,(size_t)AGENT_SESSION_BYTES);
                if(context_capacity) fprintf(stderr,"Configured context capacity: %zu tokens (not verified)\n",context_capacity);
                else fputs("Model context capacity: unknown\n",stderr);
                if(context_capacity) fprintf(stderr,"Reserved output: %zu tokens; input budget: %zu tokens\n",context_reserve,context_capacity-context_reserve);
                int request_unverified=requested_ctx!=0;
#if defined(AGENT_ENABLE_TOKEN_USAGE) && defined(LIBAI_HAVE_CONTEXT_REPORT)
                libai_context_report runtime_report;
                if (!agent_runtime_context_report(requested_ctx,0,c.last_usage,context_reserve,&runtime_report))
                    request_unverified=runtime_report.runtime_status==LIBAI_RUNTIME_REQUESTED;
#endif
                fprintf(stderr,"Runtime context capacity: unknown%s\n",
                    request_unverified?" (requested limit not verified)":"");
#ifdef AGENT_ENABLE_TOKEN_USAGE
                if(c.last_usage.known & LIBAI_USAGE_INPUT) {
                    fprintf(stderr,"Last measured input: %zu tokens\n",c.last_usage.input);
                    if(context_capacity && c.last_usage.input>=context_capacity-context_reserve)
                        fputs("Last input reached configured budget; consider /drop or /clear\n",stderr);
                }
                if((c.last_usage.known & (LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT)) ==
                   (LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT) &&
                   c.last_usage.output<=SIZE_MAX-c.last_usage.input)
                    fprintf(stderr,"Last measured total: %zu tokens (not next request size)\n",c.last_usage.input+c.last_usage.output);
                unsigned percent;
                if (!agent_context_occupancy(c.last_usage,context_capacity,context_reserve,&percent))
                    fprintf(stderr,"Last measured input budget used: %u%% (configured diagnostic budget; not next request size)\n",percent);
                else fputs("Last measured input budget used: unknown\n",stderr);
                size_t remaining;
                if (!agent_context_remaining(c.last_usage,context_capacity,context_reserve,&remaining))
                    fprintf(stderr,"Last measured input budget remaining: %zu tokens (configured diagnostic budget; not verified)\n",remaining);
                else fputs("Last measured input budget remaining: unknown\n",stderr);
#else
                fputs("Last measured input budget used: unknown (token usage support not compiled in)\n",stderr);
                fputs("Last measured input budget remaining: unknown (token usage support not compiled in)\n",stderr);
#endif
                continue;
            }
            if(n==14 && !memcmp(prompt,"/history-sizes",14)) {
                history_sizes(&session,AGENT_SESSION_MESSAGES/2);
                continue;
            }
            if(n==8 && !memcmp(prompt,"/history",8)) {
                size_t user_bytes,assistant_bytes;
                if(agent_session_role_bytes(&session,&user_bytes,&assistant_bytes))
                    fputs("History unavailable\n",stderr);
                else {
                    fprintf(stderr,"History: %zu turns, %zu bytes; free: %zu turns, %zu bytes\n",session.count/2,session.used,(AGENT_SESSION_MESSAGES-session.count)/2,AGENT_SESSION_BYTES-session.used);
                    fprintf(stderr,"History by role: user %zu bytes; assistant %zu bytes (not tokens)\n",user_bytes,assistant_bytes);
                }
                continue;
            }
            if(n==5 && !memcmp(prompt,"/undo",5)) {
                if(c.history_incomplete) fputs("History incomplete; use /clear to reset\n",stderr);
                else if(agent_session_drop_latest(&session)) fputs("No complete turn to remove\n",stderr);
                else {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                    c.last_usage=(libai_token_usage){0};
#endif
                    fputs("Latest turn removed\n",stderr);
                }
                continue;
            }
            if(n==5 && !memcmp(prompt,"/drop",5)) {
                if(agent_session_drop_oldest(&session)) fputs("No complete turn to remove\n",stderr);
#ifdef AGENT_ENABLE_TOKEN_USAGE
                else c.last_usage=(libai_token_usage){0};
#endif
                continue;
            }
            if(!n) continue;
            if(agent_ask(ask,&c,prompt,n,&result)) {if(!status) status=1;continue;}
            if(fwrite(response,1,result.len,stdout)!=result.len || fputc('\n',stdout)==EOF || fflush(stdout)) {if(!status) status=1;break;}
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
