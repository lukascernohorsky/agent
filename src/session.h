/* SPDX-License-Identifier: Apache-2.0 */
#ifndef AGENT_SESSION_H
#define AGENT_SESSION_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#define AGENT_SESSION_BYTES 1048576u
#define AGENT_SESSION_MESSAGES 256u
typedef struct { size_t offset, length; } agent_session_entry;
typedef struct {
    char bytes[AGENT_SESSION_BYTES];
    agent_session_entry entries[AGENT_SESSION_MESSAGES];
    size_t used, count;
} agent_session;
/* Validate complete turn layout before mutating session state. */
static inline int agent_session_validate(const agent_session *s)
{
    if (!s || s->used > AGENT_SESSION_BYTES ||
        s->count > AGENT_SESSION_MESSAGES || s->count % 2) return -1;
    size_t end = 0;
    for (size_t i = 0; i < s->count; ++i) {
        agent_session_entry e = s->entries[i];
        if (e.offset != end || e.length > s->used-end ||
            (!(i%2) && !e.length)) return -1;
        end += e.length;
    }
    return end == s->used ? 0 : -1;
}
/* Borrowed message view, valid until the session is modified. */
static inline int agent_session_get(const agent_session *s, size_t index,
    const char **data, size_t *length)
{
    if (!data || !length || agent_session_validate(s) || index >= s->count) return -1;
    agent_session_entry e = s->entries[index];
    if (e.offset > s->used || e.length > s->used-e.offset) return -1;
    *data = s->bytes+e.offset;
    *length = e.length;
    return 0;
}
/* Append a complete user/assistant pair atomically. No implicit eviction. */
static inline int agent_session_append(agent_session *s, const char *u, size_t un,
    const char *a, size_t an)
{
    if (agent_session_validate(s) || !u || !a || !un || s->count % 2 || s->count > AGENT_SESSION_MESSAGES-2 ||
        s->used > AGENT_SESSION_BYTES || un > AGENT_SESSION_BYTES-s->used ||
        an > AGENT_SESSION_BYTES-s->used-un) return -1;
    memcpy(s->bytes+s->used,u,un);
    s->entries[s->count++] = (agent_session_entry){s->used,un};
    s->used += un;
    memcpy(s->bytes+s->used,a,an);
    s->entries[s->count++] = (agent_session_entry){s->used,an};
    s->used += an;
    return 0;
}
/* Drop one complete oldest turn; caller decides when eviction is allowed. */
static inline int agent_session_drop_oldest(agent_session *s)
{
    if (agent_session_validate(s) || s->count < 2) return -1;
    size_t cut = 0;
    for (size_t i=0;i<s->count;i++) {
        agent_session_entry e=s->entries[i];
        if (e.offset != cut || e.length > s->used-cut) return -1;
        cut += e.length;
    }
    if (cut != s->used) return -1;
    cut=s->entries[1].offset+s->entries[1].length;
    memmove(s->bytes,s->bytes+cut,s->used-cut);
    memset(s->bytes+s->used-cut,0,cut);
    s->used-=cut;
    s->count-=2;
    for (size_t i=0;i<s->count;i++) {
        s->entries[i]=s->entries[i+2];
        s->entries[i].offset-=cut;
    }
    memset(s->entries+s->count,0,2*sizeof s->entries[0]);
    return 0;
}
/* Predict explicit byte-budget trimming without mutating history. */
static inline int agent_session_trim_preview(const agent_session *s,size_t limit,
    size_t *turns,size_t *retained)
{
    if (!turns || !retained || agent_session_validate(s) || limit>AGENT_SESSION_BYTES)
        return -1;
    size_t cut=0,i=0;
    while (s->used-cut>limit) {
        cut=s->entries[i+1].offset+s->entries[i+1].length;
        i+=2;
    }
    *turns=i/2;
    *retained=s->used-cut;
    return 0;
}
/* Explicit byte-budget eviction; never split a conversation turn. */
static inline int agent_session_trim(agent_session *s, size_t limit)
{
    if (!s || s->used > AGENT_SESSION_BYTES ||
        s->count > AGENT_SESSION_MESSAGES || s->count % 2 ||
        limit > AGENT_SESSION_BYTES) return -1;
    size_t end=0;
    for (size_t i=0;i<s->count;i++) {
        agent_session_entry e=s->entries[i];
        if (e.offset!=end || e.length>s->used-end || (!(i%2) && !e.length)) return -1;
        end+=e.length;
    }
    if (end!=s->used) return -1;
    while (s->used > limit) {
        if (agent_session_drop_oldest(s)) return -1;
    }
    return 0;
}
/* Preview explicit turn retention without changing the session. */
static inline int agent_session_keep_preview(const agent_session *s,size_t limit,
    size_t *turns,size_t *retained)
{
    if (!turns || !retained || agent_session_validate(s) ||
        limit>AGENT_SESSION_MESSAGES/2) return -1;
    size_t remove=s->count/2>limit?s->count/2-limit:0;
    size_t cut=remove?s->entries[2*remove-1].offset+s->entries[2*remove-1].length:0;
    *turns=remove;
    *retained=s->used-cut;
    return 0;
}
/* Explicitly retain at most the newest complete turns. */
static inline int agent_session_keep_turns(agent_session *s,size_t limit)
{
    if (agent_session_validate(s) || limit>AGENT_SESSION_MESSAGES/2) return -1;
    while (s->count/2>limit)
        if (agent_session_drop_oldest(s)) return -1;
    return 0;
}
/* Explicitly reserve room for a future complete turn, including message slots. */
static inline int agent_session_reserve(agent_session *s, size_t bytes)
{
    if (!s || bytes>AGENT_SESSION_BYTES) return -1;
    if (agent_session_trim(s,AGENT_SESSION_BYTES-bytes)) return -1;
    if (s->count==AGENT_SESSION_MESSAGES && agent_session_drop_oldest(s)) return -1;
    return 0;
}
/* Non-destructive preflight; callers choose whether eviction is permitted. */
static inline int agent_session_can_reserve(const agent_session *s, size_t bytes)
{
    if (agent_session_validate(s) || bytes>AGENT_SESSION_BYTES) return -1;
    return s->count<=AGENT_SESSION_MESSAGES-2 && bytes<=AGENT_SESSION_BYTES-s->used;
}
/* Calculate complete turns to evict for a future byte reservation. */
static inline int agent_session_plan(const agent_session *s,size_t bytes,size_t *turns)
{
    if (!turns) return -1;
    *turns=0;
    if (agent_session_can_reserve(s,bytes)<0) return -1;
    size_t end=0;
    for (size_t i=0;i<s->count;i++) {
        agent_session_entry e=s->entries[i];
        if (e.offset!=end || e.length>s->used-end || (!(i%2)&&!e.length)) return -1;
        end+=e.length;
    }
    if (end!=s->used) return -1;
    size_t cut=0,i=0;
    while (s->used-cut>AGENT_SESSION_BYTES-bytes || s->count-i>AGENT_SESSION_MESSAGES-2) {
        if (i+2>s->count) return -1;
        cut=s->entries[i+1].offset+s->entries[i+1].length;
        i+=2;
    }
    *turns=i/2;
    return 0;
}
/* Measured input tokens and explicit output reserve, never byte estimates.
 * Returns 1 if input fits, 0 if compaction is needed, -1 if impossible. */
static inline int agent_session_token_preflight(size_t capacity,size_t used,size_t reserve,size_t incoming,size_t *reclaim)
{
    if (!reclaim) return -1;
    *reclaim=0;
    if (!capacity||reserve>capacity||used>capacity-reserve||incoming>capacity-reserve) return -1;
    size_t remaining=capacity-reserve-used;
    if (incoming<=remaining) return 1;
    *reclaim=incoming-remaining;
    return 0;
}
/* Remove exactly one complete indexed pair, keeping all other turns in
 * order. Validate first; zero the freed bytes and entries. */
static inline int agent_session_remove_turn(agent_session *s,size_t turn)
{
    if(agent_session_validate(s) || turn>=s->count/2) return -1;
    size_t index=2*turn;
    size_t start=s->entries[index].offset;
    size_t end=s->entries[index+1].offset+s->entries[index+1].length;
    size_t removed=end-start;
    memmove(s->bytes+start,s->bytes+end,s->used-end);
    memset(s->bytes+s->used-removed,0,removed);
    for(size_t i=index;i+2<s->count;++i) {
        s->entries[i]=s->entries[i+2];
        s->entries[i].offset-=removed;
    }
    s->count-=2;
    s->used-=removed;
    memset(s->entries+s->count,0,2*sizeof s->entries[0]);
    return 0;
}
#define AGENT_HISTORY_QUERY_MAX 4096u
/* Each entry counts a proper prefix, never the entire query. */
_Static_assert(AGENT_HISTORY_QUERY_MAX > 0u &&
    AGENT_HISTORY_QUERY_MAX - 1u <= UINT16_MAX,
    "history query limit must fit compact prefix table");
#define AGENT_HISTORY_MATCH_USER 1u
#define AGENT_HISTORY_MATCH_ASSISTANT 2u
/* Exact byte search in a single role, linear even for repetitive queries.
 * Do not concatenate messages or depend on NUL-terminated replies. */
static inline int agent_history_contains(const char *text,size_t n,
    const char *query,size_t qn,const uint16_t *prefix)
{
    size_t j=0;
    for(size_t i=0;i<n;++i) {
        while(j && text[i]!=query[j]) j=prefix[j-1];
        if(text[i]==query[j] && ++j==qn) return 1;
    }
    return 0;
}
/* Caller supplies one match bitmask per possible complete turn. Validation
 * occurs before writing results; only current entries receive match bits. */
static inline int agent_session_find(const agent_session *s,const char *query,size_t qn,
    unsigned char matches[AGENT_SESSION_MESSAGES/2])
{
    if(!matches || !query || !qn || qn>AGENT_HISTORY_QUERY_MAX || agent_session_validate(s)) return -1;
    uint16_t prefix[AGENT_HISTORY_QUERY_MAX];
    prefix[0]=0;
    for(size_t i=1,j=0;i<qn;++i) {
        while(j && query[i]!=query[j]) j=prefix[j-1];
        if(query[i]==query[j]) ++j;
        prefix[i]=(uint16_t)j;
    }
    memset(matches,0,AGENT_SESSION_MESSAGES/2);
    for(size_t i=0;i<s->count;i++) {
        agent_session_entry e=s->entries[i];
        if(agent_history_contains(s->bytes+e.offset,e.length,query,qn,prefix))
            matches[i/2]|=(i%2)?AGENT_HISTORY_MATCH_ASSISTANT:AGENT_HISTORY_MATCH_USER;
    }
    return 0;
}
/* Remove the newest complete turn without disturbing earlier messages. */
static inline int agent_session_drop_latest(agent_session *s)
{
    if (agent_session_validate(s) || s->count < 2) return -1;
    size_t start=s->entries[s->count-2].offset;
    memset(s->bytes+start,0,s->used-start);
    s->used=start;
    s->count-=2;
    memset(s->entries+s->count,0,2*sizeof s->entries[0]);
    return 0;
}
/* Borrow both messages of a complete turn, indexed oldest first. */
static inline int agent_session_turn(const agent_session *s,size_t turn,
    const char **user,size_t *un,const char **assistant,size_t *an)
{
    if (!user || !un || !assistant || !an || agent_session_validate(s) ||
        turn>=s->count/2) return -1;
    agent_session_entry u=s->entries[2*turn], a=s->entries[2*turn+1];
    *user=s->bytes+u.offset; *un=u.length;
    *assistant=s->bytes+a.offset; *an=a.length;
    return 0;
}
static inline int agent_session_turn_sizes(const agent_session *s,size_t turn,
    size_t *user_bytes,size_t *assistant_bytes)
{
    const char *u,*a;
    return agent_session_turn(s,turn,&u,user_bytes,&a,assistant_bytes);
}
/* Count stored bytes by conversation role without accessing message text. */
static inline int agent_session_role_bytes(const agent_session *s,size_t *user,size_t *assistant)
{
    if (!user || !assistant || user==assistant || agent_session_validate(s)) return -1;
    size_t u=0,a=0;
    for(size_t i=0;i<s->count;i+=2) {
        u+=s->entries[i].length;
        a+=s->entries[i+1].length;
    }
    *user=u;
    *assistant=a;
    return 0;
}
static inline void agent_session_clear(agent_session *s)
{
    if (s) memset(s,0,sizeof *s);
}
#endif
