/* SPDX-License-Identifier: Apache-2.0 */
#include "agent.h"
#include "session.h"
#include "session_archive.h"
#include "tui_input.h"
#include "workspace.h"
#include "http.h"
#include "llama_provider.h"
#include "ollama_tags.h"
#if defined(__has_include)
# if __has_include("context_session.h")
#  include "context_session.h"
# endif
# if __has_include("text_output.h")
#  include "text_output.h"
# endif
# if __has_include("model_list.h")
#  include "model_list.h"
# endif
#endif
#ifdef AGENT_ENABLE_TOKEN_USAGE
#include "token_usage.h"
#include "context_display.h"
#endif
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <limits.h>
#include <string.h>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#include <windows.h>
#endif
#if defined(AGENT_ENABLE_TOKEN_USAGE) && defined(LIBAI_HAVE_COMPLETION_CACHE_DETAILS) && defined(LIBAI_HAVE_STOP_SEQUENCES)
#define AGENT_HAVE_CACHE_DETAILS 1
#endif
#if defined(AGENT_HAVE_CACHE_DETAILS) && defined(LIBAI_HAVE_TEXT_OUTPUT) && defined(LIBAI_HAVE_RESPONSE_SUMMARY)
#define AGENT_HAVE_RESPONSE_SUMMARY 1
#endif
typedef struct {ide_provider provider; const char *model; agent_session *session; int wire; int history_incomplete; size_t context_capacity, context_reserve;
    const char *runtime_url; /* explicitly configured full endpoint, never derived */
    const char *models_url;
    const char *model_info_url;
    ide_provider models_provider;
    int model_info_observed;
    size_t model_limit, serving_limit;
#ifdef LIBAI_HAVE_TEXT_OUTPUT
    libai_text_metrics last_output;
    int last_output_known;
#ifdef AGENT_HAVE_RESPONSE_SUMMARY
    libai_response_summary response_summary;
#elif defined(LIBAI_HAVE_TEXT_SUMMARY)
    libai_text_summary output_summary;
#else
    size_t output_replies,output_bytes,output_lines,output_breaks;
#endif
    int output_total_failed;
#endif
    int runtime_observed, runtime_loaded;
    size_t runtime_limit;
#ifdef LIBAI_HAVE_CONTEXT_SESSION
    libai_context_session context;
#elif defined(AGENT_ENABLE_TOKEN_USAGE)
    libai_token_usage last_usage;
#endif
#ifdef AGENT_HAVE_CACHE_DETAILS
    const libai_ollama_stop_config *detailed_ollama;
    const libai_llama_stop_config *detailed_llama;
    libai_completion_details last_details;
#if defined(LIBAI_HAVE_CACHE_SUMMARY) && !defined(AGENT_HAVE_RESPONSE_SUMMARY)
    libai_cache_summary cache_summary;
    int cache_summary_failed;
#endif
#endif
} client;
#ifdef AGENT_ENABLE_TOKEN_USAGE
static libai_token_usage client_usage(const client *c)
{
#ifdef LIBAI_HAVE_CONTEXT_SESSION
    return c->context.usage;
#else
    return c->last_usage;
#endif
}
static void client_observe_usage(client *c,libai_token_usage usage)
{
#ifdef LIBAI_HAVE_CONTEXT_SESSION
    libai_context_session_observe_usage(&c->context,usage);
#else
    c->last_usage=usage;
#endif
}
#if defined(AGENT_HAVE_CACHE_DETAILS) && defined(LIBAI_HAVE_CACHE_SUMMARY)
static void show_cache_summary(const client *c)
{
#ifdef AGENT_HAVE_RESPONSE_SUMMARY
    const libai_cache_summary *s=&c->response_summary.cache;
    if(c->output_total_failed) {
#else
    const libai_cache_summary *s=&c->cache_summary;
    if(c->cache_summary_failed) {
#endif
        fputs("Process cache summary unavailable (accounting limit exceeded)\n",stderr);
        return;
    }
#ifdef LIBAI_HAVE_CACHE_REPORT
    libai_cache_report report;
    if(libai_cache_summary_report(s,&report)) {
        fputs("Process cache summary unavailable (invalid accounting)\n",stderr);
        return;
    }
#endif
    fprintf(stderr,"Process successful detailed completions: %zu\n",s->usage.completions);
    if(!s->usage.completions) return;
    if(s->cached_measured)
        fprintf(stderr,"Measured cached input sum: %zu tokens (%zu/%zu completions)\n",
            s->cached_tokens,s->cached_measured,s->usage.completions);
    else fputs("Measured cached input sum: unavailable (0 measured completions)\n",stderr);
#ifdef LIBAI_HAVE_CACHE_REPORT
    if(report.measured_known)
        fprintf(stderr,"Measured paired uncached input sum: %zu tokens (%zu/%zu completions)\n",
            report.uncached_tokens,report.measured,report.completions);
    else fputs("Measured paired uncached input sum: unavailable (0 paired completions)\n",stderr);
    if(report.ratio_known)
        fprintf(stderr,"Measured paired cached fraction: %zu/%zu tokens (%zu/%zu completions)\n",
            report.cached_tokens,report.input_tokens,report.measured,report.completions);
    else if(report.measured_known)
        fputs("Measured paired cached fraction: unavailable (zero measured input)\n",stderr);
    else fputs("Measured paired cached fraction: unavailable (0 paired completions)\n",stderr);
#else
    if(s->paired_measured)
        fprintf(stderr,"Measured paired uncached input sum: %zu tokens (%zu/%zu completions)\n",
            s->paired_input_tokens-s->paired_cached_tokens,s->paired_measured,s->usage.completions);
    else fputs("Measured paired uncached input sum: unavailable (0 paired completions)\n",stderr);
#endif
}
#endif
static void client_invalidate_usage(client *c)
{
    client_observe_usage(c,(libai_token_usage){0});
#ifdef AGENT_HAVE_CACHE_DETAILS
    c->last_details=(libai_completion_details){0};
#endif
}
#endif
static void client_invalidate_output(client *c)
{
#ifdef LIBAI_HAVE_TEXT_OUTPUT
    c->last_output=(libai_text_metrics){0};
    c->last_output_known=0;
#else
    (void)c;
#endif
}
static void client_show_output(const client *c)
{
#ifdef LIBAI_HAVE_TEXT_OUTPUT
    if(c->last_output_known) {
        const libai_text_metrics *m=&c->last_output;
        fprintf(stderr,"Visible output: %zu bytes; %zu logical lines; %zu LF breaks; final LF: %s (not tokens or screen rows)\n",
            m->bytes,m->lines,m->line_breaks,m->ends_with_lf?"yes":"no");
    } else fputs("Visible output: unavailable (no completed reply for the current observation)\n",stderr);
#else
    (void)c;
    fputs("Visible output: unavailable (requires newer libai text-output support)\n",stderr);
#endif
}
#ifdef LIBAI_HAVE_TEXT_OUTPUT
static void client_add_output(client *c,const libai_text_metrics *m
#ifdef AGENT_HAVE_RESPONSE_SUMMARY
    ,const libai_completion_details *details
#endif
    )
{
    if(!c->session || c->output_total_failed) return;
#ifdef AGENT_HAVE_RESPONSE_SUMMARY
    /* Both reports cover the same completed response. No partial accounting
     * is published if either text or usage cannot be represented. */
    if(libai_response_summary_add(&c->response_summary,0,m,details))
        c->output_total_failed=1;
#elif defined(LIBAI_HAVE_TEXT_SUMMARY)
    /* Called only on a successful completed-output finish. Failed and
     * incomplete attempts never reach this accounting path. */
    if(libai_text_summary_add(&c->output_summary,0,m))
        c->output_total_failed=1;
#else
    if(c->output_replies==SIZE_MAX || m->bytes>SIZE_MAX-c->output_bytes ||
       m->lines>SIZE_MAX-c->output_lines || m->line_breaks>SIZE_MAX-c->output_breaks) {
        c->output_total_failed=1;
        return;
    }
    ++c->output_replies;
    c->output_bytes+=m->bytes;
    c->output_lines+=m->lines;
    c->output_breaks+=m->line_breaks;
#endif
}
#endif
static void client_show_output_total(const client *c)
{
#ifdef LIBAI_HAVE_TEXT_OUTPUT
    if(c->output_total_failed) {
        fputs("Process visible output: unavailable (accounting limit exceeded)\n",stderr);
        return;
    }
#ifdef LIBAI_HAVE_TEXT_SUMMARY
#ifdef AGENT_HAVE_RESPONSE_SUMMARY
    const libai_text_summary *s=&c->response_summary.text;
#else
    const libai_text_summary *s=&c->output_summary;
#endif
    fprintf(stderr,"Process visible output: %zu completed replies; %zu bytes; %zu logical lines; %zu LF breaks\n",
        s->completions,s->bytes,s->lines,s->line_breaks);
    fprintf(stderr,"Process visible reply boundaries: %zu empty; %zu final LF; %zu nonempty without final LF\n",
        s->empty_completions,s->lf_terminated,s->completions-s->empty_completions-s->lf_terminated);
#else
    fprintf(stderr,"Process visible output: %zu completed replies; %zu bytes; %zu logical lines; %zu LF breaks\n",
        c->output_replies,c->output_bytes,c->output_lines,c->output_breaks);
#endif
#else
    (void)c;
    fputs("Process visible output: unavailable (requires newer libai text-output support)\n",stderr);
#endif
}
static void client_context_begin(client *c,size_t requested)
{
    client_invalidate_output(c);
    c->runtime_observed=0;
    c->runtime_loaded=0;
    c->runtime_limit=0;
    c->model_info_observed=0;
    c->model_limit=0;
    c->serving_limit=0;
#ifdef AGENT_HAVE_CACHE_DETAILS
    c->last_details=(libai_completion_details){0};
#endif
#ifdef LIBAI_HAVE_CONTEXT_SESSION
    c->context=libai_context_session_begin(0,requested);
#else
    (void)requested;
# ifdef AGENT_ENABLE_TOKEN_USAGE
    client_invalidate_usage(c);
# endif
#endif
}
static void show_runtime_context(const client *c,size_t requested)
{
    if(c->runtime_observed && c->runtime_limit) {
        fprintf(stderr,"Runtime context capacity: %zu tokens (last explicit /api/ps observation; not current verification)\n",c->runtime_limit);
        if(requested)
            fprintf(stderr,"Requested runtime limit %zu: %s last observation\n",
                requested,requested==c->runtime_limit?"matches":"differs from");
    } else {
        fprintf(stderr,"Runtime context capacity: unknown%s\n",
            requested?" (requested limit not verified)":"");
        if(c->runtime_observed)
            fprintf(stderr,"Last runtime observation: %s\n",
                c->runtime_loaded?"model loaded; context length not reported":"selected model not loaded");
    }
}
static void refresh_runtime_context(client *c,size_t requested)
{
    if(!c->runtime_url || !*c->runtime_url) {
        fputs("Runtime context refresh unavailable; configure AGENT_OLLAMA_PS_URL for Ollama\n",stderr);
        return;
    }
#ifdef LIBAI_HAVE_OLLAMA_RUNTIME_CONTEXT
    libai_ollama_runtime_context next={0};
    ide_provider_error error={0};
    /* The query is synchronous: a model selection cannot interleave. */
    ide_provider_result r=libai_ollama_runtime_query(c->runtime_url,10000,
        (ide_provider_text){c->model,strlen(c->model)},NULL,&next,&error);
    if(r!=IDE_PROVIDER_OK) {
        fputs(c->runtime_observed?
            "Runtime context refresh failed; previous observation retained\n":
            "Runtime context refresh failed; no observation available\n",stderr);
        return;
    }
    size_t limit=next.loaded?next.runtime_limit:0;
#ifdef AGENT_HAVE_CACHE_DETAILS
    if(!limit || c->runtime_limit!=limit) c->last_details=(libai_completion_details){0};
#endif
#ifdef LIBAI_HAVE_CONTEXT_SESSION
    libai_context_session_observe_runtime(&c->context,limit);
    /* Older shared-session versions did not invalidate 0 -> 0. An
     * explicit unknown/unloaded observation always invalidates usage. */
    if(!limit) libai_context_session_observe_usage(&c->context,(libai_token_usage){0});
#elif defined(AGENT_ENABLE_TOKEN_USAGE)
    if(!limit || c->runtime_limit!=limit) client_invalidate_usage(c);
#endif
    c->runtime_observed=1;
    c->runtime_loaded=next.loaded;
    c->runtime_limit=limit;
    show_runtime_context(c,requested);
#else
    (void)requested;
    fputs("Runtime context refresh requires a newer libai build\n",stderr);
#endif
}
/* Architecture/serving metadata is diagnostic only. Do not feed it into
 * the loaded-runtime observation, configured budget or measured usage. */
static void show_model_info(const client *c)
{
    const char *origin=" (last explicit /api/show observation; not current verification)";
    if(c->model_info_observed && c->model_limit)
        fprintf(stderr,"Architecture model context maximum: %zu tokens%s\n",c->model_limit,origin);
    else fputs("Architecture model context maximum: unknown\n",stderr);
    if(c->model_info_observed && c->serving_limit)
        fprintf(stderr,"Server-reported serving context: %zu tokens%s\n",c->serving_limit,origin);
    else fputs("Server-reported serving context: unknown\n",stderr);
    if(c->model_info_observed)
        fputs("Model metadata does not establish a loaded runtime allocation or change requested limits.\n",stderr);
}
static void refresh_model_info(client *c)
{
    if(!c->model_info_url || !*c->model_info_url) {
        fputs("Model info unavailable; configure AGENT_MODEL_INFO_URL for Ollama\n",stderr);
        return;
    }
#ifdef LIBAI_HAVE_OLLAMA_MODEL_CONTEXT
    libai_ollama_model_context next={0};
    ide_provider_error error={0};
    ide_provider_result r=libai_ollama_model_context_query(c->model_info_url,10000,
        (ide_provider_text){c->model,strlen(c->model)},NULL,&next,&error);
    if(r!=IDE_PROVIDER_OK) {
        fputs(c->model_info_observed?"Model info request failed; previous observation retained\n":
            "Model info request failed; no observation available\n",stderr);
        return;
    }
    c->model_info_observed=1;
    c->model_limit=next.model_limit;
    c->serving_limit=next.serving_limit;
    show_model_info(c);
#else
    fputs("Model info requires a newer libai build\n",stderr);
#endif
}
/* Display opaque server identifiers without allowing control sequences or
 * ambiguous escapes in the terminal. The selected ID retains exact bytes. */
static void print_model(FILE *stream,const char *model,size_t n)
{
    for(size_t i=0;i<n;++i) {
        unsigned char ch=(unsigned char)model[i];
        if(ch>=32 && ch<=126 && ch!='\\') fputc(ch,stream);
        else fprintf(stream,"\\x%02X",(unsigned)ch);
    }
}
/* Native CLI staging is strictly local until an explicit send. */
typedef struct {
    char bytes[AGENT_LIMIT];
    size_t used, lines;
    int capture; /* 0 idle, 1 collecting, 2 invalid/drain */
} native_draft;
static void draft_reset(native_draft *d)
{
    memset(d->bytes,0,d->used); d->used=d->lines=0; d->capture=0;
}
static int draft_exact(const char *text,size_t n,const char *command)
{return n==strlen(command) && !memcmp(text,command,n);}
/* Caller normalized terminal CRLF; entire invalid line was drained. */
static void draft_line(native_draft *d,const char *text,size_t n,int invalid,int *status)
{
    if(!invalid && draft_exact(text,n,"/draft-abort")) {
        draft_reset(d); fputs("Draft capture discarded\n",stderr); return;
    }
    if(!invalid && draft_exact(text,n,"/draft-end")) {
        if(d->capture==2) fputs("Draft capture rejected; no draft staged\n",stderr);
        else if(!d->used) fputs("No draft staged\n",stderr);
        else fprintf(stderr,"Draft staged: %zu bytes\n",d->used);
        if(!d->used) draft_reset(d); else d->capture=0;
        return;
    }
    if(d->capture==2) return;
    /* Remove precisely one slash from escaped delimiters. */
    size_t slashes=0;
    while(slashes<n && text[slashes]=='/') ++slashes;
    if(slashes>=2 && (draft_exact(text+slashes-1,n-slashes+1,"/draft-end") ||
                      draft_exact(text+slashes-1,n-slashes+1,"/draft-abort"))) {++text;--n;}
    size_t sep=d->lines!=0;
    if(invalid || sep>AGENT_LIMIT-d->used || n>AGENT_LIMIT-d->used-sep) {
        draft_reset(d); d->capture=2; *status=2;
        fputs("Invalid or oversized draft capture; use /draft-end or /draft-abort\n",stderr);return;
    }
    if(sep) d->bytes[d->used++]='\n';
    memcpy(d->bytes+d->used,text,n); d->used+=n; ++d->lines;
}
/* 0 ordinary line, 1 handled locally, 2 explicit staged send. Reserve
 * known command + whitespace to prevent accidental requests on typo args. */
static int draft_command(native_draft *d,const char *text,size_t n)
{
    static const char *names[]={"/draft-begin","/draft-end","/draft-abort","/draft-show","/draft-info","/draft-send","/draft-discard"};
    size_t cmd;
    for(cmd=0;cmd<sizeof names/sizeof names[0];++cmd) {
        size_t k=strlen(names[cmd]);
        if(n>=k && !memcmp(text,names[cmd],k) && (n==k || text[k]==' ' || text[k]=='\t')) {
            if(n!=k) {fprintf(stderr,"Usage: %s\n",names[cmd]);return 1;}
            break;
        }
    }
    if(cmd==sizeof names/sizeof names[0]) return 0;
    if(cmd==0) {
        if(d->used) fputs("Draft already staged; send or discard it first\n",stderr);
        else {draft_reset(d);d->capture=1;fputs("Enter literal lines; /draft-end stages, /draft-abort discards. Escape delimiters with an extra slash.\n",stderr);}
    } else if(cmd==1 || cmd==2) fputs("No active draft capture\n",stderr);
    else if(cmd==6) {draft_reset(d);fputs("Staged draft discarded\n",stderr);}
    else if(!d->used) fputs("No staged draft\n",stderr);
    else if(cmd==3) {fputs("Draft (escaped bytes): ",stderr);print_model(stderr,d->bytes,d->used);fputc('\n',stderr);}
    else if(cmd==4) fprintf(stderr,"Lines: %zu; bytes: %zu (not tokens)\n",d->lines,d->used);
    else return 2;
    return 1;
}
#ifdef LIBAI_HAVE_MODEL_LIST
#define AGENT_MODELS_MAX 256u
#define AGENT_MODELS_BYTES 65536u
#define AGENT_MODEL_ID_MAX 1024u
#if defined(LIBAI_HAVE_MODEL_LIST_PAGE_PLAN) && defined(LIBAI_HAVE_MODEL_LIST_RANKED_SELECTION) && defined(LIBAI_HAVE_MODEL_LIST_RANKED_INDICES)
#define AGENT_HAVE_MODEL_PAGES 1
#define AGENT_MODEL_PAGE_SIZE 16u
#define AGENT_MODEL_QUERY_MAX 4096u
#endif
typedef struct {
    char text[2][AGENT_MODELS_BYTES];
    libai_model_list_entry entries[2][AGENT_MODELS_MAX];
    libai_model_list current,spare;
    int observed;
    char selected[AGENT_MODEL_ID_MAX+1u];
#ifdef AGENT_HAVE_MODEL_PAGES
    char page_query[AGENT_MODEL_QUERY_MAX];
    size_t page_query_len,page_offset;
    int page_enabled,page_follow;
#endif
} model_catalog;
static void catalog_begin(model_catalog *c)
{
    c->current=libai_model_list_begin(c->text[0],sizeof c->text[0],c->entries[0],AGENT_MODELS_MAX);
    c->spare=libai_model_list_begin(c->text[1],sizeof c->text[1],c->entries[1],AGENT_MODELS_MAX);
}
static int catalog_sink(ide_provider_event event,ide_provider_text text,void *arg)
{
    if(event!=IDE_PROVIDER_MODEL || !text.data || !text.len || text.len>AGENT_MODEL_ID_MAX ||
       memchr(text.data,0,text.len)) return -1;
    return libai_model_list_sink(event,text,arg);
}
static void catalog_show(const client *c,const model_catalog *catalog)
{
    if(!catalog->observed) {fputs("Model catalog unavailable; use /models-refresh\n",stderr);return;}
    fprintf(stderr,"Model catalog: %zu entries (last successful explicit refresh; not current verification)\n",catalog->current.count);
    for(size_t i=0;i<catalog->current.count;++i) {
        ide_provider_text id;
        if(libai_model_list_get(&catalog->current,i,&id)) return;
        fprintf(stderr,"  %zu%s ",i+1,strlen(c->model)==id.len && !memcmp(c->model,id.data,id.len)?" *":"  ");
        print_model(stderr,id.data,id.len);
        fputc('\n',stderr);
    }
}
#ifdef LIBAI_HAVE_MODEL_LIST_RANKED_INDICES
static void catalog_find(const client *c,model_catalog *catalog,const char *arg,size_t n)
{
    while(n && (*arg==' ' || *arg=='\t')) {++arg;--n;}
    if(!n) {fputs("Usage: /models-find LITERAL\n",stderr);return;}
    if(!catalog->observed) {fputs("Model catalog unavailable; use /models-refresh\n",stderr);return;}
    size_t indices[AGENT_MODELS_MAX],count;
    if(libai_model_list_query_ranked_indices(&catalog->current,
        (ide_provider_text){arg,n},LIBAI_MODEL_QUERY_ASCII_ICASE,
        indices,AGENT_MODELS_MAX,&count)) {
        fputs("Model catalog search unavailable\n",stderr);return;
    }
#ifdef AGENT_HAVE_MODEL_PAGES
    catalog->page_enabled=0;
#endif
    fprintf(stderr,"Model catalog matches: %zu (original entry numbers)\n",count);
    for(size_t i=0;i<count;++i) {
        ide_provider_text id;
        if(libai_model_list_get(&catalog->current,indices[i],&id)) return;
        fprintf(stderr,"  %zu%s ",indices[i]+1,strlen(c->model)==id.len && !memcmp(c->model,id.data,id.len)?" *":"  ");
        print_model(stderr,id.data,id.len);
        fputc('\n',stderr);
    }
}
#endif
#ifdef AGENT_HAVE_MODEL_PAGES
typedef struct {
    libai_model_list_page_plan page;
    size_t indices[AGENT_MODEL_PAGE_SIZE],total,selected_row;
} catalog_page;
/* The active model ID is owned by the client, not the refreshed list.
 * Resolve its exact row without first-entry fallback, then let libai
 * calculate geometry and fill only the bounded page mapping. */
static int catalog_prepare_page(const client *c,const libai_model_list *list,
    ide_provider_text query,size_t offset,int follow,catalog_page *out)
{
    const unsigned flags=LIBAI_MODEL_QUERY_ASCII_ICASE;
    const ide_provider_text previous={c->model,strlen(c->model)};
    libai_model_selection selection;
    size_t written,total;
    int result=query.len?
        libai_model_list_query_ranked_select(list,query,flags,previous,0,&selection,&out->selected_row):
        libai_model_list_query_select(list,query,flags,previous,0,&selection,&out->selected_row);
    if(result || libai_model_list_query_count(list,query,flags,&out->total) ||
       libai_model_list_plan_page(out->total,AGENT_MODEL_PAGE_SIZE,offset,out->selected_row,follow,&out->page)) return -1;
    result=query.len?
        libai_model_list_query_ranked_page(list,query,flags,out->page.offset,out->indices,AGENT_MODEL_PAGE_SIZE,&written,&total):
        libai_model_list_query_page(list,query,flags,out->page.offset,out->indices,AGENT_MODEL_PAGE_SIZE,&written,&total);
    return result || written!=out->page.written || total!=out->total ? -1 : 0;
}
static void catalog_display_page(const client *c,const model_catalog *catalog,const catalog_page *view)
{
    const libai_model_list_page_plan *page=&view->page;
    fprintf(stderr,"Model catalog page: %zu of %zu; %zu %s (original entry numbers)\n",
        page->pages?page->number+1:0,page->pages,view->total,catalog->page_query_len?"matches":"entries");
    fprintf(stderr,"Active model: %s in this view; follow on refresh: %s\n",
        view->selected_row==SIZE_MAX?"not listed":page->selected_in_page==SIZE_MAX?"on another page":"visible",
        catalog->page_follow?"on":"off");
    for(size_t i=0;i<page->written;++i) {
        ide_provider_text id;
        size_t index=view->indices[i];
        if(libai_model_list_get(&catalog->current,index,&id)) return;
        fprintf(stderr,"  %zu%s ",index+1,strlen(c->model)==id.len && !memcmp(c->model,id.data,id.len)?" *":"  ");
        print_model(stderr,id.data,id.len);
        fputc('\n',stderr);
    }
}
static void catalog_set_page(const client *c,model_catalog *catalog,
    ide_provider_text query,size_t offset,int follow)
{
    if(!catalog->observed) {fputs("Model catalog unavailable; use /models-refresh\n",stderr);return;}
    catalog_page view;
    if(catalog_prepare_page(c,&catalog->current,query,offset,follow,&view)) {
        fputs("Model catalog page unavailable\n",stderr);return;
    }
    if(query.len) memmove(catalog->page_query,query.data,query.len);
    catalog->page_query_len=query.len;
    catalog->page_enabled=1;catalog->page_follow=follow;catalog->page_offset=view.page.offset;
    catalog_display_page(c,catalog,&view);
}
static void catalog_page_command(const client *c,model_catalog *catalog,const char *arg,size_t n)
{
    while(n && (*arg==' ' || *arg=='\t')) {++arg;--n;}
    while(n && (arg[n-1]==' ' || arg[n-1]=='\t')) --n;
    ide_provider_text query={catalog->page_query,catalog->page_enabled?catalog->page_query_len:0};
    size_t offset=catalog->page_enabled?catalog->page_offset:0;
    int follow=catalog->page_enabled?catalog->page_follow:0;
    if(!n) {catalog_set_page(c,catalog,query,offset,follow);return;}
    if(n==3 && !memcmp(arg,"all",3)) {
        catalog_set_page(c,catalog,(ide_provider_text){0},0,0);return;
    }
    if(n==8 && !memcmp(arg,"selected",8)) {
        catalog_set_page(c,catalog,query,offset,1);return;
    }
    if(n==4 && !memcmp(arg,"next",4)) offset+=AGENT_MODEL_PAGE_SIZE;
    else if(n==4 && !memcmp(arg,"prev",4)) offset=offset>=AGENT_MODEL_PAGE_SIZE?offset-AGENT_MODEL_PAGE_SIZE:0;
    else {
        /* Decimal page number, not an original model entry number. Bound
         * it by the maximum catalog size before multiplication. */
        const size_t max_pages=(AGENT_MODELS_MAX+AGENT_MODEL_PAGE_SIZE-1)/AGENT_MODEL_PAGE_SIZE;
        size_t number=0;
        for(size_t i=0;i<n;++i) {
            if(arg[i]<'0' || arg[i]>'9' || number>(max_pages-(size_t)(arg[i]-'0'))/10) goto usage;
            number=number*10+(size_t)(arg[i]-'0');
        }
        if(!number || number>max_pages) goto usage;
        offset=(number-1)*AGENT_MODEL_PAGE_SIZE;
    }
    catalog_set_page(c,catalog,query,offset,0);return;
usage:
    fputs("Usage: /models-page [N|next|prev|selected|all]\n",stderr);
}
static void catalog_find_page(const client *c,model_catalog *catalog,const char *arg,size_t n)
{
    while(n && (*arg==' ' || *arg=='\t')) {++arg;--n;}
    if(!n || n>AGENT_MODEL_QUERY_MAX) {
        fputs("Usage: /models-find-page LITERAL (1 to 4096 bytes)\n",stderr);return;
    }
    catalog_set_page(c,catalog,(ide_provider_text){arg,n},0,0);
}
#endif
static void catalog_refresh(const client *c,model_catalog *catalog)
{
    if(!c->models_url || !*c->models_url) {
        fputs("Model catalog refresh unavailable; configure AGENT_MODELS_URL\n",stderr);return;
    }
    libai_model_list_reset(&catalog->spare);
    const ide_provider_request request={.operation=IDE_PROVIDER_MODELS};
    ide_provider_result r=ide_provider_execute(&c->models_provider,&request,catalog_sink,&catalog->spare);
    if(r!=IDE_PROVIDER_OK) {
        libai_model_list_reset(&catalog->spare);
        fputs(catalog->observed?"Model catalog refresh failed; previous catalog retained\n":
            "Model catalog refresh failed; no catalog available\n",stderr);
        return;
    }
#ifdef AGENT_HAVE_MODEL_PAGES
    catalog_page view;
    if(catalog->page_enabled && catalog_prepare_page(c,&catalog->spare,
        (ide_provider_text){catalog->page_query,catalog->page_query_len},
        catalog->page_offset,catalog->page_follow,&view)) {
        libai_model_list_reset(&catalog->spare);
        fputs("Model catalog refresh failed; previous catalog retained\n",stderr);return;
    }
#endif
    libai_model_list old=catalog->current;
    catalog->current=catalog->spare; catalog->spare=old;
    libai_model_list_reset(&catalog->spare);
    catalog->observed=1;
#ifdef AGENT_HAVE_MODEL_PAGES
    if(catalog->page_enabled) {
        catalog->page_offset=view.page.offset;
        catalog_display_page(c,catalog,&view);return;
    }
#endif
    catalog_show(c,catalog);
}
static void catalog_select(client *c,model_catalog *catalog,const char *arg,size_t n,size_t requested)
{
    size_t i=0,index=0,start;
    while(i<n && (arg[i]==' ' || arg[i]=='\t')) ++i;
    start=i;
    for(;i<n && arg[i]>='0' && arg[i]<='9';++i) {
        size_t digit=(size_t)(arg[i]-'0');
        if(index>(AGENT_MODELS_MAX-digit)/10) {fputs("Usage: /model N (catalog entry number)\n",stderr);return;}
        index=index*10+digit;
    }
    if(i==start || !index) {fputs("Usage: /model N (catalog entry number)\n",stderr);return;}
    while(i<n && (arg[i]==' ' || arg[i]=='\t')) ++i;
    if(i!=n) {fputs("Usage: /model N (catalog entry number)\n",stderr);return;}
    ide_provider_text id;
    if(!catalog->observed || libai_model_list_get(&catalog->current,index-1,&id)) {
        fputs("Model catalog entry unavailable; use /models or /models-refresh\n",stderr);return;
    }
    if(strlen(c->model)==id.len && !memcmp(c->model,id.data,id.len)) {
        fputs("Model unchanged\n",stderr);return;
    }
    if(c->history_incomplete || c->session->count || c->session->used) {
        fputs("Model change requires empty complete history; use /clear first\n",stderr);return;
    }
    memcpy(catalog->selected,id.data,id.len);catalog->selected[id.len]='\0';
    c->model=catalog->selected;
    client_context_begin(c,requested);
    fputs("Selected model: ",stderr);print_model(stderr,c->model,id.len);
    fputs(" (local selection; no request made)\n",stderr);
}
#endif
#if defined(LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS) || defined(LIBAI_HAVE_LLAMA_GENERATION_OPTIONS)
static int positive_generation_limit(const char *s,size_t *out)
{
    size_t n=0;
    if(!s || !*s) return -1;
    for(;*s;s++) {
        if(*s<'0'||*s>'9'||n>((size_t)INT_MAX-(size_t)(*s-'0'))/10) return -1;
        n=n*10+(size_t)(*s-'0');
    }
    if(!n) return -1;
    *out=n;
    return 0;
}
#endif
/* All bounded CLI options use the same environment semantics. On Windows,
 * the CRT may drop explicit empty values and uses a locale-specific code
 * page for nonempty values. Read the actual native UTF-16 block instead
 * and keep exact UTF-8 bytes for the lifetime of the option parser.
 * Option names are fixed ASCII constants and a read error is invalid,
 * never an implicit default. POSIX already exposes the original bytes. */
#ifdef _WIN32
static char *option_env_values[16];
static size_t option_env_count;
static void option_env_cleanup(void)
{
    while(option_env_count) free(option_env_values[--option_env_count]);
}
#endif
static const char *agent_option_env(const char *name)
{
#ifdef _WIN32
    WCHAR key[64];
    size_t n=strlen(name);
    if(n>=sizeof(key)/sizeof(key[0])) return "";
    for(size_t i=0;i<=n;++i) key[i]=(unsigned char)name[i];
    SetLastError(ERROR_SUCCESS);
    DWORD required=GetEnvironmentVariableW(key,NULL,0);
    if(!required) return GetLastError()==ERROR_ENVVAR_NOT_FOUND ? NULL : "";
    /* Win32 environment values are at most 32767 characters including
     * terminator. Keep allocations bounded; empty is already invalid. */
    if(required>32767 || option_env_count>=sizeof(option_env_values)/sizeof(option_env_values[0])) return "";
    WCHAR *wide=malloc((size_t)required*sizeof(*wide));
    if(!wide) return "";
    DWORD length=GetEnvironmentVariableW(key,wide,required);
    if(!length || length>=required) {free(wide);return "";}
    int bytes=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,wide,-1,NULL,0,NULL,NULL);
    if(bytes<=0) {free(wide);return "";}
    char *value=malloc((size_t)bytes);
    if(!value) {free(wide);return "";}
    int actual=WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,wide,-1,value,bytes,NULL,NULL);
    free(wide);
    if(actual!=bytes || (!option_env_count && atexit(option_env_cleanup))) {free(value);return "";}
    option_env_values[option_env_count++]=value;
    return value;
#else
    return getenv(name);
#endif
}

/* Sampling is opt-in by environment variable presence, including zero
 * values where permitted. Parse fixed-point integers without locale,
 * signs, floating-point, whitespace or implicit defaults. */
static const char *const sampling_env[]={
    "AGENT_TEMPERATURE_MILLI","AGENT_TOP_P_MILLI","AGENT_TOP_K","AGENT_SEED"};
#ifdef LIBAI_HAVE_SAMPLING_OPTIONS
static int bounded_decimal(const char *text,size_t minimum,size_t maximum,size_t *out)
{
    if(!text || !*text) return -1;
    size_t n=0;
    for(;*text;++text) {
        if(*text<'0' || *text>'9') return -1;
        size_t digit=(size_t)(*text-'0');
        if(digit>maximum || n>(maximum-digit)/10) return -1;
        n=n*10+digit;
    }
    if(n<minimum) return -1;
    *out=n;return 0;
}
static int sampling_read(libai_sampling_options *out)
{
    const size_t min[]={0,0,1,0},max[]={2000,1000,INT_MAX,INT_MAX};
    const unsigned flags[]={LIBAI_SAMPLING_TEMPERATURE,LIBAI_SAMPLING_TOP_P,LIBAI_SAMPLING_TOP_K,LIBAI_SAMPLING_SEED};
    size_t values[4]={0};unsigned enabled=0;
    for(size_t i=0;i<4;i++) {
        const char *value=agent_option_env(sampling_env[i]);
        if(!value) continue;
        if(bounded_decimal(value,min[i],max[i],&values[i])) {
            fprintf(stderr,"Invalid %s (expected integer %zu..%zu)\n",sampling_env[i],min[i],max[i]);return -1;
        }
        enabled|=flags[i];
    }
    *out=(libai_sampling_options){.enabled=enabled,.temperature_milli=(unsigned)values[0],
        .top_p_milli=(unsigned)values[1],.top_k=values[2],.seed=values[3]};
    return libai_sampling_options_valid(*out)?0:-1;
}
static void sampling_report(libai_sampling_options s)
{
    if(s.enabled & LIBAI_SAMPLING_TEMPERATURE)
        fprintf(stderr,"Requested temperature: %u.%03u (not verified)\n",s.temperature_milli/1000u,s.temperature_milli%1000u);
    else fputs("Requested temperature: server default\n",stderr);
    if(s.enabled & LIBAI_SAMPLING_TOP_P)
        fprintf(stderr,"Requested top_p: %u.%03u (not verified)\n",s.top_p_milli/1000u,s.top_p_milli%1000u);
    else fputs("Requested top_p: server default\n",stderr);
    if(s.enabled & LIBAI_SAMPLING_TOP_K)
        fprintf(stderr,"Requested top_k: %zu (not verified)\n",s.top_k);
    else fputs("Requested top_k: server default\n",stderr);
    if(s.enabled & LIBAI_SAMPLING_SEED)
        fprintf(stderr,"Requested seed: %zu (not verified; determinism not guaranteed)\n",s.seed);
    else fputs("Requested seed: server default\n",stderr);
}
#endif
#ifndef LIBAI_HAVE_TEXT_OUTPUT
static int receive(ide_provider_event e,ide_provider_text t,void *ctx)
{
    if(e==IDE_PROVIDER_DONE) return 0;
    return e==IDE_PROVIDER_CONTENT ? agent_append(ctx,t.data,t.len) : -1;
}
#endif
static int ask(void *ctx,const char *text,size_t n,answer *out)
{
    client *c=ctx;
    client_invalidate_output(c);
    ide_provider_message msgs[AGENT_SESSION_MESSAGES+1];
    size_t count=0;
    if(c->session) {
        if(c->history_incomplete) {fputs("History incomplete; use /clear to reset\n",stderr); return 1;}
        if(c->session->count % 2 || c->session->count > AGENT_SESSION_MESSAGES-2 ||
           c->session->used > AGENT_SESSION_BYTES ||
           n >= AGENT_SESSION_BYTES-c->session->used) {
            fputs("History full; use /drop or /clear to free space\n",stderr);
            return 1;
        }
        for(size_t i=0;i<c->session->count;i++) {
            const char *data; size_t len;
            if(agent_session_get(c->session,i,&data,&len)) return 1;
            msgs[count++]=(ide_provider_message){i%2?IDE_PROVIDER_ASSISTANT:IDE_PROVIDER_USER,{data,len}};
        }
    }
    msgs[count++]=(ide_provider_message){IDE_PROVIDER_USER,{text,n}};
    ide_provider_request req={.operation=IDE_PROVIDER_CHAT,
        .model={c->model,strlen(c->model)},.messages=msgs,.count=count};
#ifdef AGENT_ENABLE_TOKEN_USAGE
    libai_token_usage usage={0};
    req.usage=&usage;
#endif
    ide_provider_result r;
#ifdef LIBAI_HAVE_TEXT_OUTPUT
    libai_text_output output;
    if(libai_text_output_init(&output,out->data,AGENT_LIMIT+1,NULL,NULL)) return 1;
    ide_provider_sink sink=libai_text_output_sink;
    void *sink_arg=&output;
#else
    ide_provider_sink sink=receive;
    void *sink_arg=out;
#endif
#ifdef AGENT_HAVE_CACHE_DETAILS
    libai_completion_details details={0};
    if(c->detailed_ollama || c->detailed_llama) {
        /* Only the detailed result is requested; never alias legacy usage
         * into its storage. Commit all counts after successful completion. */
        req.usage=NULL;
        if(c->detailed_ollama)
            r=libai_ollama_execute_detailed(c->detailed_ollama,&req,&details,sink,sink_arg);
        else
            r=libai_llama_execute_detailed(c->detailed_llama,&req,&details,sink,sink_arg);
        if(r==IDE_PROVIDER_OK) usage=details.usage;
    } else
#endif
        r=ide_provider_execute(&c->provider,&req,sink,sink_arg);
#ifdef LIBAI_HAVE_TEXT_OUTPUT
    libai_text_output_result completed;
    if(libai_text_output_finish(&output,r,&completed)) {
        out->len=0;
        if(r==IDE_PROVIDER_OK) r=IDE_PROVIDER_PROTOCOL;
    } else {
        out->len=completed.text.len;
        c->last_output=completed.metrics;
        c->last_output_known=1;
#ifdef AGENT_HAVE_RESPONSE_SUMMARY
        /* On the legacy request path details is initially zero. Take only
         * actually reported usage, leaving absent cache data unknown. */
        details.usage=usage;
        client_add_output(c,&completed.metrics,&details);
#else
        client_add_output(c,&completed.metrics);
#endif
    }
#endif
#ifdef AGENT_ENABLE_TOKEN_USAGE
    if(r==IDE_PROVIDER_OK && c->session) {
        client_observe_usage(c,usage);
#ifdef AGENT_HAVE_CACHE_DETAILS
        if(c->detailed_ollama || c->detailed_llama) {
            c->last_details=details;
#if defined(LIBAI_HAVE_CACHE_SUMMARY) && !defined(AGENT_HAVE_RESPONSE_SUMMARY)
            if(!c->cache_summary_failed && libai_cache_summary_add(&c->cache_summary,&details))
                c->cache_summary_failed=1;
#endif
        }
#endif
        if(!c->wire && (usage.known & LIBAI_USAGE_INPUT)) fprintf(stderr,"Input tokens: %zu\n",usage.input);
        if(!c->wire && (usage.known & LIBAI_USAGE_OUTPUT)) fprintf(stderr,"Output tokens: %zu\n",usage.output);
        if(!c->wire && c->context_capacity && (usage.known & LIBAI_USAGE_INPUT)) {
            size_t budget=c->context_capacity-c->context_reserve;
            if(usage.input>=budget)
                fputs("Context budget reached; use /trim or /drop before continuing.\n",stderr);
            else if(usage.input>=budget-budget/5)
                fputs("Context warning: at least 80% of input budget used.\n",stderr);
        }
    }
#endif
    if(r!=IDE_PROVIDER_OK) fprintf(stderr,"%s\n",ide_provider_result_message(r));
    if(r==IDE_PROVIDER_OK && c->session &&
       agent_session_append(c->session,text,n,out->data,out->len)) {
        fputs("Response not saved: history full; use /clear to reset\n",stderr);
        c->history_incomplete=1;
    }
    return r!=IDE_PROVIDER_OK;
}
/* Machine-readable local frontend transaction. The canonical archive
 * remains the same validated format used by native interactive history.
 * No frame is emitted for a failed or incomplete turn. */
static int session_frame(const agent_session *s,const char *provider,const char *model,
    const char *reply,size_t reply_len,unsigned known,size_t input,size_t output)
{
    size_t archive=agent_archive_size(s,provider,model);
    if(!archive || reply_len>AGENT_LIMIT) return 1;
    if(fprintf(stdout,"AGENT-SESSION-1 %zu %zu %zu %zu %u %zu %zu\n",
        reply_len,archive,s->count/2,s->used,known,input,output)<0 ||
       (reply_len && fwrite(reply,1,reply_len,stdout)!=reply_len) ||
       agent_archive_write(stdout,s,provider,model)!=AGENT_ARCHIVE_OK || fflush(stdout)) return 1;
    return 0;
}
static int session_read_mode(const char *provider,const char *model,const char *path)
{
    static agent_session loaded;
#ifdef _WIN32
    if(_setmode(_fileno(stdout),_O_BINARY)==-1) return 2;
#endif
    agent_archive_result r=agent_archive_load(path,&loaded,provider,model);
    if(r!=AGENT_ARCHIVE_OK) {fputs("Session archive unavailable or identity differs\n",stderr);return 2;}
    return session_frame(&loaded,provider,model,NULL,0,0,0,0);
}
/* Only an explicit /help followed by spaces or tabs selects a local topic. */
static void help_topic(FILE *stream,const char *topic,size_t length)
{
    static const struct { const char *name,*description; } topics[]={
        {"help","/help [COMMAND|all]: list commands, describe one, or show all descriptions."},
        {"history","/history: show complete turns, stored bytes by role and free local storage."},
        {"history-sizes","/history-sizes [N]: list byte counts for all or the newest N complete turns, without content."},
        {"history-find","/history-find LITERAL: list complete turns with exact byte matches by role, without displaying content."},
        {"history-turn","/history-turn N: explicitly inspect one stored complete turn as terminal-safe escaped bytes."},
        {"history-remove-preview","/history-remove-preview N: preview removal of one complete turn without changing history."},
        {"history-remove","/history-remove N: explicitly remove one complete turn, preserving order of other turns."},
        {"history-save","/history-save PATH: save complete history in a new local plaintext archive (private conversation data)."},
        {"history-load","/history-load PATH: load a matching local session archive into empty history, without sending."},
        {"status","/status: show cumulative exit status and stored history completeness."},
        {"context","/context: show local diagnostic budget, history and last explicit runtime observation."},
        {"context-refresh","/context-refresh: explicitly query configured Ollama /api/ps for the selected model."},
        {"model-info","/model-info: explicitly query configured Ollama /api/show for the selected model metadata."},
        {"provider","/provider: show configured provider, model and requested generation/response/stop settings without a request."},
        {"models","/models: show the last explicit model catalog observation locally."},
        {"models-refresh","/models-refresh: explicitly list models using the configured full endpoint."},
        {"models-find","/models-find LITERAL: rank matches in the last local catalog; preserve original entry numbers."},
        {"models-page","/models-page [N|next|prev|selected|all]: browse 16 local entries per page; selected follows the active ID on refresh."},
        {"models-find-page","/models-find-page LITERAL: start a bounded ranked catalog view without selecting or refreshing."},
        {"model","/model N: select a numbered catalog entry locally; changing models requires empty history."},
        {"trim","/trim BYTES: discard oldest complete turns until the local byte limit is met."},
        {"trim-preview","/trim-preview BYTES: predict byte-limit trimming without changing history."},
        {"keep-turns","/keep-turns N: retain at most the newest N complete turns."},
        {"keep-preview","/keep-preview N: predict turn retention without changing history."},
        {"drop","/drop: discard the oldest complete turn."},
        {"undo","/undo: discard the latest complete turn."},
        {"clear","/clear: reset stored history; earlier exit errors remain."},
        {"draft-begin","/draft-begin: collect literal lines in a local staged prompt."},
        {"draft-end","/draft-end: finish capture without sending."},
        {"draft-abort","/draft-abort: discard unfinished capture."},
        {"draft-show","/draft-show: inspect staged prompt as terminal-safe escaped bytes."},
        {"draft-info","/draft-info: show logical lines and byte count."},
        {"draft-send","/draft-send: explicitly send the staged prompt; retain it on failure."},
        {"draft-discard","/draft-discard: discard the staged prompt locally."},
        {"quit","/quit: exit using the cumulative session status."},
        {"output","/output: show measured visible reply bytes and logical lines locally (not tokens)."},
        {"output-total","/output-total: show cumulative completed reply bytes and logical lines locally (not tokens)."},
#ifdef AGENT_ENABLE_TOKEN_USAGE
        {"usage","/usage: report the last measured token usage, when available."}
#else
        {"usage","/usage: token usage support is not compiled in."}
#endif
    };
    while(length && (*topic==' ' || *topic=='\t')) {++topic;--length;}
    while(length && (topic[length-1]==' ' || topic[length-1]=='\t')) --length;
    if(length && *topic=='/') {++topic;--length;}
    if(length==3 && !memcmp(topic,"all",3)) {
        for(size_t i=0;i<sizeof topics/sizeof topics[0];++i)
            fprintf(stream,"%s\n",topics[i].description);
        return;
    }
    for(size_t i=0;i<sizeof topics/sizeof topics[0];++i) {
        if(strlen(topics[i].name)==length && !memcmp(topic,topics[i].name,length)) {
            fprintf(stream,"%s\n",topics[i].description);
            return;
        }
    }
    fputs("Unknown help topic; use /help to list local commands.\n",stream);
}
/* Display only the requested suffix, preserving the original turn numbers. */
static void history_sizes(const agent_session *session,size_t limit)
{
    if(agent_session_validate(session)) {fputs("History unavailable\n",stderr);return;}
    size_t turns=session->count/2;
    if(!turns) {fputs("History turn sizes: no complete turns\n",stderr);return;}
    if(!limit) {fputs("History turn sizes: none requested\n",stderr);return;}
    size_t first=turns>limit?turns-limit:0;
    fputs("History turn sizes (oldest first; bytes, not tokens):\n",stderr);
    for(size_t i=first;i<turns;++i) {
        size_t u,a;
        if(agent_session_turn_sizes(session,i,&u,&a)) break;
        fprintf(stderr,"Turn %zu: user %zu, assistant %zu, total %zu bytes\n",i+1,u,a,u+a);
    }
}
/* Parse a one-based turn number without locale or octal interpretation. */
static int history_number(const char *text,size_t n,size_t *turn)
{
    size_t i=0,value=0,start;
    while(i<n && (text[i]==' ' || text[i]=='\t')) ++i;
    start=i;
    for(;i<n && text[i]>='0' && text[i]<='9';++i) {
        size_t digit=(size_t)(text[i]-'0');
        if(value>(AGENT_SESSION_MESSAGES/2-digit)/10) return -1;
        value=value*10+digit;
    }
    if(i==start || !value) return -1;
    while(i<n && (text[i]==' ' || text[i]=='\t')) ++i;
    if(i!=n) return -1;
    *turn=value-1;return 0;
}
static void history_find(const agent_session *session,const char *query,size_t n)
{
    unsigned char matches[AGENT_SESSION_MESSAGES/2];
    if(agent_session_find(session,query,n,matches)) {
        fputs("Usage: /history-find LITERAL (1 to 4096 bytes)\n",stderr);return;
    }
    size_t count=0;
    for(size_t i=0;i<session->count/2;++i) if(matches[i]) {
        fprintf(stderr,"Turn %zu: %s\n",i+1,matches[i]==(AGENT_HISTORY_MATCH_USER|AGENT_HISTORY_MATCH_ASSISTANT)?
            "user and assistant":matches[i]==AGENT_HISTORY_MATCH_USER?"user":"assistant");
        ++count;
    }
    fprintf(stderr,"History find: %zu matching complete turns (exact bytes, content not displayed)\n",count);
}
int main(int argc,char **argv)
{
    static char prompt[AGENT_LIMIT+1],response[AGENT_LIMIT+1];
    /* Internal optional terminal input helper never initializes a provider. */
    if(argc==2 && !strcmp(argv[1],"--tui-input")) return agent_tui_input();
    /* Explicit mode is an alias for the existing dependency-free CLI. */
    if(argc>1 && !strcmp(argv[1],"--cli")) {++argv;--argc;}
    if(argc>1 && !strcmp(argv[1],"--workspace")) return agent_workspace(argc-2,argv+2);
    if(argc>1 && !strcmp(argv[1],"--workspace-wire")) return agent_workspace_wire(argc-2,argv+2);
    if(argc==5 && !strcmp(argv[1],"--session-read"))
        return session_read_mode(argv[2],argv[3],argv[4]);
    if(argc==2 && !strcmp(argv[1],"--session-protocol")) {puts("AGENT-SESSION-1");return 0;}
    if(argc==2 && !strcmp(argv[1],"--version")) {puts("agent 0.1.0-dev");return 0;}
    if(argc==2 && !strcmp(argv[1],"--help-commands")) {help_topic(stdout,"all",3);return 0;}
    if(argc==2 && !strcmp(argv[1],"--help")) {
        puts("Usage: agent [--cli] ollama|llama FULL_CHAT_URL MODEL [--interactive] < prompt.txt");
        puts("       agent [--cli] --help | --help-commands | --version");
        puts("       agent [--cli] --workspace list ABS_ROOT [REL_DIR] | preview ABS_ROOT REL_FILE (POSIX only)");
        puts("Read a single prompt from stdin, or use --interactive for line-oriented conversations.");
        puts("Optional frontend protocol: --session-protocol; PROVIDER URL MODEL --session-turn ARCHIVE (empty path starts new); --session-read PROVIDER MODEL ARCHIVE.");
        puts("Interactive commands: /help /history /drop /undo /clear /quit /context /trim BYTES /provider /trim-preview BYTES /history-sizes [N] /keep-turns N /keep-preview N /status /context-refresh /models /models-refresh /models-find LITERAL /models-page [N|next|prev|selected|all] /models-find-page LITERAL /model N /model-info /history-save PATH /history-load PATH /history-find LITERAL /history-turn N /history-remove-preview N /history-remove N /draft-begin /draft-end /draft-abort /draft-show /draft-info /draft-send /draft-discard /output /output-total");
#ifdef AGENT_ENABLE_TOKEN_USAGE
        puts("                      /usage");
#endif
        puts("Use /help COMMAND for a local description, or /help all for every description.");
        puts("Optional settings: AGENT_CONTEXT_TOKENS, AGENT_CONTEXT_RESERVE.");
#ifdef LIBAI_HAVE_MODEL_LIST
        puts("Model catalog: AGENT_MODELS_URL (full /api/tags or /v1/models URL; explicit /models-refresh only).");
#ifdef AGENT_HAVE_MODEL_PAGES
        puts("Model catalog pages: 16 entries, local /models-page and /models-find-page.");
#endif
#else
        puts("Model catalog unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_OLLAMA_RUNTIME_CONTEXT
        puts("Ollama runtime observation: AGENT_OLLAMA_PS_URL (full /api/ps URL; explicit /context-refresh only).");
#else
        puts("Ollama runtime observation unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_OLLAMA_MODEL_CONTEXT
        puts("Ollama model info: AGENT_MODEL_INFO_URL (full /api/show URL; explicit /model-info only).");
#else
        puts("Ollama model info unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS
        puts("Ollama generation options: AGENT_OLLAMA_NUM_CTX, AGENT_OLLAMA_NUM_PREDICT.");
#else
        puts("Ollama generation options unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_LLAMA_GENERATION_OPTIONS
        puts("llama generation options: AGENT_LLAMA_MAX_TOKENS.");
#else
        puts("llama generation options unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_SAMPLING_OPTIONS
        puts("Sampling options (explicit integers; unset leaves server defaults): AGENT_TEMPERATURE_MILLI 0..2000, AGENT_TOP_P_MILLI 0..1000, AGENT_TOP_K 1..INT_MAX, AGENT_SEED 0..INT_MAX.");
#else
        puts("Sampling options unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_JSON_OBJECT_RESPONSE
        puts("Response format: AGENT_RESPONSE_FORMAT=text|json-object (default text; JSON object is validated data only).");
#else
        puts("JSON-object response mode unavailable in this libai build.");
#endif
#ifdef LIBAI_HAVE_STOP_SEQUENCES
        puts("Stop sequences: AGENT_STOP_1..AGENT_STOP_4 (contiguous explicit UTF-8 strings; 1..256 bytes each; no trimming/splitting; unset omits).");
#else
        puts("Stop sequence settings unavailable in this libai build.");
#endif
#ifdef AGENT_HAVE_CACHE_DETAILS
        puts("Cache details: AGENT_CACHE_DETAILS=0|1 (default 0, interactive token usage diagnostics only).");
#ifdef LIBAI_HAVE_CACHE_SUMMARY
        puts("Process cache summary: cumulative measured usage coverage in /usage when cache details are enabled.");
#ifdef LIBAI_HAVE_CACHE_REPORT
        puts("Process cache fraction: exact paired cached/input tokens with measured coverage; unavailable for missing or zero measured input.");
#endif
#endif
#else
        puts("Cache details unavailable without token usage support and newer libai build.");
#endif
        return 0;
    }
    int interactive=argc==5 && !strcmp(argv[4],"--interactive");
    int session_turn=argc==6 && !strcmp(argv[4],"--session-turn");
    if((argc!=4 && !interactive && !session_turn) || (strcmp(argv[1],"ollama") && strcmp(argv[1],"llama")) ||
        !*argv[2] || !*argv[3]) {
        fputs("Usage: agent ollama|llama FULL_CHAT_URL MODEL [--interactive] < prompt.txt\n",stderr);
        return 2;
    }
#ifdef _WIN32
    /* The single-prompt protocol is bytes, not CRT text input. Keep
     * interactive console/line-oriented input behavior unchanged. */
    if((!interactive && !_isatty(_fileno(stdin)) && _setmode(_fileno(stdin),_O_BINARY)==-1) ||
        (!_isatty(_fileno(stdout)) && _setmode(_fileno(stdout),_O_BINARY)==-1)) {
        fputs("Unable to configure redirected UTF-8 streams\n",stderr);
        return 2;
    }
#endif
    const char *cache_option=agent_option_env("AGENT_CACHE_DETAILS");
    int cache_details=cache_option && !strcmp(cache_option,"1");
    if(cache_option && strcmp(cache_option,"0") && !cache_details) {
        fputs("Invalid AGENT_CACHE_DETAILS (expected 0 or 1)\n",stderr);return 2;
    }
    if(cache_details && !interactive && !session_turn) {
        fputs("AGENT_CACHE_DETAILS requires --interactive\n",stderr);return 2;
    }
#ifndef AGENT_HAVE_CACHE_DETAILS
    if(cache_details) {
        fputs("Cache details require token usage support and newer libai build\n",stderr);return 2;
    }
#endif
    size_t context_capacity=0;
    const char *configured=agent_option_env("AGENT_CONTEXT_TOKENS");
    if(configured) {
        for(const char *p=configured;*p;p++) {
            if(*p<'0'||*p>'9'||context_capacity>(SIZE_MAX-(size_t)(*p-'0'))/10) {
                fputs("Invalid AGENT_CONTEXT_TOKENS\n",stderr);return 2;
            }
            context_capacity=context_capacity*10+(size_t)(*p-'0');
        }
        if(!context_capacity) {fputs("Invalid AGENT_CONTEXT_TOKENS\n",stderr);return 2;}
    }
    size_t context_reserve=0;
    const char *reserve=agent_option_env("AGENT_CONTEXT_RESERVE");
    if(reserve) {
        if(!*reserve) {fputs("Invalid AGENT_CONTEXT_RESERVE\n",stderr);return 2;}
        for(const char *p=reserve;*p;p++) {
            if(*p<'0'||*p>'9'||context_reserve>(SIZE_MAX-(size_t)(*p-'0'))/10) {
                fputs("Invalid AGENT_CONTEXT_RESERVE\n",stderr);return 2;
            }
            context_reserve=context_reserve*10+(size_t)(*p-'0');
        }
        if(!context_capacity || context_reserve>=context_capacity) {
            fputs("Context reserve requires a larger configured capacity\n",stderr);return 2;
        }
    }
    size_t requested_ctx=0,requested_predict=0;
    const char *ctx_option=agent_option_env("AGENT_OLLAMA_NUM_CTX");
    const char *predict_option=agent_option_env("AGENT_OLLAMA_NUM_PREDICT");
    if(ctx_option || predict_option) {
        if(strcmp(argv[1],"ollama")) {
            fputs("Ollama generation settings require provider ollama\n",stderr);
            return 2;
        }
#ifdef LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS
        if(ctx_option && positive_generation_limit(ctx_option,&requested_ctx)) {
            fputs("Invalid AGENT_OLLAMA_NUM_CTX\n",stderr); return 2;
        }
        if(predict_option && positive_generation_limit(predict_option,&requested_predict)) {
            fputs("Invalid AGENT_OLLAMA_NUM_PREDICT\n",stderr); return 2;
        }
#else
        fputs("Ollama generation settings require a newer libai build\n",stderr);
        return 2;
#endif
    }
    size_t requested_llama_max=0;
    const char *llama_option=agent_option_env("AGENT_LLAMA_MAX_TOKENS");
    if(llama_option) {
        if(strcmp(argv[1],"llama")) {
            fputs("llama generation settings require provider llama\n",stderr);
            return 2;
        }
#ifdef LIBAI_HAVE_LLAMA_GENERATION_OPTIONS
        if(positive_generation_limit(llama_option,&requested_llama_max)) {
            fputs("Invalid AGENT_LLAMA_MAX_TOKENS\n",stderr); return 2;
        }
#else
        fputs("llama generation settings require a newer libai build\n",stderr);
        return 2;
#endif
    }
#ifdef LIBAI_HAVE_SAMPLING_OPTIONS
    libai_sampling_options sampling={0};
    if(sampling_read(&sampling)) return 2;
#else
    for(size_t i=0;i<sizeof sampling_env/sizeof sampling_env[0];i++)
        if(agent_option_env(sampling_env[i])) {fputs("Sampling settings require a newer libai build\n",stderr);return 2;}
#endif
    const char *response_format=agent_option_env("AGENT_RESPONSE_FORMAT");
    int response_json=response_format && !strcmp(response_format,"json-object");
    if(response_format && !response_json && strcmp(response_format,"text")) {
        fputs("Invalid AGENT_RESPONSE_FORMAT (expected text or json-object)\n",stderr);return 2;
    }
#ifndef LIBAI_HAVE_JSON_OBJECT_RESPONSE
    if(response_json) {fputs("JSON-object response mode requires a newer libai build\n",stderr);return 2;}
#endif
    static const char *const stop_env[]={"AGENT_STOP_1","AGENT_STOP_2","AGENT_STOP_3","AGENT_STOP_4"};
    size_t stop_count=0;
#ifdef LIBAI_HAVE_STOP_SEQUENCES
    char stop_bytes[LIBAI_STOP_MAX_COUNT][LIBAI_STOP_MAX_BYTES];
    ide_chat_text stop_items[LIBAI_STOP_MAX_COUNT];
    for(size_t i=0;i<sizeof stop_env/sizeof stop_env[0];++i) {
        const char *value=agent_option_env(stop_env[i]);
        if(!value) continue;
        size_t n=0;
        while(n<LIBAI_STOP_MAX_BYTES && value[n]) ++n;
        if(i!=stop_count || !n || value[n]) {
            fprintf(stderr,"Invalid %s (contiguous nonempty 1..256 byte stop sequences required)\n",stop_env[i]);return 2;
        }
        memcpy(stop_bytes[stop_count],value,n);
        stop_items[stop_count]=(ide_chat_text){stop_bytes[stop_count],n};
        ++stop_count;
    }
    libai_stop_sequences stop={.items=stop_items,.count=stop_count};
    if(!libai_stop_sequences_valid(stop)) {
        fputs("Invalid AGENT_STOP_1..AGENT_STOP_4 (distinct valid UTF-8, no disallowed controls)\n",stderr);return 2;
    }
#else
    for(size_t i=0;i<sizeof stop_env/sizeof stop_env[0];++i)
        if(agent_option_env(stop_env[i])) {fputs("Stop sequences require a newer libai build\n",stderr);return 2;}
#endif
    if(ide_http_init()) return 1;
    ide_ollama_config o={NULL,120000,argv[2]};
    ide_llama_config l={NULL,120000,argv[2]};
    client c={.provider=strcmp(argv[1],"ollama")?ide_llama_provider(&l):ide_ollama_provider(&o),.model=argv[3],.context_capacity=context_capacity,.context_reserve=context_reserve};
    if(!strcmp(argv[1],"ollama")) {
        c.runtime_url=getenv("AGENT_OLLAMA_PS_URL");
        c.model_info_url=getenv("AGENT_MODEL_INFO_URL");
    }
    c.models_url=getenv("AGENT_MODELS_URL");
    ide_ollama_config list_o={c.models_url,10000,NULL};
    ide_llama_config list_l={c.models_url,10000,NULL};
    c.models_provider=strcmp(argv[1],"ollama")?ide_llama_provider(&list_l):ide_ollama_provider(&list_o);
    client_context_begin(&c,requested_ctx);
#ifdef LIBAI_HAVE_OLLAMA_GENERATION_OPTIONS
    libai_ollama_generation_config generation={.transport=o,
        .generation={.context_tokens=requested_ctx,.output_tokens=requested_predict}};
    if(requested_ctx || requested_predict) c.provider=libai_ollama_provider_generation(&generation);
#endif
#ifdef LIBAI_HAVE_LLAMA_GENERATION_OPTIONS
    libai_llama_generation_config llama_generation={.transport=l,
        .generation={.output_tokens=requested_llama_max}};
    if(requested_llama_max) c.provider=libai_llama_provider_generation(&llama_generation);
#endif
#ifdef LIBAI_HAVE_SAMPLING_OPTIONS
    libai_ollama_sampling_config ollama_sampling={.transport=o,
        .generation={.context_tokens=requested_ctx,.output_tokens=requested_predict},.sampling=sampling};
    libai_llama_sampling_config llama_sampling={.transport=l,
        .generation={.output_tokens=requested_llama_max},.sampling=sampling};
    if(sampling.enabled) c.provider=strcmp(argv[1],"ollama")?
        libai_llama_provider_sampling(&llama_sampling):libai_ollama_provider_sampling(&ollama_sampling);
#endif
#ifdef LIBAI_HAVE_JSON_OBJECT_RESPONSE
    libai_ollama_format_config ollama_format={.transport=o,
        .generation={.context_tokens=requested_ctx,.output_tokens=requested_predict},
        .sampling=sampling,.format=LIBAI_RESPONSE_JSON_OBJECT};
    libai_llama_format_config llama_format={.transport=l,
        .generation={.output_tokens=requested_llama_max},
        .sampling=sampling,.format=LIBAI_RESPONSE_JSON_OBJECT};
    if(response_json) c.provider=strcmp(argv[1],"ollama")?
        libai_llama_provider_format(&llama_format):libai_ollama_provider_format(&ollama_format);
#endif
#ifdef LIBAI_HAVE_STOP_SEQUENCES
    libai_ollama_stop_config ollama_stop={.base=ollama_format,.stop=stop};
    libai_llama_stop_config llama_stop={.base=llama_format,.stop=stop};
    ollama_stop.base.format=llama_stop.base.format=response_json?
        LIBAI_RESPONSE_JSON_OBJECT:LIBAI_RESPONSE_TEXT;
    if(stop_count) c.provider=strcmp(argv[1],"ollama")?
        libai_llama_provider_stop(&llama_stop):libai_ollama_provider_stop(&ollama_stop);
#endif
#ifdef AGENT_HAVE_CACHE_DETAILS
    if(cache_details) {
        if(!strcmp(argv[1],"ollama")) c.detailed_ollama=&ollama_stop;
        else c.detailed_llama=&llama_stop;
    }
#endif
    static agent_session session;
    c.session=interactive||session_turn?&session:NULL;
    c.wire=session_turn;
    answer result={response,0};
    int status=0;
    if(session_turn) {
        /* Validate identity and existing state before any provider request.
         * The archive file is only read; callers decide whether to commit
         * a successful stdout frame into their local session. */
        if(!agent_archive_size(&session,argv[1],c.model) ||
           (*argv[5] && agent_archive_load(argv[5],&session,argv[1],c.model)!=AGENT_ARCHIVE_OK)) {
            fputs("Session archive unavailable or identity differs\n",stderr);status=2;
        } else {
            size_t n=fread(prompt,1,sizeof prompt,stdin);
            if(ferror(stdin)||!n||n>AGENT_LIMIT||memchr(prompt,0,n)) status=2;
            else if(agent_ask(ask,&c,prompt,n,&result) || c.history_incomplete) status=1;
            else {
                unsigned known=0;size_t input=0,output_tokens=0;
#ifdef AGENT_ENABLE_TOKEN_USAGE
                libai_token_usage usage=client_usage(&c);
                if(usage.known & LIBAI_USAGE_INPUT) {known|=1u;input=usage.input;}
                if(usage.known & LIBAI_USAGE_OUTPUT) {known|=2u;output_tokens=usage.output;}
#endif
                status=session_frame(&session,argv[1],c.model,response,result.len,known,input,output_tokens);
            }
        }
    } else if(interactive) {
        static native_draft draft;
#ifdef LIBAI_HAVE_MODEL_LIST
        static model_catalog catalog;
        catalog_begin(&catalog);
#endif
        for (;;) {
            size_t n=0;
            int ch, invalid=0;
            fputs(draft.capture?"draft> ":"> ",stderr); fflush(stderr);
            while ((ch=fgetc(stdin))!=EOF && ch!='\n') {
                if(ch==0 || n==AGENT_LIMIT) invalid=1;
                else prompt[n++]=(char)ch;
            }
            if(ferror(stdin)) {status=2;break;}
            if(ch==EOF && !n && !invalid) break;
            if(!invalid && n && prompt[n-1]=='\r') --n;
            if(draft.capture) {draft_line(&draft,prompt,n,invalid,&status);continue;}
            if(invalid) {fputs("Invalid input line\n",stderr);status=2;continue;}
            int dc=draft_command(&draft,prompt,n);
            if(dc==1) continue;
            if(dc==2) {
                if(agent_ask(ask,&c,draft.bytes,draft.used,&result)) {
                    if(!status) status=1;
                    fputs("Staged draft retained\n",stderr);continue;
                }
                draft_reset(&draft);
                if(fwrite(response,1,result.len,stdout)!=result.len || fputc('\n',stdout)==EOF || fflush(stdout)) {if(!status) status=1;break;}
                continue;
            }
            if(n==5 && !memcmp(prompt,"/quit",5)) break;
            if(n>5 && !memcmp(prompt,"/help",5) && (prompt[5]==' ' || prompt[5]=='\t')) {
                help_topic(stderr,prompt+5,n-5);
                continue;
            }
            if(n==5 && !memcmp(prompt,"/help",5)) {
                fputs("/help /history /drop /undo /clear /quit /context /trim BYTES /provider /trim-preview BYTES /history-sizes [N] /keep-turns N /keep-preview N /status /context-refresh /models /models-refresh /models-find LITERAL /models-page [N|next|prev|selected|all] /models-find-page LITERAL /model N /model-info /history-save PATH /history-load PATH /history-find LITERAL /history-turn N /history-remove-preview N /history-remove N /draft-begin /draft-end /draft-abort /draft-show /draft-info /draft-send /draft-discard /output /output-total",stderr);
#ifdef AGENT_ENABLE_TOKEN_USAGE
                fputs(" /usage",stderr);
#endif
                fputc('\n',stderr);
                continue;
            }
#ifndef AGENT_ENABLE_TOKEN_USAGE
            if(n==6 && !memcmp(prompt,"/usage",6)) {
                fputs("Token usage support not compiled in\n",stderr);
                continue;
            }
#endif
            if(n>=13 && !memcmp(prompt,"/output-total",13) && (n==13 || prompt[13]==' ' || prompt[13]=='\t')) {
                if(n!=13) fputs("Usage: /output-total\n",stderr);
                else client_show_output_total(&c);
                continue;
            }
            if(n>=7 && !memcmp(prompt,"/output",7) && (n==7 || prompt[7]==' ' || prompt[7]=='\t')) {
                if(n!=7) fputs("Usage: /output\n",stderr);
                else client_show_output(&c);
                continue;
            }
            if(n==6 && !memcmp(prompt,"/clear",6)) {
                agent_session_clear(&session);c.history_incomplete=0;
                client_context_begin(&c,requested_ctx);
                continue;
            }
#ifdef AGENT_ENABLE_TOKEN_USAGE
            if(n==6 && !memcmp(prompt,"/usage",6)) {
                libai_token_usage usage=client_usage(&c);
                if(usage.known & LIBAI_USAGE_INPUT) fprintf(stderr,"Last input tokens: %zu\n",usage.input);
                if(usage.known & LIBAI_USAGE_OUTPUT) fprintf(stderr,"Last output tokens: %zu\n",usage.output);
                if(!usage.known) fputs("Token usage unavailable\n",stderr);
#ifdef AGENT_HAVE_CACHE_DETAILS
                if(c.detailed_ollama || c.detailed_llama) {
                    size_t uncached;
                    if(c.last_details.cached_input_known==1u)
                        fprintf(stderr,"Last cached input tokens: %zu (subset of input)\n",c.last_details.cached_input);
                    else fputs("Cached input tokens unavailable\n",stderr);
                    if(!libai_completion_uncached_input(&c.last_details,&uncached))
                        fprintf(stderr,"Last uncached input tokens: %zu\n",uncached);
                    else fputs("Uncached input tokens unavailable\n",stderr);
#ifdef LIBAI_HAVE_CACHE_SUMMARY
                    show_cache_summary(&c);
#endif
                }
#endif
                continue;
            }
#endif
            size_t trim_prefix=0;
            int keep_turns=0; /* 1: retain, 2: preview, 3: display sizes */
            if(n>=5 && !memcmp(prompt,"/trim",5) &&
                (n==5 || prompt[5]==' ' || prompt[5]=='\t')) trim_prefix=5;
            else if(n>=13 && !memcmp(prompt,"/trim-preview",13) &&
                (n==13 || prompt[13]==' ' || prompt[13]=='\t')) trim_prefix=13;
            else if(n>=11 && !memcmp(prompt,"/keep-turns",11) &&
                (n==11 || prompt[11]==' ' || prompt[11]=='\t')) {
                trim_prefix=11;
                keep_turns=1;
            } else if(n>=13 && !memcmp(prompt,"/keep-preview",13) &&
                (n==13 || prompt[13]==' ' || prompt[13]=='\t')) {
                trim_prefix=13;
                keep_turns=2;
            } else if(n>14 && !memcmp(prompt,"/history-sizes",14) &&
                (prompt[14]==' ' || prompt[14]=='\t')) {
                trim_prefix=14;
                keep_turns=3;
            }
            if(trim_prefix) {
                size_t limit=0, i=trim_prefix;
                while(i<n && (prompt[i]==' ' || prompt[i]=='\t')) ++i;
                size_t start=i;
                int valid=1;
                while(i<n && prompt[i]>='0' && prompt[i]<='9') {
                    if(limit>(SIZE_MAX-(size_t)(prompt[i]-'0'))/10) {valid=0;break;}
                    limit=limit*10+(size_t)(prompt[i++]-'0');
                }
                if(i==start) valid=0;
                while(i<n && (prompt[i]==' ' || prompt[i]=='\t')) ++i;
                if(i!=n) valid=0;
                if(!valid || limit>(keep_turns?AGENT_SESSION_MESSAGES/2:AGENT_SESSION_BYTES))
                    fputs(keep_turns?"Invalid history turn limit\n":"Invalid history byte limit\n",stderr);
                else if(keep_turns==3) history_sizes(&session,limit);
                else if(keep_turns==2) {
                    size_t turns,retained;
                    if(agent_session_keep_preview(&session,limit,&turns,&retained))
                        fputs("History keep preview failed\n",stderr);
                    else fprintf(stderr,"History keep preview: %zu turns would be removed, %zu bytes would remain (unchanged)\n",turns,retained);
                }
                else if(keep_turns) {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                    size_t before=session.count;
#endif
                    if(agent_session_keep_turns(&session,limit))
                        fputs("History keep-turns failed\n",stderr);
                    else {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                        if(before!=session.count) client_invalidate_usage(&c);
#endif
                        fprintf(stderr,"History retained: %zu bytes, %zu turns\n",session.used,session.count/2);
                    }
                }
                else if(trim_prefix==13) {
                    size_t turns,retained;
                    if(agent_session_trim_preview(&session,limit,&turns,&retained))
                        fputs("History trim preview failed\n",stderr);
                    else fprintf(stderr,"History trim preview: %zu turns would be removed, %zu bytes would remain (unchanged)\n",turns,retained);
                }
                else if(agent_session_trim(&session,limit)) fputs("History trim failed\n",stderr);
                else {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                    client_invalidate_usage(&c);
#endif
                    fprintf(stderr,"History retained: %zu bytes, %zu turns\n",session.used,session.count/2);
                }
                continue;
            }
            if(n==9 && !memcmp(prompt,"/provider",9)) {
                fprintf(stderr,"Provider: %s\nModel: ",argv[1]);
                print_model(stderr,c.model,strlen(c.model));
                fputs("\nChat endpoint: configured (not verified)\n",stderr);
                fprintf(stderr,"Model listing endpoint: %s\n",c.models_url && *c.models_url?"configured (not verified)":"not configured");
                fputs("CLI request mode: chat (non-streaming)\n",stderr);
                fprintf(stderr,"Requested response format: %s\n",response_json?
                    "json-object (validated complete object; not schema or remote capability verification)":"text (default)");
                fprintf(stderr,"Requested stop sequences: %zu%s\n",stop_count,stop_count?
                    " (server preference; not verified; values hidden)":" (omitted; server default)");
                if(cache_details) fputs("Cache details: enabled for successful chat observations\n",stderr);
                fprintf(stderr,"Runtime context endpoint: %s\n",
                    c.runtime_url && *c.runtime_url?"configured (not verified)":"not configured");
                fprintf(stderr,"Model info endpoint: %s\n",
                    c.model_info_url && *c.model_info_url?"configured (not verified)":"not configured");
                if(!strcmp(argv[1],"ollama")) {
                    if(requested_ctx) fprintf(stderr,"Requested Ollama num_ctx: %zu (not verified)\n",requested_ctx);
                    else fputs("Requested Ollama num_ctx: server default\n",stderr);
                    if(requested_predict) fprintf(stderr,"Requested Ollama num_predict: %zu (not verified)\n",requested_predict);
                    else fputs("Requested Ollama num_predict: server default\n",stderr);
                } else {
                    if(requested_llama_max) fprintf(stderr,"Requested llama max_tokens: %zu (not verified)\n",requested_llama_max);
                    else fputs("Requested llama max_tokens: server default\n",stderr);
                }
#ifdef LIBAI_HAVE_SAMPLING_OPTIONS
                sampling_report(sampling);
#else
                fputs("Sampling options unavailable in this libai build.\n",stderr);
#endif
                continue;
            }
            if(n==7 && !memcmp(prompt,"/status",7)) {
                fprintf(stderr,"Session exit status so far: %d (%s)\n",status,
                    status==2?"invalid input":status==1?"request failed":"clean");
                if(c.history_incomplete)
                    fputs("History state: incomplete; use /clear to reset\n",stderr);
                else
                    fputs("History state: complete\n",stderr);
                fprintf(stderr,"Complete turns in memory: %zu; %zu bytes\n",
                    session.count/2,session.used);
                continue;
            }
            if(n>=15 && !memcmp(prompt,"/models-refresh",15) &&
               (n==15 || prompt[15]==' ' || prompt[15]=='\t')) {
                if(n!=15) fputs("Usage: /models-refresh\n",stderr);
#ifdef LIBAI_HAVE_MODEL_LIST
                else catalog_refresh(&c,&catalog);
#else
                else fputs("Model catalog requires a newer libai build\n",stderr);
#endif
                continue;
            }
            if(n>=17 && !memcmp(prompt,"/models-find-page",17) && (n==17 || prompt[17]==' ' || prompt[17]=='\t')) {
#ifdef AGENT_HAVE_MODEL_PAGES
                catalog_find_page(&c,&catalog,prompt+17,n-17);
#else
                fputs("Paged model search requires a newer libai build\n",stderr);
#endif
                continue;
            }
            if(n>=12 && !memcmp(prompt,"/models-page",12) && (n==12 || prompt[12]==' ' || prompt[12]=='\t')) {
#ifdef AGENT_HAVE_MODEL_PAGES
                catalog_page_command(&c,&catalog,prompt+12,n-12);
#else
                fputs("Paged model catalog requires a newer libai build\n",stderr);
#endif
                continue;
            }
            if(n>=12 && !memcmp(prompt,"/models-find",12) && (n==12 || prompt[12]==' ' || prompt[12]=='\t')) {
#if defined(LIBAI_HAVE_MODEL_LIST) && defined(LIBAI_HAVE_MODEL_LIST_RANKED_INDICES)
                catalog_find(&c,&catalog,prompt+12,n-12);
#else
                fputs("Ranked model search requires a newer libai build\n",stderr);
#endif
                continue;
            }
            if(n>=7 && !memcmp(prompt,"/models",7) && (n==7 || prompt[7]==' ' || prompt[7]=='\t')) {
                if(n!=7) fputs("Usage: /models\n",stderr);
#ifdef LIBAI_HAVE_MODEL_LIST
                else {
#ifdef AGENT_HAVE_MODEL_PAGES
                    catalog.page_enabled=0;
#endif
                    catalog_show(&c,&catalog);
                }
#else
                else fputs("Model catalog requires a newer libai build\n",stderr);
#endif
                continue;
            }
            if(n>=6 && !memcmp(prompt,"/model",6) && (n==6 || prompt[6]==' ' || prompt[6]=='\t')) {
#ifdef LIBAI_HAVE_MODEL_LIST
                catalog_select(&c,&catalog,prompt+6,n-6,requested_ctx);
#else
                fputs("Model catalog requires a newer libai build\n",stderr);
#endif
                continue;
            }
            if(n>=11 && !memcmp(prompt,"/model-info",11) &&
               (n==11 || prompt[11]==' ' || prompt[11]=='\t')) {
                if(n!=11) fputs("Usage: /model-info\n",stderr);
                else refresh_model_info(&c);
                continue;
            }
            if(n>=16 && !memcmp(prompt,"/context-refresh",16) &&
                (n==16 || prompt[16]==' ' || prompt[16]=='\t')) {
                if(n!=16) fputs("Usage: /context-refresh\n",stderr);
                else refresh_runtime_context(&c,requested_ctx);
                continue;
            }
            if(n==8 && !memcmp(prompt,"/context",8)) {
                fprintf(stderr,"History storage: %zu/%zu bytes\n",session.used,(size_t)AGENT_SESSION_BYTES);
                if(context_capacity) fprintf(stderr,"Configured context capacity: %zu tokens (not verified)\n",context_capacity);
                else fputs("Model context capacity: unknown\n",stderr);
                if(context_capacity) fprintf(stderr,"Reserved output: %zu tokens; input budget: %zu tokens\n",context_reserve,context_capacity-context_reserve);
                show_runtime_context(&c,requested_ctx);
                show_model_info(&c);
#ifdef AGENT_ENABLE_TOKEN_USAGE
                libai_token_usage usage=client_usage(&c);
                if(usage.known & LIBAI_USAGE_INPUT) {
                    fprintf(stderr,"Last measured input: %zu tokens\n",usage.input);
                    if(context_capacity && usage.input>=context_capacity-context_reserve)
                        fputs("Last input reached configured budget; consider /drop or /clear\n",stderr);
                }
                if((usage.known & (LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT)) ==
                   (LIBAI_USAGE_INPUT|LIBAI_USAGE_OUTPUT) &&
                   usage.output<=SIZE_MAX-usage.input)
                    fprintf(stderr,"Last measured total: %zu tokens (not next request size)\n",usage.input+usage.output);
                unsigned percent;
                if (!agent_context_occupancy(usage,context_capacity,context_reserve,&percent))
                    fprintf(stderr,"Last measured input budget used: %u%% (configured diagnostic budget; not next request size)\n",percent);
                else fputs("Last measured input budget used: unknown\n",stderr);
                size_t remaining;
                if (!agent_context_remaining(usage,context_capacity,context_reserve,&remaining))
                    fprintf(stderr,"Last measured input budget remaining: %zu tokens (configured diagnostic budget; not verified)\n",remaining);
                else fputs("Last measured input budget remaining: unknown\n",stderr);
#else
                fputs("Last measured input budget used: unknown (token usage support not compiled in)\n",stderr);
                fputs("Last measured input budget remaining: unknown (token usage support not compiled in)\n",stderr);
#endif
                continue;
            }
            if(n==14 && !memcmp(prompt,"/history-sizes",14)) {
                history_sizes(&session,AGENT_SESSION_MESSAGES/2);
                continue;
            }
            if(n>=13 && !memcmp(prompt,"/history-find",13) && (n==13 || prompt[13]==' ' || prompt[13]=='\t')) {
                /* One separator is syntax; remaining leading/trailing bytes
                 * are literal search text, including spaces and tabs. */
                if(n==13 || n-14>AGENT_HISTORY_QUERY_MAX || n==14) fputs("Usage: /history-find LITERAL (1 to 4096 bytes)\n",stderr);
                else {
                    if(c.history_incomplete) fputs("History incomplete; searching stored complete turns only\n",stderr);
                    history_find(&session,prompt+14,n-14);
                }
                continue;
            }
            size_t history_prefix=0;
            int history_action=0; /* 1: inspect, 2: preview, 3: remove */
            if(n>=13 && !memcmp(prompt,"/history-turn",13) && (n==13 || prompt[13]==' ' || prompt[13]=='\t')) {
                history_prefix=13;history_action=1;
            } else if(n>=23 && !memcmp(prompt,"/history-remove-preview",23) && (n==23 || prompt[23]==' ' || prompt[23]=='\t')) {
                history_prefix=23;history_action=2;
            } else if(n>=15 && !memcmp(prompt,"/history-remove",15) && (n==15 || prompt[15]==' ' || prompt[15]=='\t')) {
                history_prefix=15;history_action=3;
            }
            if(history_action) {
                size_t turn,un,an;const char *u,*a;
                if(history_number(prompt+history_prefix,n-history_prefix,&turn)) {
                    fputs("Specify a complete turn number from /history-sizes\n",stderr);continue;
                }
                if(agent_session_turn(&session,turn,&u,&un,&a,&an)) {
                    fputs("History turn unavailable\n",stderr);continue;
                }
                if(history_action==1) {
                    if(c.history_incomplete) fputs("History incomplete; inspecting stored complete turn only\n",stderr);
                    fprintf(stderr,"Turn %zu (escaped bytes; private conversation data)\nUser (%zu bytes): ",turn+1,un);
                    print_model(stderr,u,un);
                    fprintf(stderr,"\nAssistant (%zu bytes): ",an);print_model(stderr,a,an);fputc('\n',stderr);
                } else if(c.history_incomplete) {
                    fputs("History incomplete; use /clear to reset\n",stderr);
                } else if(history_action==2) {
                    fprintf(stderr,"History remove preview: turn %zu, %zu bytes; %zu turns and %zu bytes would remain (unchanged)\n",turn+1,un+an,session.count/2-1,session.used-un-an);
                } else if(agent_session_remove_turn(&session,turn)) fputs("History removal failed\n",stderr);
                else {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                    client_invalidate_usage(&c);
#endif
                    fprintf(stderr,"History turn %zu removed; %zu turns, %zu bytes remain (turns renumbered)\n",turn+1,session.count/2,session.used);
                }
                continue;
            }
            if(n>=13 && (!memcmp(prompt,"/history-save",13) || !memcmp(prompt,"/history-load",13)) &&
               (n==13 || prompt[13]==' ' || prompt[13]=='\t')) {
                int save=prompt[9]=='s';
                size_t start=13;
                while(start<n && (prompt[start]==' ' || prompt[start]=='\t')) ++start;
                if(start==n || n-start>AGENT_ARCHIVE_PATH_MAX) {
                    fprintf(stderr,"Usage: /history-%s PATH\n",save?"save":"load");continue;
                }
                if(c.history_incomplete || (!save && (session.count || session.used))) {
                    fputs(save?"History incomplete; use /clear to reset\n":
                        "History load requires empty complete history; use /clear first\n",stderr);continue;
                }
                prompt[n]='\0';
                agent_archive_result r=save?agent_archive_save(prompt+start,&session,argv[1],c.model):
                    agent_archive_load(prompt+start,&session,argv[1],c.model);
                if(r==AGENT_ARCHIVE_OK) {
                    if(!save) client_context_begin(&c,requested_ctx);
                    fprintf(stderr,"History %s: %zu complete turns, %zu bytes%s\n",save?"saved":"loaded",session.count/2,session.used,
                        save?" (new local plaintext archive; contains private conversation data)":" (local; included in future chat requests)");
                } else if(r==AGENT_ARCHIVE_EXISTS) fputs("History save refused: file already exists\n",stderr);
                else if(r==AGENT_ARCHIVE_IDENTITY) fputs("History load refused: provider or model differs\n",stderr);
                else if(r==AGENT_ARCHIVE_INVALID) fprintf(stderr,"History %s refused: invalid archive or argument\n",save?"save":"load");
                else fprintf(stderr,"History %s failed: local file I/O error\n",save?"save":"load");
                continue;
            }
            if(n==8 && !memcmp(prompt,"/history",8)) {
                size_t user_bytes,assistant_bytes;
                if(agent_session_role_bytes(&session,&user_bytes,&assistant_bytes))
                    fputs("History unavailable\n",stderr);
                else {
                    fprintf(stderr,"History: %zu turns, %zu bytes; free: %zu turns, %zu bytes\n",session.count/2,session.used,(AGENT_SESSION_MESSAGES-session.count)/2,AGENT_SESSION_BYTES-session.used);
                    fprintf(stderr,"History by role: user %zu bytes; assistant %zu bytes (not tokens)\n",user_bytes,assistant_bytes);
                }
                continue;
            }
            if(n==5 && !memcmp(prompt,"/undo",5)) {
                if(c.history_incomplete) fputs("History incomplete; use /clear to reset\n",stderr);
                else if(agent_session_drop_latest(&session)) fputs("No complete turn to remove\n",stderr);
                else {
#ifdef AGENT_ENABLE_TOKEN_USAGE
                    client_invalidate_usage(&c);
#endif
                    fputs("Latest turn removed\n",stderr);
                }
                continue;
            }
            if(n==5 && !memcmp(prompt,"/drop",5)) {
                if(agent_session_drop_oldest(&session)) fputs("No complete turn to remove\n",stderr);
#ifdef AGENT_ENABLE_TOKEN_USAGE
                else client_invalidate_usage(&c);
#endif
                continue;
            }
            if(!n) continue;
            if(agent_ask(ask,&c,prompt,n,&result)) {if(!status) status=1;continue;}
            if(fwrite(response,1,result.len,stdout)!=result.len || fputc('\n',stdout)==EOF || fflush(stdout)) {if(!status) status=1;break;}
        }
        if(draft.capture) fputs("Unfinished draft discarded on exit\n",stderr);
        else if(draft.used) fputs("Unsent draft discarded on exit\n",stderr);
        draft_reset(&draft);
    } else {
        size_t n=fread(prompt,1,sizeof prompt,stdin);
        if(ferror(stdin)||!n||n>AGENT_LIMIT||memchr(prompt,0,n)) status=2;
        else if(agent_ask(ask,&c,prompt,n,&result)) status=1;
        else if(fwrite(response,1,result.len,stdout)!=result.len || fflush(stdout)) status=1;
    }
    ide_http_cleanup();
    return status;
}
