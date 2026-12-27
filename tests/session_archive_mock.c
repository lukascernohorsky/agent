/* SPDX-License-Identifier: Apache-2.0 */
/* Exact production CLI dispatch, no network. */
#include "provider.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define REQUIRE(x) do {if(!(x)){fputs("Unexpected archive fixture request\n",stderr);exit(99);}}while(0)
static int text_eq(ide_provider_text text,const char *s,size_t n)
{return text.len==n && !memcmp(text.data,s,n);}
ide_provider_result agent_archive_provider_execute(const ide_provider *provider,
    const ide_provider_request *r,ide_provider_sink sink,void *arg)
{
    REQUIRE(provider && r && sink && r->operation==IDE_PROVIDER_CHAT && text_eq(r->model,"abc",3) && r->messages);
    if(r->count==1 && text_eq(r->messages[0].content,"incomplete",10)) {
        static char big[1048576u];
        memset(big,'x',sizeof big);
        REQUIRE(r->messages[0].role==IDE_PROVIDER_USER);
        REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){big,sizeof big},arg));
    } else if(r->count==1) {
        REQUIRE(r->messages[0].role==IDE_PROVIDER_USER && text_eq(r->messages[0].content,"hi",2));
        REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"a\0b",3},arg));
    } else {
        REQUIRE(r->count==3 && r->messages[0].role==IDE_PROVIDER_USER && text_eq(r->messages[0].content,"hi",2));
        REQUIRE(r->messages[1].role==IDE_PROVIDER_ASSISTANT && text_eq(r->messages[1].content,"a\0b",3));
        REQUIRE(r->messages[2].role==IDE_PROVIDER_USER && text_eq(r->messages[2].content,"again",5));
        REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"second",6},arg));
    }
    fprintf(stderr,"Archive fixture CHAT %zu\n",r->count);
#ifdef AGENT_ENABLE_TOKEN_USAGE
    REQUIRE(r->usage);
    *r->usage=(libai_token_usage){.input=64,.output=8,.known=LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT};
#endif
    REQUIRE(!sink(IDE_PROVIDER_DONE,(ide_provider_text){NULL,0},arg));return IDE_PROVIDER_OK;
}
