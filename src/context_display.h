/* SPDX-License-Identifier: Apache-2.0 */
#ifndef AGENT_CONTEXT_DISPLAY_H
#define AGENT_CONTEXT_DISPLAY_H
#include "token_usage.h"
#if defined(__has_include)
# if __has_include("context_policy.h")
#  include "context_policy.h"
# endif
#endif
static inline int agent_context_occupancy(libai_token_usage usage,size_t capacity,
    size_t reserve,unsigned *out)
{
    if (!out) return -1;
    *out=0;
#ifdef LIBAI_HAVE_CONTEXT_USED_PERCENT
    if (!(usage.known & LIBAI_USAGE_INPUT)) return -1;
    return libai_context_used_percent((libai_model_context){.runtime_limit=capacity},
        usage.input,reserve,out);
#else
    (void)usage; (void)capacity; (void)reserve;
    return -1;
#endif
}
/* Remaining configured diagnostic input budget, not verified runtime space. */
static inline int agent_context_remaining(libai_token_usage usage,size_t capacity,
    size_t reserve,size_t *out)
{
    if (!out) return -1;
    *out=0;
    if (!(usage.known & LIBAI_USAGE_INPUT) || !capacity || reserve>=capacity) return -1;
    size_t budget=capacity-reserve;
    *out=usage.input<budget?budget-usage.input:0;
    return 0;
}
#ifdef LIBAI_HAVE_CONTEXT_REPORT
static inline int agent_runtime_context_report(size_t requested,size_t reported,
    libai_token_usage usage,size_t reserve,libai_context_report *out)
{
    return libai_context_make_report((libai_context_metadata){
        .requested_runtime_limit=requested,.reported_runtime_limit=reported},
        usage,reserve,out);
}
#endif
#endif
