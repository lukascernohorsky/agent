/* SPDX-License-Identifier: Apache-2.0 */
#include "session.h"
static agent_session s;
int main(void)
{
    if (agent_session_append(&s,"hi",2,"ok",2)) return 1;
    if (s.count != 2 || s.used != 4 || memcmp(s.bytes,"hiok",4)) return 2;
    if (!agent_session_append(&s,"x",AGENT_SESSION_BYTES,"y",1)) return 3;
    if (s.count != 2 || s.used != 4) return 4;
    const char *data = NULL;
    size_t length = 0;
    if (agent_session_get(&s,1,&data,&length) || length != 2 || memcmp(data,"ok",2)) return 8;
    if (!agent_session_get(&s,2,&data,&length)) return 9;
    agent_session_clear(&s);
    if (s.count || s.used || s.bytes[0]) return 5;
    for (size_t i=0;i<AGENT_SESSION_MESSAGES/2;i++)
        if (agent_session_append(&s,"x",1,"y",1)) return 6;
    if (!agent_session_append(&s,"x",1,"y",1)) return 7;
    if (s.count != AGENT_SESSION_MESSAGES) return 10;
    if (agent_session_drop_oldest(&s) || s.count != AGENT_SESSION_MESSAGES-2) return 11;
    if (agent_session_get(&s,1,&data,&length) || length != 1 || *data != 'y') return 12;
    if (agent_session_append(&s,"a",1,"b",1)) return 13;
    if (agent_session_trim(&s,2) || s.count!=2 || s.used!=2 || memcmp(s.bytes,"ab",2)) return 14;
    if (agent_session_trim(&s,1) || s.count || s.used) return 15;
    if (agent_session_append(&s,"x",1,"y",1)) return 16;
    s.entries[1].offset=0;
    if (!agent_session_trim(&s,2) || s.count!=2 || s.used!=2) return 17;
    agent_session_clear(&s);
    for (size_t i=0;i<AGENT_SESSION_MESSAGES/2;i++)
        if (agent_session_append(&s,"x",1,"y",1)) return 18;
    if (agent_session_reserve(&s,2) || s.count!=AGENT_SESSION_MESSAGES-2) return 19;
    if (agent_session_reserve(&s,AGENT_SESSION_BYTES+1u)!=-1) return 20;
    if (agent_session_reserve(&s,AGENT_SESSION_BYTES) || s.count || s.used) return 21;
    if (agent_session_can_reserve(&s,AGENT_SESSION_BYTES)!=1) return 22;
    if (agent_session_append(&s,"x",1,"y",1)) return 23;
    if (agent_session_can_reserve(&s,AGENT_SESSION_BYTES)!=0 || s.used!=2) return 24;
    if (agent_session_can_reserve(NULL,1)!=-1) return 25;
    size_t turns=0;
    if (agent_session_plan(&s,AGENT_SESSION_BYTES,&turns) || turns!=1 || s.used!=2) return 26;
    if (agent_session_plan(&s,1,&turns) || turns!=0) return 27;
    if (agent_session_plan(&s,AGENT_SESSION_BYTES+1u,&turns)!=-1) return 28;
    size_t reclaim=0;
    if (agent_session_token_preflight(32768,26000,4096,2672,&reclaim)!=1 || reclaim) return 29;
    if (agent_session_token_preflight(32768,26000,4096,3000,&reclaim)!=0 || reclaim!=328) return 30;
    if (agent_session_token_preflight(32768,26000,4096,30000,&reclaim)!=-1) return 31;
    return 0;
}
