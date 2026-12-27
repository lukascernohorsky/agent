/* SPDX-License-Identifier: Apache-2.0 */
/* Isolated explicit CLI dispatch fixture: only these mock queries/chat
 * calls are possible. Compile production main with the two dispatch
 * symbols renamed, retaining the actual libai headers and constructors. */
#include "ollama_tags.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define REQUIRE(c) do { if(!(c)) {fputs("Unexpected fixture dispatch\n",stderr);exit(99);} } while(0)
#ifdef LIBAI_HAVE_OLLAMA_RUNTIME_CONTEXT
ide_provider_result agent_test_runtime_query(const char *url,long timeout,
    ide_provider_text model,const ide_cancel *cancel,
    libai_ollama_runtime_context *out,ide_provider_error *error)
{
    static unsigned calls;
    REQUIRE(url && !strcmp(url,"http://127.0.0.1:1/api/ps") &&
        timeout==10000 && model.len==12 && !memcmp(model.data,"test:current",12) &&
        !cancel && out && error);
    fprintf(stderr,"Runtime fixture GET %u\n",++calls);
    switch(calls) {
        case 1: case 3: *out=(libai_ollama_runtime_context){1,32768};return IDE_PROVIDER_OK;
        case 2: return IDE_PROVIDER_TRANSPORT;
        case 4: case 5: *out=(libai_ollama_runtime_context){1,0};return IDE_PROVIDER_OK;
        case 6: *out=(libai_ollama_runtime_context){0,0};return IDE_PROVIDER_OK;
        case 7: *out=(libai_ollama_runtime_context){1,16384};return IDE_PROVIDER_OK;
        case 8: return IDE_PROVIDER_PROTOCOL;
        default: REQUIRE(0);return IDE_PROVIDER_INVALID;
    }
}
#endif
ide_provider_result agent_test_provider_execute(const ide_provider *provider,
    const ide_provider_request *request,ide_provider_sink sink,void *arg)
{
    REQUIRE(provider && request && sink && request->operation==IDE_PROVIDER_CHAT &&
        request->model.len==12 && !memcmp(request->model.data,"test:current",12));
    fputs("Runtime fixture CHAT\n",stderr);
#ifdef AGENT_ENABLE_TOKEN_USAGE
    REQUIRE(request->usage);
    *request->usage=(libai_token_usage){.input=64,.output=8,
        .known=LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT};
#endif
    REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"ok",2},arg));
    REQUIRE(!sink(IDE_PROVIDER_DONE,(ide_provider_text){NULL,0},arg));
    return IDE_PROVIDER_OK;
}
