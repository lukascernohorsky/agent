/* SPDX-License-Identifier: Apache-2.0 */
#include "session.h"
static agent_session s;
int main(void)
{
    if (agent_session_append(&s,"hi",2,"ok",2)) return 1;
    if (s.count != 2 || s.used != 4 || memcmp(s.bytes,"hiok",4)) return 2;
    static const char full_input[AGENT_SESSION_BYTES];
    if (!agent_session_append(&s,full_input,sizeof full_input,"y",1)) return 3;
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
    agent_session_clear(&s);
    for (size_t i=0;i<10000;i++) {
        char user=(char)(i%127+1);
        if (agent_session_append(&s,&user,1,"a\0b",3)) return 32;
        if (agent_session_get(&s,1,&data,&length) || length!=3 || memcmp(data,"a\0b",3)) return 33;
        if (agent_session_drop_oldest(&s) || s.used || s.count) return 34;
    }
    for (size_t i=0;i<64;i++)
        if (agent_session_append(&s,"abc",3,"def",3)) return 35;
    for (size_t i=0;i<64;i++) {
        size_t requested=AGENT_SESSION_BYTES-s.used+1;
        if (agent_session_plan(&s,requested,&turns) || turns!=1) return 36;
        if (agent_session_reserve(&s,requested)) return 37;
        if (s.count!=2*(63-i) || s.used!=6*(63-i)) return 38;
    }
    /* Invalid history must never be extended or reserved. */
    static agent_session snapshot;
    for (int kind=0;kind<6;kind++) {
        agent_session_clear(&s);
        if (agent_session_append(&s,"abc",3,"def",3)) return 39;
        switch (kind) {
        case 0: s.entries[1].offset=2; break;
        case 1: s.entries[1].length=(size_t)-1; break;
        case 2: s.count=1; break;
        case 3: s.used=AGENT_SESSION_BYTES+1u; break;
        case 4: s.entries[0].length=0; break;
        case 5: s.used++; break;
        }
        memcpy(&snapshot,&s,sizeof s);
        if (agent_session_validate(&s)!=-1 ||
            agent_session_get(&s,0,&data,&length)!=-1 ||
            agent_session_drop_oldest(&s)!=-1 ||
            agent_session_append(&s,"x",1,"y",1)!=-1 ||
            agent_session_can_reserve(&s,2)!=-1 ||
            agent_session_plan(&s,2,&turns)!=-1 ||
            agent_session_reserve(&s,2)!=-1 ||
            memcmp(&snapshot,&s,sizeof s)) return 40+kind;
    }
    agent_session_clear(&s);
    if (agent_session_validate(&s)) return 46;
    if (agent_session_append(&s,"x",1,"",0) ||
        agent_session_validate(&s)) return 47;
    agent_session_clear(&s);
    for (size_t i=0;i<128;i++) {
        unsigned char u=(unsigned char)(i+1), a=(unsigned char)(255-i);
        if (agent_session_append(&s,(const char *)&u,1,(const char *)&a,1)) return 48;
    }
    for (size_t i=0;i<64;i++)
        if (agent_session_drop_oldest(&s)) return 49;
    for (size_t i=0;i<64;i++) {
        if (agent_session_get(&s,2*i,&data,&length) ||
            length!=1 || (unsigned char)*data!=i+65) return 50;
        if (agent_session_get(&s,2*i+1,&data,&length) ||
            length!=1 || (unsigned char)*data!=191-i) return 51;
    }
    if (agent_session_validate(&s)) return 52;
    for (size_t cap=1;cap<=16;cap++)
        for (size_t reserve=0;reserve<=cap;reserve++)
            for (size_t used=0;used<=cap-reserve;used++)
                for (size_t incoming=0;incoming<=cap+1;incoming++) {
                    size_t available=cap-reserve-used;
                    int expected=incoming>cap-reserve?-1:incoming>available?0:1;
                    reclaim=99;
                    if (agent_session_token_preflight(cap,used,reserve,incoming,&reclaim)!=expected ||
                        reclaim!=(expected==0?incoming-available:0)) return 53;
                }
    agent_session_clear(&s);
    if (agent_session_drop_latest(&s)!=-1) return 54;
    if (agent_session_append(&s,"one",3,"first",5) ||
        agent_session_append(&s,"two",3,"",0)) return 55;
    if (agent_session_drop_latest(&s) || s.count!=2 || s.used!=8 ||
        memcmp(s.bytes,"onefirst",8) || s.bytes[8]) return 56;
    if (agent_session_validate(&s) || agent_session_drop_latest(&s) ||
        s.count || s.used || s.bytes[0]) return 57;
    if (agent_session_append(&s,"x",1,"y",1)) return 58;
    s.entries[1].offset=0;
    memcpy(&snapshot,&s,sizeof s);
    if (agent_session_drop_latest(&s)!=-1 || memcmp(&snapshot,&s,sizeof s)) return 59;
    agent_session_clear(&s);
    const char *u=NULL,*a=NULL;
    size_t un=0,an=0;
    if (agent_session_append(&s,"one",3,"first",5) ||
        agent_session_append(&s,"two",3,"",0)) return 60;
    if (agent_session_turn(&s,0,&u,&un,&a,&an) ||
        un!=3 || an!=5 || memcmp(u,"one",3) || memcmp(a,"first",5)) return 61;
    if (agent_session_turn(&s,1,&u,&un,&a,&an) ||
        un!=3 || an || memcmp(u,"two",3)) return 62;
    if (agent_session_turn(&s,(size_t)-1,&u,&un,&a,&an)!=-1 ||
        un!=3 || an || memcmp(u,"two",3)) return 63;
    if (agent_session_turn(&s,0,NULL,&un,&a,&an)!=-1 ||
        agent_session_turn(&s,0,&u,NULL,&a,&an)!=-1 ||
        agent_session_turn(&s,0,&u,&un,NULL,&an)!=-1 ||
        agent_session_turn(&s,0,&u,&un,&a,NULL)!=-1) return 64;
    s.entries[1].offset=0;
    if (agent_session_turn(&s,0,&u,&un,&a,&an)!=-1) return 65;
    agent_session_clear(&s);
    for (size_t i=0;i<AGENT_SESSION_MESSAGES/2;i++) {
        char value=(char)(i+1);
        if (agent_session_append(&s,&value,1,"",0)) return 66;
    }
    for (size_t i=AGENT_SESSION_MESSAGES/2;i>0;i--) {
        if (agent_session_turn(&s,i-1,&u,&un,&a,&an) ||
            un!=1 || an!=0 || (unsigned char)*u!=i ||
            agent_session_drop_latest(&s) || agent_session_validate(&s)) return 67;
    }
    if (s.count || s.used) return 68;
    static char full[AGENT_SESSION_BYTES];
    memset(full,'x',sizeof full);
    if (agent_session_append(&s,full,sizeof full,"",0)) return 69;
    memcpy(&snapshot,&s,sizeof s);
    if (agent_session_append(&s,"x",1,"",0)!=-1 ||
        memcmp(&snapshot,&s,sizeof s)) return 70;
    if (agent_session_turn(&s,0,&u,&un,&a,&an) ||
        un!=sizeof full || an || memcmp(u,full,sizeof full)) return 71;
    if (agent_session_drop_latest(&s) || s.used || s.count) return 72;
    for (size_t i=0;i<sizeof s.bytes;i++)
        if (s.bytes[i]) return 73;
    /* Variable-sized complete turns, including an empty assistant reply. */
    agent_session_clear(&s);
    if (agent_session_append(&s,"one",3,"",0) ||
        agent_session_append(&s,"two",3,"answer",6) ||
        agent_session_append(&s,"three",5,"ok",2)) return 74;
    if (s.used!=19 || s.count!=6) return 75;
    if (agent_session_get(&s,1,&data,&length) || length!=0) return 76;
    for (size_t budget=0;budget<=19;budget++) {
        const size_t expected=budget>=19?0:budget>=16?1:budget>=7?2:3;
        static agent_session copy;
        memcpy(&copy,&s,sizeof s);
        if (agent_session_plan(&copy,AGENT_SESSION_BYTES-budget,&turns) ||
            turns!=expected || memcmp(&copy,&s,sizeof s)) return 77;
        if (agent_session_reserve(&copy,AGENT_SESSION_BYTES-budget) ||
            copy.count!=6-2*expected || agent_session_validate(&copy)) return 78;
        if (copy.used!=(expected==0?19:expected==1?16:expected==2?7:0)) return 79;
        if (expected<3 &&
            (agent_session_get(&copy,copy.count-2,&data,&length) ||
             length!=5 || memcmp(data,"three",5))) return 80;
    }
    /* Mixed eviction directions preserve every remaining complete turn. */
    agent_session_clear(&s);
    for (size_t i=0;i<32;i++) {
        char word[3]={(char)('A'+i%26),(char)('0'+i%10),'!'};
        if (agent_session_append(&s,word,sizeof word,"ok",i%3)) return 81;
    }
    for (size_t i=0;i<8;i++) {
        if (agent_session_drop_oldest(&s) ||
            agent_session_drop_latest(&s) ||
            agent_session_validate(&s)) return 82;
    }
    if (s.count!=32) return 83;
    for (size_t i=8;i<24;i++) {
        char word[3]={(char)('A'+i%26),(char)('0'+i%10),'!'};
        if (agent_session_turn(&s,i-8,&u,&un,&a,&an) ||
            un!=sizeof word || an!=i%3 ||
            memcmp(u,word,sizeof word) || memcmp(a,"ok",an)) return 84;
    }
    if (agent_session_append(&s,"next",4,"done",4) ||
        agent_session_turn(&s,16,&u,&un,&a,&an) ||
        un!=4 || an!=4 || memcmp(u,"next",4) ||
        memcmp(a,"done",4) || agent_session_validate(&s)) return 85;
    agent_session_clear(&s);
    if (agent_session_append(&s,"one",3,"",0) ||
        agent_session_append(&s,"two",3,"answer",6) ||
        agent_session_append(&s,"three",5,"ok",2)) return 86;
    static agent_session preview_copy;
    memcpy(&snapshot,&s,sizeof s);
    for (size_t budget=0;budget<=19;budget++) {
        size_t removed=99,retained=99;
        if (agent_session_trim_preview(&s,budget,&removed,&retained) ||
            memcmp(&snapshot,&s,sizeof s)) return 87;
        memcpy(&preview_copy,&s,sizeof s);
        if (agent_session_trim(&preview_copy,budget) ||
            removed!=(s.count-preview_copy.count)/2 ||
            retained!=preview_copy.used || agent_session_validate(&preview_copy)) return 88;
    }
    size_t removed=99,retained=99;
    if (agent_session_trim_preview(&s,AGENT_SESSION_BYTES+1u,&removed,&retained)!=-1 ||
        removed!=99 || retained!=99 || memcmp(&snapshot,&s,sizeof s)) return 89;
    if (agent_session_trim_preview(NULL,0,&removed,&retained)!=-1 ||
        agent_session_trim_preview(&s,0,NULL,&retained)!=-1 ||
        agent_session_trim_preview(&s,0,&removed,NULL)!=-1) return 90;
    const size_t lengths[][2]={{3,0},{3,6},{5,2}};
    for(size_t i=0;i<3;i++) {
        if(agent_session_turn_sizes(&s,i,&un,&an) ||
            un!=lengths[i][0] || an!=lengths[i][1] ||
            memcmp(&snapshot,&s,sizeof s)) return 91;
    }
    if(agent_session_turn_sizes(&s,3,&un,&an)!=-1 ||
        agent_session_turn_sizes(&s,0,NULL,&an)!=-1 ||
        agent_session_turn_sizes(&s,0,&un,NULL)!=-1 ||
        memcmp(&snapshot,&s,sizeof s)) return 92;
    if(agent_session_drop_oldest(&s)) return 93;
    for(size_t i=0;i<2;i++)
        if(agent_session_turn_sizes(&s,i,&un,&an) ||
            un!=lengths[i+1][0] || an!=lengths[i+1][1]) return 94;
    const size_t kept_bytes[]={0,7,16,19};
    for(size_t limit=0;limit<=3;limit++) {
        memcpy(&preview_copy,&snapshot,sizeof snapshot);
        if(agent_session_keep_turns(&preview_copy,limit) ||
            preview_copy.count!=2*limit || preview_copy.used!=kept_bytes[limit] ||
            agent_session_validate(&preview_copy)) return 95;
        for(size_t i=0;i<limit;i++)
            if(agent_session_turn_sizes(&preview_copy,i,&un,&an) ||
                un!=lengths[3-limit+i][0] || an!=lengths[3-limit+i][1]) return 96;
    }
    memcpy(&preview_copy,&snapshot,sizeof snapshot);
    if(agent_session_keep_turns(&preview_copy,AGENT_SESSION_MESSAGES/2) ||
        memcmp(&preview_copy,&snapshot,sizeof snapshot)) return 97;
    if(agent_session_keep_turns(&preview_copy,AGENT_SESSION_MESSAGES/2+1)!=-1 ||
        memcmp(&preview_copy,&snapshot,sizeof snapshot) ||
        agent_session_keep_turns(NULL,0)!=-1) return 98;
    memcpy(&s,&snapshot,sizeof s);
    for(size_t limit=0;limit<=AGENT_SESSION_MESSAGES/2;limit++) {
        size_t count=99,bytes=99;
        memcpy(&preview_copy,&snapshot,sizeof snapshot);
        if(agent_session_keep_preview(&snapshot,limit,&count,&bytes) ||
            memcmp(&snapshot,&s,sizeof s) ||
            agent_session_keep_turns(&preview_copy,limit) ||
            count!=(snapshot.count-preview_copy.count)/2 ||
            bytes!=preview_copy.used || agent_session_validate(&preview_copy)) return 99;
    }
    removed=retained=99;
    if(agent_session_keep_preview(&snapshot,AGENT_SESSION_MESSAGES/2+1,&removed,&retained)!=-1 ||
        removed!=99 || retained!=99 ||
        agent_session_keep_preview(NULL,0,&removed,&retained)!=-1 ||
        agent_session_keep_preview(&snapshot,0,NULL,&retained)!=-1 ||
        agent_session_keep_preview(&snapshot,0,&removed,NULL)!=-1) return 100;
    agent_session_clear(&s);
    if(agent_session_keep_preview(&s,0,&removed,&retained) || removed || retained) return 101;
    size_t user=99,assistant=99;
    if(agent_session_role_bytes(&s,&user,&assistant) || user || assistant) return 102;
    memcpy(&s,&snapshot,sizeof s);
    if(agent_session_role_bytes(&s,&user,&assistant) || user!=11 || assistant!=8 ||
        memcmp(&s,&snapshot,sizeof s)) return 103;
    if(agent_session_keep_turns(&s,2) ||
        agent_session_role_bytes(&s,&user,&assistant) || user!=8 || assistant!=8) return 104;
    if(agent_session_drop_latest(&s) ||
        agent_session_role_bytes(&s,&user,&assistant) || user!=3 || assistant!=6) return 105;
    if(agent_session_role_bytes(NULL,&user,&assistant)!=-1 ||
        agent_session_role_bytes(&s,NULL,&assistant)!=-1 ||
        agent_session_role_bytes(&s,&user,NULL)!=-1 ||
        agent_session_role_bytes(&s,&user,&user)!=-1 || user!=3 || assistant!=6) return 106;
    s.count=1;
    if(agent_session_role_bytes(&s,&user,&assistant)!=-1 || user!=3 || assistant!=6) return 107;
    return 0;
}
