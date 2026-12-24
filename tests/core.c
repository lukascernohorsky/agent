/* SPDX-License-Identifier: Apache-2.0 */
#include "agent.h"
#include <string.h>
#define CHECK(x) do {if(!(x)) return __LINE__;} while(0)
static int mock(void *ctx,const char *s,size_t n,answer *a)
{
    int *calls=ctx;
    ++*calls;
    return agent_append(a,s,n) || *calls>1;
}
static int oversized(void *ctx,const char *s,size_t n,answer *a)
{
    (void)ctx; (void)s; (void)n;
    a->len=AGENT_LIMIT+1u;
    return 0;
}
static int fragmented(void *ctx,const char *s,size_t n,answer *a)
{
    (void)s; (void)n;
    const int *fail=ctx;
    if (agent_append(a,"A",1) || agent_append(a,"\xc4",1) ||
        agent_append(a,"\x8d",1) || agent_append(a,"Z",1)) return -1;
    return *fail;
}
int main(void)
{
    static char buffer[AGENT_LIMIT];
    answer a={buffer,0};
    int calls=0;
    CHECK(!agent_ask(mock,&calls,"hi",2,&a) && a.len==2 && !memcmp(buffer,"hi",2));
    CHECK(agent_ask(mock,&calls,"hi",2,&a) && !a.len);
    CHECK(agent_ask(mock,&calls,"",0,&a));
    CHECK(agent_ask(mock,&calls,"a\0b",3,&a));
    CHECK(agent_ask(mock,&calls,"a",AGENT_LIMIT+1,&a) && calls==2);
    a.len=AGENT_LIMIT;
    CHECK(agent_append(&a,"x",1));
    a.len=AGENT_LIMIT-1;
    CHECK(!agent_append(&a,"z",1) && a.len==AGENT_LIMIT);
    CHECK(buffer[AGENT_LIMIT-1]=='z');
    CHECK(agent_append(&a,"x",1) && a.len==AGENT_LIMIT);
    CHECK(!agent_append(&a,NULL,0) && a.len==AGENT_LIMIT);
    CHECK(agent_append(&a,NULL,1) && a.len==AGENT_LIMIT);
    CHECK(agent_ask(NULL,NULL,"hi",2,&a) && a.len==0);
    calls=0;
    CHECK(!agent_ask(mock,&calls,"ok",2,&a) && a.len==2);
    CHECK(!memcmp(buffer,"ok",2));
    CHECK(agent_ask(oversized,NULL,"hi",2,&a) && a.len==0);
    calls=0;
    CHECK(!agent_ask(mock,&calls,"again",5,&a) && a.len==5);
    CHECK(!memcmp(buffer,"again",5));
    /* Ordinary reply fragments may split a multibyte character. */
    int fail=0;
    CHECK(!agent_ask(fragmented,&fail,"test",4,&a) &&
          a.len==4 && !memcmp(buffer,"A\xc4\x8d" "Z",4));
    fail=1;
    CHECK(agent_ask(fragmented,&fail,"test",4,&a) && a.len==0);
    fail=0;
    CHECK(!agent_ask(fragmented,&fail,"test",4,&a) &&
          a.len==4 && !memcmp(buffer,"A\xc4\x8d" "Z",4));
    return 0;
}
