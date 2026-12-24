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
#ifdef LIBAI_HAVE_CONTEXT_REPORT
    libai_context_report r;
    usage=(libai_token_usage){.input=14336,.known=LIBAI_USAGE_INPUT};
    CHECK(!agent_runtime_context_report(32768,0,usage,4096,&r) &&
        r.runtime_status==LIBAI_RUNTIME_REQUESTED && !r.effective_capacity &&
        !r.utilization_known && r.pressure==LIBAI_CONTEXT_UNKNOWN);
    CHECK(!agent_runtime_context_report(32768,32768,usage,4096,&r) &&
        r.runtime_status==LIBAI_RUNTIME_MATCHED && r.input_budget==28672 &&
        r.input_remaining==14336 && r.used_percent==50 && r.utilization_known);
    CHECK(!agent_runtime_context_report(32768,16384,usage,4096,&r) &&
        r.runtime_status==LIBAI_RUNTIME_DIFFERENT && r.pressure==LIBAI_CONTEXT_FULL &&
        !r.input_remaining && r.used_percent==100);
    CHECK(!agent_runtime_context_report(0,0,usage,0,&r) &&
        r.runtime_status==LIBAI_RUNTIME_UNKNOWN && !r.utilization_known);
#endif
    CHECK(agent_context_occupancy(usage,0,20,&out)==-1 && out==0);
    CHECK(agent_context_occupancy(usage,20,20,&out)==-1 && out==0);
    CHECK(agent_context_occupancy(usage,100,20,0)==-1);
    usage.known=LIBAI_USAGE_OUTPUT;
    CHECK(agent_context_occupancy(usage,100,20,&out)==-1 && out==0);
    size_t remaining=999;
    usage=(libai_token_usage){.input=60,.known=LIBAI_USAGE_INPUT};
    CHECK(!agent_context_remaining(usage,100,20,&remaining) && remaining==20);
    usage.input=0;
    CHECK(!agent_context_remaining(usage,100,20,&remaining) && remaining==80);
    usage.input=80;
    CHECK(!agent_context_remaining(usage,100,20,&remaining) && !remaining);
    usage.input=200;
    CHECK(!agent_context_remaining(usage,100,20,&remaining) && !remaining);
    CHECK(agent_context_remaining(usage,0,20,&remaining)==-1 && !remaining);
    CHECK(agent_context_remaining(usage,20,20,&remaining)==-1 && !remaining);
    CHECK(agent_context_remaining(usage,100,20,0)==-1);
    usage.known=LIBAI_USAGE_OUTPUT;
    CHECK(agent_context_remaining(usage,100,20,&remaining)==-1 && !remaining);
    return 0;
}
