/* SPDX-License-Identifier: Apache-2.0 */
#include "provider.h"
#include "agent.h"
#if defined(__has_include)
# if __has_include("text_output.h")
#  include "text_output.h"
# endif
#endif
#include <assert.h>
#include <string.h>
#include <stdio.h>
static char payload[AGENT_LIMIT+1];
static int emit(ide_provider_sink sink,void *ctx,const char *bytes,size_t size)
{
    return sink(IDE_PROVIDER_CONTENT,(ide_provider_text){bytes,size},ctx);
}
ide_provider_result agent_output_provider_execute(const ide_provider *provider,
    const ide_provider_request *request,ide_provider_sink sink,void *ctx)
{
    assert(provider && request && sink && request->operation==IDE_PROVIDER_CHAT);
    const ide_provider_text prompt=request->messages[request->count-1].content;
    if (prompt.len==5 && !memcmp(prompt.data,"exact",5)) {
        memset(payload,'x',sizeof(payload));
        payload[0]='A';payload[1]='\r';payload[2]='\n';payload[3]='\0';
        if (emit(sink,ctx,payload,AGENT_LIMIT/2) ||
            emit(sink,ctx,payload+AGENT_LIMIT/2,AGENT_LIMIT/2)) return IDE_PROVIDER_SINK;
    } else if (prompt.len==4 && !memcmp(prompt.data,"over",4)) {
        memset(payload,'x',sizeof(payload));
        if (emit(sink,ctx,payload,AGENT_LIMIT) ||
            emit(sink,ctx,payload+AGENT_LIMIT,1)) return IDE_PROVIDER_SINK;
        assert(0);
    } else if (prompt.len==7 && !memcmp(prompt.data,"metrics",7)) {
#ifdef LIBAI_HAVE_TEXT_SUMMARY
        fputs("fixture output summary: enabled\n",stderr);
#else
        fputs("fixture output summary: legacy\n",stderr);
#endif
        if (emit(sink,ctx,"A\r",2) || emit(sink,ctx,"\n\xc3\xa9\nZ",5)) return IDE_PROVIDER_SINK;
    } else if (prompt.len==5 && !memcmp(prompt.data,"lines",5)) {
        if (emit(sink,ctx,"a\n\xc3\xa9\n",5)) return IDE_PROVIDER_SINK;
    } else if (prompt.len==5 && !memcmp(prompt.data,"empty",5)) {
        /* Empty completion is valid. */
    } else if (prompt.len==4 && !memcmp(prompt.data,"fail",4)) {
        if (emit(sink,ctx,"discard",7)) return IDE_PROVIDER_SINK;
        return IDE_PROVIDER_TRANSPORT;
    } else if (prompt.len==6 && !memcmp(prompt.data,"cancel",6)) {
        if (emit(sink,ctx,"discard",7)) return IDE_PROVIDER_SINK;
        return IDE_PROVIDER_CANCELLED;
    } else if (prompt.len==10 && !memcmp(prompt.data,"incomplete",10)) {
#ifdef LIBAI_HAVE_TEXT_OUTPUT
        fputs("fixture completion check: strict\n",stderr);
#else
        fputs("fixture completion check: legacy\n",stderr);
#endif
        if (emit(sink,ctx,"temporary",9)) return IDE_PROVIDER_SINK;
        return IDE_PROVIDER_OK;
    } else if (prompt.len==4 && !memcmp(prompt.data,"next",4)) {
        /* Exactly one previously successful pair. */
        assert(request->count==3 && request->messages[0].content.len==5 &&
            !memcmp(request->messages[0].content.data,"first",5));
        assert(request->messages[1].content.len==2 &&
            !memcmp(request->messages[1].content.data,"ok",2));
        if (emit(sink,ctx,"next",4)) return IDE_PROVIDER_SINK;
    } else {
        assert(prompt.len==5 && !memcmp(prompt.data,"first",5));
        if (emit(sink,ctx,"o",1) || emit(sink,ctx,"k",1)) return IDE_PROVIDER_SINK;
    }
    return sink(IDE_PROVIDER_DONE,(ide_provider_text){0},ctx)? IDE_PROVIDER_SINK:IDE_PROVIDER_OK;
}
