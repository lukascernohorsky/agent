/* SPDX-License-Identifier: Apache-2.0 */
/* Exact synchronous catalog dispatch, injected through the real CLI entry
 * point. Any other operation is a failure; no sockets are used. */
#include "llama_provider.h"
#include "ollama_tags.h"
#include "model_list.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define REQUIRE(c) do { if(!(c)) {fputs("Unexpected model catalog fixture dispatch\n",stderr);exit(99);} } while(0)
static int emit(ide_provider_sink sink,void *arg,const char *id)
{
    return sink(IDE_PROVIDER_MODEL,(ide_provider_text){id,strlen(id)},arg);
}
ide_provider_result agent_catalog_provider_execute(const ide_provider *provider,
    const ide_provider_request *request,ide_provider_sink sink,void *arg)
{
    REQUIRE(provider && provider->context && request && sink);
    if(request->operation==IDE_PROVIDER_MODELS) {
        static unsigned calls;
        const char *provider_name=getenv("AGENT_CATALOG_FIXTURE_PROVIDER");
        REQUIRE(provider_name && !request->count && !request->model.len);
        if(!strcmp(provider_name,"ollama")) {
            const ide_ollama_config *cfg=provider->context;
            REQUIRE(cfg->tags_url && !strcmp(cfg->tags_url,"http://127.0.0.1:1/api/tags") && cfg->timeout_ms==10000 && !cfg->chat_url);
        } else {
            const ide_llama_config *cfg=provider->context;
            REQUIRE(!strcmp(provider_name,"llama") && cfg->models_url && !strcmp(cfg->models_url,"http://127.0.0.1:1/v1/models") && cfg->timeout_ms==10000 && !cfg->chat_url);
        }
        fprintf(stderr,"Catalog fixture GET %u\n",++calls);
#ifdef LIBAI_HAVE_MODEL_LIST_RANKED_INDICES
        if(calls==1) fputs("Catalog fixture ranked available\n",stderr);
#ifdef LIBAI_HAVE_MODEL_LIST_PAGE_PLAN
        if(calls==1) fputs("Catalog fixture paged available\n",stderr);
#endif
#endif
#ifdef LIBAI_HAVE_MODEL_LIST_PAGE_PLAN
        if(getenv("AGENT_CATALOG_FIXTURE_PAGED")) {
            if(calls==1 || calls==2) {
                unsigned count=calls==1?40u:38u;
                for(unsigned i=1;i<=count;++i) {
                    if((calls==1 && (i==33 || i==34)) || (calls==2 && (i==1 || i==2))) {
                        REQUIRE(!emit(sink,arg,"test:current"));
                    } else if(calls==2 && i==3) {
                        REQUIRE(!emit(sink,arg,"prefix-model"));
                    } else if(calls==2 && i==4) {
                        REQUIRE(!emit(sink,arg,"model"));
                    } else if(calls==2 && i==5) {
                        REQUIRE(!emit(sink,arg,"Model-extra"));
                    } else {
                        char id[32];
                        snprintf(id,sizeof id,"model-%02u",i);
                        REQUIRE(!emit(sink,arg,id));
                    }
                }
                return IDE_PROVIDER_OK;
            }
            if(calls==3) {
                REQUIRE(!emit(sink,arg,"partial-page"));
                return IDE_PROVIDER_PROTOCOL;
            }
            if(calls==4) {
                REQUIRE(!emit(sink,arg,"model-one") && !emit(sink,arg,"model-two") &&
                    !emit(sink,arg,"model-three"));
                return IDE_PROVIDER_OK;
            }
            if(calls==5) return IDE_PROVIDER_OK;
            REQUIRE(0);
        }
#endif
        switch(calls) {
        case 1:
            if(getenv("AGENT_CATALOG_FIXTURE_RANKED")) {
                REQUIRE(!emit(sink,arg,"x-def") && !emit(sink,arg,"def-long") &&
                    !emit(sink,arg,"def") && !emit(sink,arg,"Def") && !emit(sink,arg,"def"));
                return IDE_PROVIDER_OK;
            }
            REQUIRE(!emit(sink,arg,"test:current") && !emit(sink,arg,"def") && !emit(sink,arg,"def") && !emit(sink,arg,"strange\033\\id"));
            return IDE_PROVIDER_OK;
        case 2:
            REQUIRE(!emit(sink,arg,"partial")); return IDE_PROVIDER_PROTOCOL;
        case 3: return IDE_PROVIDER_OK;
        case 4: {
            char oversized[1025];memset(oversized,'x',sizeof oversized);
            REQUIRE(sink(IDE_PROVIDER_MODEL,(ide_provider_text){oversized,sizeof oversized},arg)!=0);
            return IDE_PROVIDER_SINK;
        }
        case 5:
            for(unsigned i=0;i<256u;++i) REQUIRE(!emit(sink,arg,"x"));
            REQUIRE(emit(sink,arg,"overflow")!=0); return IDE_PROVIDER_SINK;
        case 6:
            REQUIRE(!emit(sink,arg,"new") && !emit(sink,arg,"def"));return IDE_PROVIDER_OK;
        case 7:
            REQUIRE(sink(IDE_PROVIDER_MODEL,(ide_provider_text){"bad\0id",6},arg)!=0);return IDE_PROVIDER_SINK;
        case 8: {
            char large[1024];memset(large,'z',sizeof large);
            for(unsigned i=0;i<63u;++i)
                REQUIRE(!sink(IDE_PROVIDER_MODEL,(ide_provider_text){large,sizeof large},arg));
            REQUIRE(sink(IDE_PROVIDER_MODEL,(ide_provider_text){large,sizeof large},arg)!=0);
            return IDE_PROVIDER_SINK;
        }
        default: REQUIRE(0);return IDE_PROVIDER_INVALID;
        }
    }
    REQUIRE(request->operation==IDE_PROVIDER_CHAT && request->model.data &&
        request->model.len==3 && !memcmp(request->model.data,"def",3) && request->count==1);
    fputs("Catalog fixture CHAT def\n",stderr);
#ifdef AGENT_ENABLE_TOKEN_USAGE
    REQUIRE(request->usage);*request->usage=(libai_token_usage){.input=64,.output=8,.known=LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT};
#endif
    REQUIRE(!sink(IDE_PROVIDER_CONTENT,(ide_provider_text){"ok",2},arg));
    REQUIRE(!sink(IDE_PROVIDER_DONE,(ide_provider_text){NULL,0},arg));
    return IDE_PROVIDER_OK;
}
#ifdef LIBAI_HAVE_OLLAMA_RUNTIME_CONTEXT
ide_provider_result agent_catalog_runtime_query(const char *url,long timeout,
    ide_provider_text model,const ide_cancel *cancel,
    libai_ollama_runtime_context *result,ide_provider_error *error)
{
    REQUIRE(url && !strcmp(url,"http://127.0.0.1:1/api/ps") && timeout==10000 &&
        model.len==12 && !memcmp(model.data,"test:current",12) && !cancel && result && error);
    fputs("Catalog fixture RUNTIME\n",stderr);*result=(libai_ollama_runtime_context){1,32768};return IDE_PROVIDER_OK;
}
#endif
