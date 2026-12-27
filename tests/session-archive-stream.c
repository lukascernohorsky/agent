/* SPDX-License-Identifier: Apache-2.0 */
/* Qualify the exact installed libai stream adapter against the same saved
 * archive that the native non-streaming Agent resumes. No product stream
 * mode or new provider operation is enabled by this test. */
#include "agent.h"
#include "session_archive.h"
#include "http.h"
#include "llama_provider.h"
#include "ollama_tags.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"Archive stream control failed at line %d\n",__LINE__);return 1;}}while(0)
typedef struct {answer output; unsigned done;} collector;
static int sink(ide_provider_event e,ide_provider_text text,void *arg)
{
    collector *c=arg;
    if(c->done) return -1;
    if(e==IDE_PROVIDER_DONE) {
        if(text.data || text.len) return -1;
        c->done=1;return 0;
    }
    if(e!=IDE_PROVIDER_CONTENT) return -1;
    return agent_append(&c->output,text.data,text.len);
}
static int isolated(const char *url)
{
    const char prefix[]="http://127.0.0.1:";
    if(strncmp(url,prefix,sizeof prefix-1)) return 0;
    url+=sizeof prefix-1;
    unsigned port=0;
    for(;*url;url++) {
        if(*url<'0'||*url>'9'||port>(65535u-(unsigned)(*url-'0'))/10u) return 0;
        port=port*10u+(unsigned)(*url-'0');
    }
    return port!=0;
}
int main(int argc,char **argv)
{
    CHECK(argc==4 && isolated(argv[1]));
    CHECK(!strcmp(argv[2],"ollama") || !strcmp(argv[2],"llama"));
#ifndef LIBAI_HAVE_TEXT_METADATA_FRAMES
    fputs("Required separated metadata support missing\n",stderr);return 1;
#endif
    static agent_session loaded,after;
    CHECK(agent_archive_load(argv[3],&loaded,argv[2],"abc")==AGENT_ARCHIVE_OK);
    CHECK(loaded.count==2 && loaded.used==5);
    const char *u,*a;size_t un,an;
    CHECK(!agent_session_turn(&loaded,0,&u,&un,&a,&an));
    CHECK(un==2 && !memcmp(u,"hi",2) && an==3 && !memcmp(a,"a\0b",3));
    const ide_provider_message msgs[]={
        {IDE_PROVIDER_USER,{u,un}},{IDE_PROVIDER_ASSISTANT,{a,an}},{IDE_PROVIDER_USER,{"again",5}}};
    char url[128];
    ide_ollama_config o={NULL,5000,url};ide_llama_config l={NULL,5000,url};
    ide_provider p=!strcmp(argv[2],"ollama")?ide_ollama_provider(&o):ide_llama_provider(&l);
    CHECK(!ide_http_init());
    static char bytes[AGENT_LIMIT];
    for(unsigned i=0;i<2;i++) {
        int n=snprintf(url,sizeof url,"%s/archive-stream-%s",argv[1],i?"only":"ok");
        CHECK(n>0 && (size_t)n<sizeof url);
        collector c={.output={bytes,0}};
        libai_token_usage usage={0};
        ide_provider_request req={.operation=IDE_PROVIDER_STREAM,.model={"abc",3},.messages=msgs,.count=3,.usage=&usage};
        ide_provider_result r=ide_provider_execute(&p,&req,sink,&c);
        if(!i) {
            CHECK(r==IDE_PROVIDER_OK && c.done==1 && c.output.len==6 && !memcmp(bytes,"second",6));
            CHECK(usage.known==(LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT) && usage.input==42 && usage.output==7);
        } else {
            CHECK(r==IDE_PROVIDER_PROTOCOL && !c.done && !c.output.len && !usage.known);
        }
        CHECK(agent_archive_load(argv[3],&after,argv[2],"abc")==AGENT_ARCHIVE_OK && !memcmp(&loaded,&after,sizeof loaded));
    }
    ide_http_cleanup();
    puts("PASS: resumed archive stream emits visible content only; metadata-only fails without output or archive changes");
    return 0;
}
