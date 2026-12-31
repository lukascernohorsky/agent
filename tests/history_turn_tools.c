/* SPDX-License-Identifier: Apache-2.0 */
#include "session.h"
#include <stdio.h>
#include <stdint.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"History turn check failed at line %d\n",__LINE__);return 1;}}while(0)
static agent_session original,copy,expected;
static char large[AGENT_SESSION_BYTES],query[AGENT_HISTORY_QUERY_MAX];
static unsigned char match[AGENT_SESSION_MESSAGES/2];
static uint32_t random_state=0x9a32f611u;
static unsigned rnd(void)
{random_state=random_state*1664525u+1013904223u;return (unsigned)(random_state>>24);}
static int oracle(const char *text,size_t n,const char *q,size_t qn)
{
    if(qn>n) return 0;
    for(size_t i=0;i<=n-qn;++i) if(!memcmp(text+i,q,qn)) return 1;
    return 0;
}
int main(void)
{
    for(size_t i=0;i<AGENT_SESSION_MESSAGES/2;++i) {
        char user[3]={(char)i,'U','x'},assistant[4]={'A',0,(char)i,'y'};
        CHECK(!agent_session_append(&original,user,1+i%3,assistant,i%5));
    }
    for(size_t turn=0;turn<original.count/2;turn++) {
        copy=original;agent_session_clear(&expected);
        for(size_t i=0;i<original.count/2;++i) if(i!=turn) {
            const char *u,*a;size_t un,an;
            CHECK(!agent_session_turn(&original,i,&u,&un,&a,&an));
            CHECK(!agent_session_append(&expected,u,un,a,an));
        }
        CHECK(!agent_session_remove_turn(&copy,turn));
        CHECK(!agent_session_validate(&copy) && !memcmp(&copy,&expected,sizeof copy));
    }
    copy=original;
    CHECK(agent_session_remove_turn(&copy,SIZE_MAX)==-1 && !memcmp(&copy,&original,sizeof copy));
    CHECK(agent_session_remove_turn(&copy,copy.count/2)==-1 && !memcmp(&copy,&original,sizeof copy));
    copy.entries[3].offset++;expected=copy;
    CHECK(agent_session_remove_turn(&copy,1)==-1 && !memcmp(&copy,&expected,sizeof copy));
    memset(match,0xa5,sizeof match);
    CHECK(agent_session_find(&copy,"x",1,match)==-1);
    for(size_t i=0;i<sizeof match;i++) CHECK(match[i]==0xa5);
    agent_session_clear(&copy);CHECK(agent_session_remove_turn(&copy,0)==-1);
    CHECK(!agent_session_append(&copy,"abc",3,"def",3));
    CHECK(!agent_session_remove_turn(&copy,0) && !copy.count && !copy.used && !copy.bytes[0]);
    CHECK(!agent_session_append(&copy,"abc",3,"def",3));
    CHECK(!agent_session_append(&copy,"DEF",3,"a\0b",3));
    CHECK(!agent_session_append(&copy,"repeat repeat",13,"repeat",6));
    expected=copy;
    CHECK(!agent_session_find(&copy,"cde",3,match) && !match[0]); /* no role crossing */
    CHECK(!agent_session_find(&copy,"DEF",3,match) && !match[0] && match[1]==AGENT_HISTORY_MATCH_USER);
    CHECK(!agent_session_find(&copy,"a\0b",3,match) && match[1]==AGENT_HISTORY_MATCH_ASSISTANT);
    CHECK(!agent_session_find(&copy,"repeat",6,match) && match[2]==3);
    CHECK(!memcmp(&copy,&expected,sizeof copy));
    for(size_t round=0;round<2000;round++) {
        agent_session_clear(&copy);
        char u[128],a[128],q[32];
        size_t un=1+rnd()%sizeof u,an=rnd()%sizeof a,qn=1+rnd()%sizeof q;
        for(size_t i=0;i<un;i++) u[i]=(char)(rnd()%4);
        for(size_t i=0;i<an;i++) a[i]=(char)(rnd()%4);
        for(size_t i=0;i<qn;i++) q[i]=(char)(rnd()%4);
        CHECK(!agent_session_append(&copy,u,un,a,an));
        expected=copy;
        CHECK(!agent_session_find(&copy,q,qn,match));
        CHECK(match[0]==(oracle(u,un,q,qn)?1u:0u)+(oracle(a,an,q,qn)?2u:0u));
        CHECK(!memcmp(&copy,&expected,sizeof copy));
    }
    agent_session_clear(&copy);memset(large,'a',sizeof large);memset(query,'a',sizeof query);query[sizeof query-1]='b';
    CHECK(!agent_session_append(&copy,large,sizeof large,"",0));
    CHECK(!agent_session_find(&copy,query,sizeof query,match) && !match[0]);
    copy.bytes[sizeof large-1]='b';
    CHECK(!agent_session_find(&copy,query,sizeof query,match) && match[0]==AGENT_HISTORY_MATCH_USER);
    memset(match,0xa5,sizeof match);
    CHECK(agent_session_find(&copy,query,sizeof query+1,match)==-1 && agent_session_find(&copy,query,0,match)==-1);
    for(size_t i=0;i<sizeof match;i++) CHECK(match[i]==0xa5);
    agent_session_clear(&copy);
    CHECK(!agent_session_append(&copy,query,sizeof query,query,sizeof query));
    expected=copy;
    for(size_t repeat=0;repeat<32;repeat++) {
        CHECK(!agent_session_find(&copy,query,sizeof query,match) && match[0]==3);
        CHECK(!memcmp(&copy,&expected,sizeof copy));
    }
    puts("PASS: indexed removal at every turn, exact binary role search oracle, maximum bounds, atomic validation and scrubbed tails");
    return 0;
}
