/* SPDX-License-Identifier: Apache-2.0 */
#ifndef AGENT_H
#define AGENT_H
#include <stddef.h>
#define AGENT_LIMIT 1048576u
typedef struct { char *data; size_t len; } answer;
typedef int (*backend)(void *,const char *,size_t,answer *);
int agent_ask(backend,void *,const char *,size_t,answer *);
int agent_append(answer *,const char *,size_t);
#endif
