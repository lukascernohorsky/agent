/* SPDX-License-Identifier: Apache-2.0 */
/* Production CLI dispatch against isolated fixtures. No sockets. */
#include "ollama_tags.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define REQUIRE(c) do { if(!(c)) {fputs("Unexpected model info fixture dispatch\n",stderr);exit(99);} } while(0)
#ifdef LIBAI_HAVE_OLLAMA_MODEL_CONTEXT
ide_provider_result agent_info_model_query(const char *url,long timeout,
    ide_provider_text model,const ide_cancel *cancel,
    libai_ollama_model_context *out,ide_provider_error *error)
{
    static unsigned calls;
    REQUIRE(url && !strcmp(url,"http://127.0.0.1:1/api/show") && timeout==10000 && !cancel && out && error);
    ++calls;
    if(calls<=4u) REQUIRE(model.len==12 && !memcmp(model.data,"test:current",12));
    else REQUIRE(model.len==3 && !memcmp(model.data,"def",3));
    fprintf(stderr,"Model info fixture POST %u\n",calls);
    switch(calls) {
        case 1:*out=(libai_ollama_model_context){393216,65536};return IDE_PROVIDER_OK;
        case 2:return IDE_PROVIDER_TRANSPORT;
        case 3:*out=(libai_ollama_model_context){0,0};return IDE_PROVIDER_OK;
        case 4:*out=(libai_ollama_model_context){1000,0};return IDE_PROVIDER_OK;
        case 5:*out=(libai_ollama_model_context){131072,16384};return IDE_PROVIDER_OK;
        default:REQUIRE(0);return IDE_PROVIDER_INVALID;
    }
}
#endif
#ifdef LIBAI_HAVE_OLLAMA_RUNTIME_CONTEXT
ide_provider_result agent_info_runtime_query(const char *url,long timeout,
    ide_provider_text model,const ide_cancel *cancel,
    libai_ollama_runtime_context *out,ide_provider_error *error)
{
    REQUIRE(url && !strcmp(url,"http://127.0.0.1:1/api/ps") && timeout==10000 &&
        model.len==12 && !memcmp(model.data,"test:current",12) && !cancel && out && error);
    fputs("Model info fixture PS\n",stderr);*out=(libai_ollama_runtime_context){1,32768};return IDE_PROVIDER_OK;
}
#endif
ide_provider_result agent_info_provider_execute(const ide_provider *provider,
    const ide_provider_request *r,ide_provider_sink sink,void *arg)
{
    REQUIRE(provider && provider->context && r && sink);
    if(r->operation==IDE_PROVIDER_MODELS) {
        const ide_ollama_config *cfg=provider->context;
        REQUIRE(cfg->tags_url && !strcmp(cfg->tags_url,"http://127.0.0.1:1/api/tags") && cfg->timeout_ms==10000 && !cfg->chat_url);
        fputs("Model info fixture TAGS\n",stderr);
        REQUIRE(!sink(IDE_PROVIDER_MODEL,(ide_provider_text){"def",3},arg));return IDE_PROVIDER_OK;
    }
    REQUIRE(r->operation==IDE_PROVIDER_CHAT && r->model.len==12 && !memcmp(r->model.data,"test:current",12) && r->count==1);
    fputs("Model info fixture CHAT\n",stderr);
#ifdef AGENT_ENABLE_TOKEN_USAGE
    REQUIRE(r->usage);*r->usage=(libai_token_usage){.input=64,.output=8,.known=LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT};
#endif
    REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"ok",2},arg));
    REQUIRE(!sink(IDE_PROVIDER_DONE,(ide_provider_text){NULL,0},arg));
    return IDE_PROVIDER_OK;
}
