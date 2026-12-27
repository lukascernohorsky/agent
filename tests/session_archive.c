/* SPDX-License-Identifier: Apache-2.0 */
#include "session_archive.h"
#include <stdlib.h>
#include <string.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"Archive check failed at line %d\n",__LINE__);return 1;}}while(0)
static agent_session source,dest,before;
static unsigned char encoded[AGENT_SESSION_BYTES+4096u];
static char full[AGENT_SESSION_BYTES];
static int test_read(const unsigned char *data,size_t size,const char *provider,const char *model,agent_archive_result expect)
{
    FILE *f=tmpfile();
    CHECK(f);
    CHECK(fwrite(data,1,size,f)==size && !fseek(f,0,SEEK_SET));
    dest=before;
    CHECK(agent_archive_read(f,&dest,provider,model)==expect);
    CHECK(!fclose(f));
    if(expect!=AGENT_ARCHIVE_OK) CHECK(!memcmp(&dest,&before,sizeof dest));
    return 0;
}
static size_t encode(void)
{
    FILE *f=tmpfile();
    if(!f) return 0;
    if(agent_archive_write(f,&source,"ollama","abc")!=AGENT_ARCHIVE_OK || fseek(f,0,SEEK_SET)) {fclose(f);return 0;}
    size_t n=fread(encoded,1,sizeof encoded,f);
    if(ferror(f) || !feof(f)) n=0;
    if(fclose(f)) n=0;
    return n;
}
int main(void)
{
    CHECK(!agent_session_append(&before,"unchanged",9,"sentinel",8));
    CHECK(!agent_session_append(&source,"hi",2,"a\0b",3));
    CHECK(!agent_session_append(&source,"next",4,"",0));
    size_t size=encode();
    static const unsigned char expected[]={
        'A','G','S','E','S','S','1','\n','O',0,0,0,3,'a','b','c',0,0,0,4,
        0,0,0,2,'h','i',0,0,0,3,'a',0,'b',0,0,0,4,'n','e','x','t',0,0,0,0};
    CHECK(size==sizeof expected && !memcmp(encoded,expected,size));
    CHECK(!test_read(encoded,size,"ollama","abc",AGENT_ARCHIVE_OK));
    CHECK(!memcmp(&source,&dest,sizeof source));
    for(size_t n=0;n<size;n++) CHECK(!test_read(encoded,n,"ollama","abc",AGENT_ARCHIVE_INVALID));
    CHECK(!test_read(encoded,size,"llama","abc",AGENT_ARCHIVE_IDENTITY));
    CHECK(!test_read(encoded,size,"ollama","ab",AGENT_ARCHIVE_IDENTITY));
    CHECK(!test_read(encoded,size,"ollama","xyz",AGENT_ARCHIVE_IDENTITY));
    encoded[size]=0;CHECK(!test_read(encoded,size+1,"ollama","abc",AGENT_ARCHIVE_INVALID));
    struct {size_t at;unsigned char byte;} malformed[]={
        {0,'X'},{6,'2'},{8,'X'},{12,0},{9,0xff},{13,0}, /* header, identity length, embedded NUL */
        {19,3},{17,1},{20,0xff},{23,0},{24,0}}; /* odd/oversize count, length, user NUL */
    for(size_t i=0;i<sizeof malformed/sizeof malformed[0];i++) {
        memcpy(encoded,expected,size);encoded[malformed[i].at]=malformed[i].byte;
        CHECK(!test_read(encoded,size,"ollama","abc",AGENT_ARCHIVE_INVALID));
    }
    agent_session_clear(&source);size=encode();CHECK(size==20);
    CHECK(!test_read(encoded,size,"ollama","abc",AGENT_ARCHIVE_OK));CHECK(!dest.count && !dest.used);
    memset(full,'x',sizeof full);
    CHECK(!agent_session_append(&source,full,sizeof full,"",0));
    size=encode();CHECK(size==28+AGENT_SESSION_BYTES);
    CHECK(!test_read(encoded,size,"ollama","abc",AGENT_ARCHIVE_OK));CHECK(!memcmp(&source,&dest,sizeof source));
    agent_session_clear(&source);
    for(size_t i=0;i<AGENT_SESSION_MESSAGES/2;i++) CHECK(!agent_session_append(&source,"x",1,"",0));
    size=encode();CHECK(size>0);CHECK(!test_read(encoded,size,"ollama","abc",AGENT_ARCHIVE_OK));
    CHECK(!memcmp(&source,&dest,sizeof source));
    CHECK(!agent_session_append(&before,"bad\0user",8,"",0));
    FILE *f=tmpfile();CHECK(f);
    CHECK(agent_archive_write(f,&before,"ollama","abc")==AGENT_ARCHIVE_INVALID);
    CHECK(ftell(f)==0 && !fclose(f));
    puts("PASS: archive exact portable bytes, every truncated prefix, malformed identity/length/role, trailing data and maximum bounds");
    return 0;
}
