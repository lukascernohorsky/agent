/* SPDX-License-Identifier: Apache-2.0 */
/* Production CLI local history controls; exact request verification. */
#include "provider.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define REQUIRE(x) do {if(!(x)){fputs("Unexpected turn tools fixture request\n",stderr);exit(99);}}while(0)
static int text_eq(ide_provider_text text,const char *s,size_t n)
{return text.len==n && !memcmp(text.data,s,n);}
static int message_eq(const ide_provider_message *m,ide_provider_role role,const char *s,size_t n)
{return m->role==role && text_eq(m->content,s,n);}
ide_provider_result agent_turn_provider_execute(const ide_provider *provider,
    const ide_provider_request *r,ide_provider_sink sink,void *arg)
{
    REQUIRE(provider && r && sink && r->operation==IDE_PROVIDER_CHAT && text_eq(r->model,"abc",3) && r->messages);
    static unsigned calls;
    const ide_provider_message *m=r->messages;
    ++calls;
    if((calls==1 && r->count==1 && message_eq(m,IDE_PROVIDER_USER,"incomplete",10)) ||
       (calls==2 && r->count==3 && message_eq(m,IDE_PROVIDER_USER,"first needle",12) &&
        message_eq(m+1,IDE_PROVIDER_ASSISTANT,"a\0b\033needle",10) && message_eq(m+2,IDE_PROVIDER_USER,"incomplete",10))) {
        static char big[1048576u];memset(big,'z',sizeof big);
        REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){big,sizeof big},arg));
    } else {
        REQUIRE(calls<=4);
        if(calls>=2) REQUIRE(message_eq(m,IDE_PROVIDER_USER,"first needle",12) && message_eq(m+1,IDE_PROVIDER_ASSISTANT,"a\0b\033needle",10));
        if(calls==1) {
            REQUIRE(r->count==1 && message_eq(m,IDE_PROVIDER_USER,"first needle",12));
            REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"a\0b\033needle",10},arg));
        } else if(calls==2) {
            REQUIRE(r->count==3 && message_eq(m+2,IDE_PROVIDER_USER,"remove secret",13));
            REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"needle remove",13},arg));
        } else if(calls==3) {
            REQUIRE(r->count==5 && message_eq(m+2,IDE_PROVIDER_USER,"remove secret",13) && message_eq(m+3,IDE_PROVIDER_ASSISTANT,"needle remove",13) && message_eq(m+4,IDE_PROVIDER_USER,"third",5));
            REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"omega",5},arg));
        } else {
            REQUIRE(r->count==5 && message_eq(m+2,IDE_PROVIDER_USER,"third",5) && message_eq(m+3,IDE_PROVIDER_ASSISTANT,"omega",5) && message_eq(m+4,IDE_PROVIDER_USER,"last",4));
            REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"done",4},arg));
        }
    }
    fprintf(stderr,"Turn fixture CHAT %u\n",calls);
#ifdef AGENT_ENABLE_TOKEN_USAGE
    REQUIRE(r->usage);
    *r->usage=(libai_token_usage){.input=64,.output=8,.known=LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT};
#endif
    REQUIRE(!sink(IDE_PROVIDER_DONE,(ide_provider_text){NULL,0},arg));return IDE_PROVIDER_OK;
}
