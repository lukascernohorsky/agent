/* SPDX-License-Identifier: Apache-2.0 */
#include "agent.h"
#include <string.h>

int agent_append(answer *a,const char *s,size_t n)
{
    if (!a || !a->data || a->len>AGENT_LIMIT || n>AGENT_LIMIT-a->len ||
        (n && !s)) return -1;
    if (n) memcpy(a->data+a->len,s,n);
    a->len+=n;
    return 0;
}
int agent_ask(backend run,void *ctx,const char *prompt,size_t n,answer *out)
{
    if (!out || !out->data) return -1;
    out->len=0;
    if (!run || !prompt || !n || n>AGENT_LIMIT || memchr(prompt,0,n)) return -1;
    if (run(ctx,prompt,n,out) || out->len>AGENT_LIMIT) {
        out->len=0;
        return -1;
    }
    return 0;
}
