/* SPDX-License-Identifier: Apache-2.0 */
/* Actual native transaction path with deterministic normal chat only. */
#include "provider.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define REQUIRE(c) do {if(!(c)){fputs("Unexpected session fixture request\n",stderr);exit(99);}}while(0)
static int eq(ide_provider_text text,const char *s)
{return text.len==strlen(s) && !memcmp(text.data,s,text.len);}
static int msg(const ide_provider_message *m,ide_provider_role role,const char *s)
{return m->role==role && eq(m->content,s);}
ide_provider_result agent_wire_provider_execute(const ide_provider *provider,
    const ide_provider_request *r,ide_provider_sink sink,void *arg)
{
    REQUIRE(provider && r && r->operation==IDE_PROVIDER_CHAT && r->messages && sink && r->count);
    const ide_provider_message *m=r->messages;
    const ide_provider_message *last=m+r->count-1;
    const char *reply=NULL;
    if(eq(r->model,"other")) {
        REQUIRE(r->count==1 && msg(last,IDE_PROVIDER_USER,"new-model"));
        reply="other reply";
    } else {
        REQUIRE(eq(r->model,"demo"));
        if(msg(last,IDE_PROVIDER_USER,"first")) {
            REQUIRE(r->count==1);
            reply="first reply \xc4\x8d\n";
        } else if(msg(last,IDE_PROVIDER_USER,"literal\n/help")) {
            REQUIRE(r->count==1);
            reply="literal reply";
        } else if(msg(last,IDE_PROVIDER_USER,"large")) {
            REQUIRE(r->count==1);
            static char big[1048576u];memset(big,'z',sizeof big);
            REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){big,sizeof big},arg));
        } else {
            REQUIRE(r->count>=3 && msg(m,IDE_PROVIDER_USER,"first") &&
                msg(m+1,IDE_PROVIDER_ASSISTANT,"first reply \xc4\x8d\n"));
            if(msg(last,IDE_PROVIDER_USER,"fail")) {
                REQUIRE(r->count==3);
                REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"partial",7},arg));
                return IDE_PROVIDER_PROTOCOL;
            }
            if(msg(last,IDE_PROVIDER_USER,"second")) {
                REQUIRE(r->count==3);reply="second reply";
            } else {
                REQUIRE(r->count==5 && msg(m+2,IDE_PROVIDER_USER,"second") &&
                    msg(m+3,IDE_PROVIDER_ASSISTANT,"second reply") && msg(last,IDE_PROVIDER_USER,"third"));
                reply="third reply";
            }
        }
    }
#ifdef AGENT_ENABLE_TOKEN_USAGE
    REQUIRE(r->usage);
    *r->usage=(libai_token_usage){.input=64+r->count,.output=8,.known=LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT};
#endif
    if(reply) REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){reply,strlen(reply)},arg));
    REQUIRE(!sink(IDE_PROVIDER_DONE,(ide_provider_text){NULL,0},arg));
    return IDE_PROVIDER_OK;
}
