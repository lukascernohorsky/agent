/* SPDX-License-Identifier: Apache-2.0 */
/* Staging-only controls must never reach the provider transport. */
#include "provider.h"
#include <stdio.h>
#include <stdlib.h>
ide_provider_result agent_draft_no_request(const ide_provider *provider,
    const ide_provider_request *r,ide_provider_sink sink,void *arg)
{
    (void)provider; (void)r; (void)sink; (void)arg;
    fputs("Unexpected draft provider request\n",stderr);
    exit(99);
}
