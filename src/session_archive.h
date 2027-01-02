/* SPDX-License-Identifier: Apache-2.0 */
#ifndef AGENT_SESSION_ARCHIVE_H
#define AGENT_SESSION_ARCHIVE_H
#include "session.h"
#include <stdio.h>
#define AGENT_ARCHIVE_MODEL_MAX 1024u
#define AGENT_ARCHIVE_PATH_MAX 4096u
typedef enum {
    AGENT_ARCHIVE_OK, AGENT_ARCHIVE_INVALID, AGENT_ARCHIVE_IDENTITY,
    AGENT_ARCHIVE_IO, AGENT_ARCHIVE_EXISTS
} agent_archive_result;
/* Portable length-prefixed binary codec. No configuration secrets, token
 * usage, endpoint or runtime metadata included. Import validates fully
 * before publishing into out; out is unchanged on any failure. */
/* Exact serialized size for a validated complete history. */
size_t agent_archive_size(const agent_session *,const char *provider,const char *model);
agent_archive_result agent_archive_write(FILE *,const agent_session *,
    const char *provider,const char *model);
agent_archive_result agent_archive_read(FILE *,agent_session *,
    const char *provider,const char *model);
/* Save only a newly created file (0600 on POSIX). A failed write may leave
 * an incomplete new file, but never changes an existing file or history.
 * Load only from a regular file; close must succeed before publishing. */
agent_archive_result agent_archive_save(const char *,const agent_session *,
    const char *provider,const char *model);
agent_archive_result agent_archive_load(const char *,agent_session *,
    const char *provider,const char *model);
#endif
