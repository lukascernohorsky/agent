/* SPDX-License-Identifier: Apache-2.0 */
#include "context_display.h"
#define CHECK(c) do { if (!(c)) return __LINE__; } while (0)
int main(void)
{
    unsigned out=999;
    libai_token_usage usage={.input=60,.known=LIBAI_USAGE_INPUT};
#ifdef LIBAI_HAVE_CONTEXT_USED_PERCENT
    CHECK(!agent_context_occupancy(usage,100,20,&out) && out==75);
    usage.input=0;
    CHECK(!agent_context_occupancy(usage,100,20,&out) && out==0);
    usage.input=80;
    CHECK(!agent_context_occupancy(usage,100,20,&out) && out==100);
    usage.input=200;
    CHECK(!agent_context_occupancy(usage,100,20,&out) && out==100);
#else
    CHECK(agent_context_occupancy(usage,100,20,&out)==-1 && out==0);
#endif
    CHECK(agent_context_occupancy(usage,0,20,&out)==-1 && out==0);
    CHECK(agent_context_occupancy(usage,20,20,&out)==-1 && out==0);
    CHECK(agent_context_occupancy(usage,100,20,0)==-1);
    usage.known=LIBAI_USAGE_OUTPUT;
    CHECK(agent_context_occupancy(usage,100,20,&out)==-1 && out==0);
    return 0;
}
