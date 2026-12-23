/* SPDX-License-Identifier: Apache-2.0 */
#ifndef AGENT_SESSION_H
#define AGENT_SESSION_H
#include <stddef.h>
#include <string.h>
#define AGENT_SESSION_BYTES 1048576u
#define AGENT_SESSION_MESSAGES 256u
typedef struct { size_t offset, length; } agent_session_entry;
typedef struct {
    char bytes[AGENT_SESSION_BYTES];
    agent_session_entry entries[AGENT_SESSION_MESSAGES];
    size_t used, count;
} agent_session;
/* Append a complete user/assistant pair atomically. No implicit eviction. */
static inline int agent_session_append(agent_session *s, const char *u, size_t un,
    const char *a, size_t an)
{
    if (!s || !u || !a || !un || s->count > AGENT_SESSION_MESSAGES-2 ||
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
static inline void agent_session_clear(agent_session *s)
{
    if (s) memset(s,0,sizeof *s);
}
#endif
