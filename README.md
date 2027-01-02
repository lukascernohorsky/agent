# agent

A01 / A03 began as a standalone C17 request core and one-shot CLI.
The native CLI now also supports in-memory interactive sessions, and
optional Tcl terminal and Tcl/Tk graphical frontends are available.
Agent is independent of IDE. The CLI needs libai, but not Tcl, Tk or a
display server; the C unit tests do not require libai.

## Build and installation

For the coordinated stable snapshot, use `stable/ci-2026-12-30` in
both Agent and libai. The exact qualified versions and test results are
listed in [Tests and qualification](#tests-and-qualification).
Development checkouts and older compatible SDKs may support different
optional features; do not infer qualification from the branch name alone.

Build libai first. With C17, GNU make or BSD make, pkg-config and libcurl
development files installed, run from the Agent checkout:

    (cd ../libai && make)
    make
    make check
    ./build/agent --help

Agent and libai are public repositories as of this qualification checkpoint.
The default dependency is a sibling libai checkout. For another checkout
use `LIBAI=/path/to/libai`; for an installed libai, point to its matching
public headers and static archive instead:

    make LIBAI_INCLUDE=/usr/local/include/libai LIBAI_ARCHIVE=/usr/local/lib/libai.a

The same explicit paths work with the static libai CMake package, including
a relocated installation prefix. Replace `/usr/local` with the directory
containing the installed `include/libai` and `lib/libai.a`. Agent's native
make build does not require CMake or the libai source checkout in this mode.
The source-tree fixture is needed only for the additional integration tests,
not for building or installing Agent.

The integration tests additionally require Tcl and libai's source-tree
HTTP test fixture. With the default sibling checkout:

    make integration
    make check-token-toggle

For an installed libai, supply the same `LIBAI_INCLUDE` and
`LIBAI_ARCHIVE` values to these targets, with
`LIBAI_FIXTURE=/path/to/libai/tests/http_fixture.tcl` for integration.
On FreeBSD, set `TCLSH=tclsh8.6` if that is the installed Tcl binary.
The [Makefile](Makefile) supports a staged installation of an already
built executable, for example:

    make install DESTDIR=/tmp/agent-stage PREFIX=/usr/local

That target installs only the native executable. To install the optional
frontend scripts independently, use:

    make install-frontends DESTDIR=/tmp/agent-stage PREFIX=/usr/local

They are placed together under `PREFIX/share/agent`, including their shared
`text.tcl` helper. Installing them does not require the executable, libai,
Tcl or Tk to be present at install time. Running the terminal frontend requires
Tcl; the graphical frontend requires Tk 8.6 or 9. Both run the independently
built Agent executable.

## Explicit CLI, TUI and GUI modes

The native executable accepts `--cli` as an explicit alias for its existing
dependency-free CLI, including one-shot byte input and `--interactive`:

```sh
./build/agent --cli ollama http://127.0.0.1:11434/api/chat MODEL --interactive
```

The optional Tcl dispatcher provides the same mode spelling for all three
frontends without loading Tk for CLI or TUI:

```sh
tclsh ui/agent.tcl --cli ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL --interactive
tclsh ui/agent.tcl --tui ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/agent.tcl --gui ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
```

After `make install-frontends`, the dispatcher is
`PREFIX/share/agent/agent.tcl`. The previous direct terminal and Tk commands
remain supported. TUI uses an attached ANSI-capable terminal, never
redirected streams; it needs Tcl but no Tk or new mandatory package. The
ordinary CLI remains appropriate for redirected input/output. Windows TUI
requires an advertised ANSI-capable native console; separate native TUI
qualification on Windows/macOS/BSD is pending.

### Explicit native read-only workspace (POSIX)

For the selected local directory, without a provider or GUI:

```sh
agent --workspace list /absolute/selected/root
agent --workspace list /absolute/selected/root relative/subdirectory
agent --workspace preview /absolute/selected/root 'relative/file with spaces.txt'
```

This first native CLI milestone is opt-in. It starts no provider, executes no
file content, creates or modifies no file, and does not change the active
conversation or draft. It opens each path component relative to an open
directory descriptor, without following symbolic links, including components
of the chosen absolute root. Use the actual directory spelling (for example
`/private/tmp` rather than its symlink on macOS). Relative components may not
be empty, `.` or `..`; paths are limited to 4096 bytes and 64 components per
walk. The command does not recursively search, and is not an OS sandbox:
ordinary hard links and mounted directories are filesystem entries; there
is no atomic snapshot claim across concurrent directory renames.

Listings show up to 256 entries without descending into them. Exit 3 means
a capped listing; exit 2 reports unavailable/invalid input. Names are
escaped byte-by-byte outside printable ASCII (including backslash), not shell
expressions. Select a literal filename in the next command; never evaluate
listing output. Preview reads only an opened regular file, up to 1 MiB and
20,000 logical rows of strict NUL-free UTF-8. Invalid or oversized files
produce no partial preview; terminal control characters and backslash are
rendered as escapes, not interpreted. Windows explicitly reports the native
workspace capability unavailable until a corresponding safe reparse-point
implementation exists. Existing GUI/TUI direct file previews remain unchanged.
The new GUI menu **Read-only workspace...** opens an explicit root field and
relative-path field; Choose directory only fills the field. List or Preview
pins the native read-only result in the side pane, preserving the active draft,
transcript and selection. In TUI use `/workspace root PATH` (select and list),
`/workspace list ?REL_DIR?`, `/workspace preview REL_FILE`, `/workspace clear`, plus
`/workspace find LITERAL`, `/workspace find-next`, and `/workspace goto ROW`.
The GUI workspace chooser provides equivalent Find/Find next and Go controls.
Search is case-sensitive, a nonempty one-line literal up to 4096 UTF-8 bytes;
navigation uses the already pinned escaped view, never rereads a directory or
file. Find next advances without wrapping, including within a single row.
A missing or invalid match retains the view, and a new successful List/Preview
resets search. In GUI, the match start is shown on its retained display page;
ordinary Previous/Next still navigate page boundaries. Root and relative paths are literal Tcl list elements
(e.g. `/workspace root {/home/me/my project}`). F5 and existing preview
scroll controls remain available. No browsing or refresh is automatic.
The GUI/TUI rendered escaped view is independently capped at 1 MiB; failed
or oversized views retain the previous pin. Both use a fixed native frontend
protocol with encoded literal paths, not a Tcl filesystem fallback; Windows
reports the workspace capability unavailable, without restricting direct
explicit-file preview. The selected root is a path reopened for each explicit
action, not a persistent filesystem handle or atomic directory snapshot. See [Windows qualification plan](doc/workspace-windows-qualification.md).

### TUI context workspace

The TUI workspace has a retained conversation pane, bounded read-only
context preview, and a session/draft status line. A wide terminal displays
the preview on the right; a narrow terminal stacks it below the conversation.
Use the normal terminal frontend commands, plus:

- `/preview`: toggle the preview, retaining its selected mode, pinned
  row/file and scroll; `/preview follow`: follow the staged draft or current
  retained transcript location.
- `/preview draft`: inspect the staged draft; `/preview output`: pin the
  previous local output snapshot; `/preview follow-output`: follow newly
  produced local output. Both output views are bounded presentation snapshots;
  preview navigation itself does not replace the latest command output.
- `/preview line N`: pin a currently retained transcript line;
  `/preview file PATH`: explicitly read and pin a regular local UTF-8 text
  file (one literal Tcl list element, e.g. `/preview file {notes with spaces.txt}`).
  `/preview refresh` rereads the selected file explicitly; `/preview info`
  reports its snapshot path, bytes and logical rows.
  With a visible file preview, `/preview goto LINE` jumps to a logical row;
  `/preview find LITERAL` searches its existing snapshot (one literal Tcl list
  element, case-sensitive, up to 4096 UTF-8 bytes), and `/preview find-next`
  advances to the next nonoverlapping match without wrapping. The view moves
  horizontally to show the match; a failed search retains the current view.
  Successful refresh or selection resets the search; F5 retains it.
- `/preview next` / `/preview prev`: vertical navigation;
  `/preview right` / `/preview left`: horizontal character navigation;
  `/preview off`: hide the preview.
- `/compact ?on|off?`: compact the layout independently of the preview.

Preview operations never send a request, edit a draft or execute content.
File reads are explicit, read-only, NUL-free UTF-8 and limited to 1 MiB and
20,000 logical lines. Nonregular or invalid files are refused; ordinary
replacement/growth during a read is detected, and failed refresh retains the
previous snapshot. A pinned snapshot never silently rereads a changed file.
Pinned transcript rows expire if cleared or evicted, rather than silently
referring to new conversation data. Clipping is display-only, and the original
transcript and draft export/send limits remain unchanged. In default one-shot mode, token usage is shown
as unavailable (`Tokens n/a`); the optional native session mode below reports
last measured counts when supplied by the backend. Zero tokens are not inferred. Canonical line input remains the default. On a foreground POSIX UTF-8
terminal, opt in to the immediate key editor without another package:

```sh
tclsh ui/agent.tcl --tui --keys ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
```

F5 toggles the context preview without changing the selected row or draft;
F6 toggles compact density independently. On terminals emitting the
standard xterm sequences, Page Up/Down scroll the visible preview by
five rows and Shift+Left/Right by twenty characters, without submitting
or changing the current input. A hidden preview retains its viewport.
The same commands remain available in canonical line mode. The local line editor supports
UTF-8 character insertion, Left/Right, Home/End, Delete/Backspace,
Ctrl-A/E/U/K/W, Ctrl-D and Enter. Its vertical bar is the display-only
logical caret, not input. Unsupported escape keys never dispatch a request.
It uses the native Agent's private input protocol to hold and restore
terminal settings; normal exit, input closure and handled termination/job
control signals restore the original mode. A parent pipe closure also ends
the helper. A parent-side standard `stty -g` snapshot is also restored on close,
covering a helper-only uncatchable failure; if that utility is unavailable,
canonical input is retained. Suspend ends the key-input session rather
than leaving an altered terminal. No alternate screen is entered.
Windows/non-UTF-8/unsupported terminals or a legacy binary fall back to canonical input and the local
`/preview` and `/compact` commands. This stage does not claim full
readline-equivalent history/IME, raw key support on Windows, or a development
editor. A simultaneous uncatchable kill of both processes cannot run their
cleanup handlers; either process failing alone is handled.

The portable Tcl key/layout tests run in ordinary `make check`. On Linux,
`make check-tui-pty` optionally runs the real native PTY/signals/key regression
(Python 3 is used only by this explicit test target, not the application).

Česky: [Režimy CLI, TUI a GUI](doc/cs/modes.md).

## Optional native-backed conversation in GUI and TUI

The default Tcl launch remains independent one-shot requests. Opt in to a
real conversation, retaining native complete user/assistant turns:

```sh
tclsh ui/agent.tcl --gui --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/agent.tcl --tui --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/agent.tcl --tui --keys --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/terminal.tcl --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
```

The GUI **Session** menu provides New session, Save session, Resume session,
and Choose model (only for an empty session). In the terminal/TUI the
corresponding commands are `/session-new`, `/session-info`,
`/session-save PATH`, `/session-resume PATH` and `/session-model MODEL`.
Values are one literal Tcl list element, e.g.
`/session-save {my private conversation.agsess}`. They are never evaluated.
The status reports complete turns, byte counts and last measured input/output
tokens or n/a if not measured. Only explicit Send or a normal typed prompt
(or explicit draft send) submits a request; it includes retained complete turns.
The native interactive CLI continues using its established `--interactive`
session and `/history-save`, `/history-load`, `/clear`, `/model N` controls.

The frontends use a bounded, versioned binary native transaction, not parsed
interactive diagnostics: each explicit request loads the previous native
archive, invokes the existing chat implementation once, and publishes a new
archive and reply only after the whole turn succeeds. Failed/incomplete replies
and discarded GUI results leave the previous conversation unchanged.
**Discard pending result** discards the local acceptance of an in-flight reply;
it does not claim that a request already sent to a provider is cancelled.
No automatic retry, eviction, provider discovery, model fallback, file reading
or tool/command execution occurs. The native session limit remains 128
complete turns and 1 MiB total message bytes; start a new session when full.
Clear transcript is display-only; use New session to explicitly reset context.

Save creates a new local plaintext archive (private conversation data) and
never overwrites a file. Resume validates the entire archive and exact
provider/model in an empty session, without a provider request. Before the next explicit Send the frontend shows the resumed turn count and
restores the archived conversation into the bounded transcript in original
turn/role order. Ordinary UTF-8 messages are displayed literally. For safe
display, invalid UTF-8, NUL, CR and other control bytes are represented as
reversible `\xNN` bytes. Exceptionally long messages (over 16 KiB, 2048
characters in a line, or 256 display lines; escaped messages over 512 raw
bytes) are represented by a clearly marked turn/byte-count notice instead
of overwhelming the native transcript. The standard transcript line/byte
retention still applies; the canonical archive is unchanged and the complete
history is included in the next explicit Send.

The GUI Session menu **View session history...** opens an immutable
read-only snapshot of current history; **Preview archive...** chooses a
same-provider/model archive without resuming or replacing the current session.
The viewer shows provider/model, turn count, turn number, role and original byte
count. Choose User/Assistant or Previous/Next turn, then inspect complete
bounded pages in the F5 dock. Terminal/TUI equivalents are
`/session-history`, `/session-turn N user|assistant [PAGE]`,
`/session-preview PATH` and `/session-current`. TUI displays the selected page
in its read-only dock (ordinary preview scrolling/F5 still works).
Previewing never alters the active archive, draft, transcript selection,
or sends a request. Explicit Resume replaces the previous display, retaining
the draft; it does not pretend the previous transcript's selection belongs
to the restored rows. The format is compatible with native CLI history
archives; token measurements are not stored and are unknown after resume.
The current conversation is kept in memory, with temporary local archive input
for native requests; no automatic persistent save or startup restore is enabled.
The GUI and TUI require the matching native executable; old one-shot modes
remain available without it. Native CLI/headless remains independent of Tk.

This is the conversational-session and local history-reading milestone. A
reviewable workspace/tool interface, explicit tool approvals, native GUI model
catalog discovery and verified remote cancellation remain separate future
work; none is silently enabled by session mode.

## Using the native CLI

The native CLI optionally requests structured output with
`AGENT_RESPONSE_FORMAT=json-object` (requires libai's JSON-object API).
Absent or explicit `text` uses identical default text requests. Invalid
values, including empty strings, are rejected before contacting a provider.
Ollama receives `format:"json"`; llama.cpp receives
`response_format:{"type":"json_object"}`. Generation/sampling settings
remain independent. The response is a complete validated JSON object,
not a schema guarantee or remote capability check, and is returned
verbatim as data; no automatic execution, tool parsing, retries or fallback.
Malformed or incomplete objects, duplicate decoded keys, or the library's
bounded parser limits fail the request without printing or saving partial
content. A failed staged send retains the draft; an archive stores
messages only and replay uses the current explicit format setting.
Older libai versions support text and reject explicit JSON-object mode.

Native CLI stop preferences are independently opt-in via `AGENT_STOP_1`…
`AGENT_STOP_4`. Set contiguous variables starting at 1; each is a nonempty
distinct valid UTF-8 string of 1–256 bytes. Spaces, commas, LF, CR and tabs
are literal, not separators; no trimming or normalization occurs.
Unsetting all variables omits the stop field entirely. Older libai builds
reject explicit stop settings. Stop preferences are sent to the server
and do not prove that the server supports them; content returned by the
server is never locally truncated at a stop string. They compose with
sampling, generation and response format; archives retain messages, not
model settings, and repeat requests use the current explicit preferences.



Example endpoints for locally running providers (replace model IDs and
URLs with your own trusted settings):

    printf '%s' 'Ahoj' | ./build/agent ollama http://127.0.0.1:11434/api/chat aoo-agent-debug
    printf '%s' 'Hello' | ./build/agent llama http://127.0.0.1:8080/v1/chat/completions local-model

The CLI reads a single prompt until EOF, sends it to the explicit endpoint
and writes the reply bytes to stdout. Only use trusted endpoints. HTTP
URLs use plaintext transport; use HTTPS where appropriate. The core limits
each prompt and reply buffer to 1 MiB and discards failed responses.
With libai #105 or newer text-output support, the CLI uses the shared
collector to publish only completed replies after the provider returns
successfully. The logical byte limit and raw stdout are unchanged;
older SDKs retain the existing collector.
The interactive `/output` command reports exact visible bytes, LF breaks,
logical lines and final-LF state after the latest attempted reply completed.
It makes no provider request, reports unavailable before success or after
a failed attempt, and resets on clear, model change or archive load.
Removing stored history turns does not change the live reply observation.
Local query output is on stderr only, not tokens or wrapped screen rows;
raw stdout stays unchanged. Older SDKs report the measurement unavailable.
The local `/output-total` query sums completed interactive replies, their
raw bytes, logical lines per reply and LF breaks within this process.
Empty successful replies count; incomplete, cancelled and failed replies
do not. Successful replies count even if history could not retain them.
History edits, loading an archive, model changes and `/clear` do not rewind
this total; restarting resets it. Accounting overflow reports unavailable.
The query uses stderr only and is neither tokens nor terminal screen rows.
With newer libai text-summary support it also reports empty completed
replies, replies ending in LF and nonempty replies without a final LF.
These count reply boundaries, not a concatenated transcript; older SDKs
retain their previous totals and report format.
No implicit workspace reads, shell access, persistent history, automatic
fallback or autonomous tools. The output is raw model data.

The optional final argument `--interactive` enables line-oriented input.
Complete user/assistant turns are kept in memory during the session,
with a limit of 128 complete turns and 1 MiB of stored message bytes.
The history does not silently evict turns. Use the local history commands
to free space, or `/clear` to reset incomplete history.
Prompts go to stderr; replies go to stdout followed by a newline.
Use `/quit` or EOF to exit. Invalid lines and failed requests are reported
without ending the session; an error produces a nonzero final exit status.
`/status` shows the cumulative exit status (0 clean, 1 request failed,
2 invalid input), history completeness and stored turn/byte counts. It
does not contact the provider or reset the exit status; `/clear` resets
history, not earlier errors.
`/provider` shows local provider and model settings without printing the endpoint URL or contacting the provider.

With libai generation-options support, Ollama requests can explicitly set
`AGENT_OLLAMA_NUM_CTX=32768` and `AGENT_OLLAMA_NUM_PREDICT=4096`.
Unset values retain server defaults. The separate `AGENT_CONTEXT_TOKENS`
and `AGENT_CONTEXT_RESERVE` settings remain diagnostic only: they do not
change requests. Token usage is optional at build time: with matching
libai token-usage support, append
`TOKEN_USAGE_CPPFLAGS=-DAGENT_ENABLE_TOKEN_USAGE` to the make invocation.
The default build has no token-usage support. When enabled and measurements
are available, `/usage` displays the last measured input and output counts;
`/context` shows remaining input
budget computed from the last measured input and configured diagnostics,
not verified runtime capacity or the size of the next request.
`/provider` reports requested values, not verified model
limits. Older libai builds or other providers reject these Ollama-specific
options instead of silently ignoring them.

### Explicit Ollama runtime context observation

For the native line-oriented `--interactive` CLI, configure the complete
Ollama runtime endpoint separately from the chat URL, for example:

    AGENT_OLLAMA_PS_URL=http://127.0.0.1:11434/api/ps ./build/agent ollama http://127.0.0.1:11434/api/chat mistral3:latest --interactive

Only the explicit `/context-refresh` command performs a synchronous GET
(with a 10-second bound) for the exact configured model. No endpoint is
derived from the chat URL, no model is loaded, and there is no startup
request, background polling, or retry. Without an explicit endpoint, for
llama, or with older libai, the action is unavailable locally. `/provider`
reports endpoint configuration without printing the URL. `/context`
reports the last observation without performing a request.

A loaded model with reported `context_length` gives a historical runtime
window observation, not the model maximum or a guarantee of the next
request's capacity. The configured diagnostic budget and requested Ollama
`num_ctx` remain separate, even when they match the last observation.
Unloaded/unreported observations show unknown and invalidate prior token
usage; a changed positive window also invalidates it. Repeated observation
of the same positive window preserves usage. Failed refreshes preserve the
previous observation and do not change chat exit status or history.
`/clear` resets the observation and usage. Provider and endpoints are fixed
for the life of this CLI process; changing the selected model also resets
its observation and usage, so a new model inherits neither.
The optional Tcl GUI/terminal frontends launch independent one-shot chats,
so this persistent context command belongs only to the native interactive
CLI.

### Optional generation sampling preferences

The additive libai sampling API enables a small opt-in common subset for
Ollama and llama.cpp. Set only the integer environment variables you
want to request, before starting Agent (including its one-shot frontends):

| Variable | Accepted integer | Wire meaning |
| --- | --- | --- |
| `AGENT_TEMPERATURE_MILLI` | 0–2000 | temperature in thousandths (0.000–2.000) |
| `AGENT_TOP_P_MILLI` | 0–1000 | top_p in thousandths (0.000–1.000) |
| `AGENT_TOP_K` | 1–INT_MAX | top_k |
| `AGENT_SEED` | 0–INT_MAX | requested seed, not a determinism guarantee |

For example, `AGENT_TEMPERATURE_MILLI=700 AGENT_TOP_P_MILLI=900` requests
0.700 and 0.900. Unset variables are omitted, leaving server defaults;
explicit zero is transmitted where allowed. Leading zeroes are decimal,
not octal. Empty values, signs, whitespace, fractions and overflow are
rejected locally before any provider request. A libai build lacking the
sampling API rejects explicit sampling settings; defaults still work.
`/provider` reports the requested values or server defaults without
contacting the server. No generation settings are automatically enabled
or changed, and there is no capability discovery, retry, fallback or
promise that a server accepts these options.

Sampling preferences compose with the existing explicit context/output
settings for the selected provider. They remain fixed for this process,
including after `/clear`, history edits, model selection or archive load.
Session archives contain only the model/provider identity and message
bytes; loading an archive cannot restore or change sampling preferences.
The next explicit chat uses the current process configuration and the
restored history. The tests verify exact wire numbers, unchanged defaults,
partial options, local invalid settings, server rejection and history
replay for both adapters using only isolated localhost fixtures.

### Inspect and selectively remove native history turns

In the persistent native CLI, `/history-find LITERAL` searches complete
stored turns by exact, case-sensitive bytes and lists matching turn
numbers and roles only; it does not display the matching text. One space
or tab separates the command from the literal; any remaining leading or
trailing bytes are part of the query. A query is limited to 4096 bytes
and never crosses message or turn boundaries. UTF-8 input can be searched
literally; this is not a regular expression or token estimate.

Use `/history-turn N` to inspect one complete turn explicitly. It prints
private conversation data to the diagnostic terminal as escaped bytes:
printable ASCII is displayed directly, while controls, non-ASCII and
backslash bytes are shown as `\xNN` so terminal control sequences cannot
be interpreted. This is a safe byte view, not a Unicode-rendered
transcript. `/history-sizes` displays current turn numbers and sizes.

`/history-remove-preview N` predicts the exact remaining turns and byte
count without changing the session. `/history-remove N` explicitly removes
only the selected complete user/assistant pair, preserves the order of
all others, zeroes freed bytes and renumbers the remaining turns. It
invalidates the prior measured token usage without changing model
runtime/metadata observations or configured limits. No automatic request,
resend, file change or additional deletion occurs. Read-only inspection
can show stored complete turns in incomplete history, but preview and
removal require complete history; use `/clear` when necessary. These
commands do not erase existing archives or data already sent to a server;
they control the local history included in future ordinary chat requests.

### Save and resume native conversation history locally

In the persistent native CLI, `/history-save PATH` writes a new session
archive and `/history-load PATH` explicitly restores one into empty,
complete history. The rest of the line after separating whitespace is
used as the literal path (spaces permitted; no shell expansion or quotes
required). These are local-only actions, never automatic on startup,
model change, exit or any other command. Neither action makes a provider
request. A future ordinary chat request will include the restored turns;
load only an archive you trust and intend to send to your configured
provider. Provider type and exact model ID must match, but the archive
never stores or verifies the endpoint, credentials, configured limits,
model metadata or token measurements. Loading resets those prior
measurements/observations and does not reset cumulative chat exit status.

**Privacy:** the archive contains plaintext private conversation data.
Store it in a trusted directory and protect/delete it as appropriate.
A new file is created exclusively (POSIX mode 0600, subject to a more
restrictive umask); an existing file or final-component symlink is never
overwritten. On Windows normal filesystem ACLs apply. A failed write may
leave an incomplete new file, but cannot overwrite an existing one.
A malformed or incomplete archive is rejected without changing history.
This is a portable data format, not encryption or authentication.

Archive v1 uses bytes `AGSESS1` plus LF, one provider byte (`O` or `L`),
a big-endian unsigned 32-bit model-ID length and its bytes, a big-endian
32-bit message count, then for every alternating user/assistant message
its 32-bit length and exact bytes. No trailing data is permitted. Empty
archives and empty assistant messages are valid; user messages must be
nonempty and contain no NUL. The existing session limits (1 MiB message
bytes, 256 messages), 1024-byte model ID and 4096-byte path bounds apply.
The reader checks the entire archive in scratch space, accepts only a
regular file, and publishes only after successful close; no implicit
eviction or model change occurs. An incomplete in-memory conversation
cannot be exported or replaced; use `/clear` explicitly if needed.

### Text-only provider responses and separated metadata

Libai #94 introduced support for text responses that include a separate
ordinary `message.thinking` (Ollama) or `reasoning_content` (llama.cpp)
metadata field. Agent consumes only visible text events; the separate
metadata is not rendered, included in transcripts or session archives,
or sent back as conversation history. A metadata-only completion without
visible content fails the request, rather than producing an apparently
successful empty turn. Legacy adapters or different response schemas are
not silently guessed. There is no automatic request, reasoning-mode
change, or additional provider operation enabled by this update.

An isolated loopback integration control verifies initial and resumed
native chats, exact binary archive bytes, Tcl terminal transcript export,
and metadata-only rejection for each provider. A separate C test using
the installed libai stream adapter consumes the same saved history and
checks that split metadata frames do not become visible text and that a
metadata-only stream fails without changing the archive. This is a
library integration control, not a new streaming mode for Agent's native
CLI or its one-shot Tcl frontends.

### Optional Ollama model context metadata

Configure a full model-information endpoint separately from both the chat
URL and `/api/ps`, for example:

    AGENT_MODEL_INFO_URL=http://127.0.0.1:11434/api/show ./build/agent ollama http://127.0.0.1:11434/api/chat mistral3:latest --interactive

`/model-info` explicitly makes one synchronous POST (10-second bound) for
the exact selected model, with `verbose=false`. It does not load a model,
generate text, derive an endpoint, poll or retry. `/provider` reports only
whether the endpoint is configured. Without an explicit endpoint, with
llama, or with a libai build lacking the model metadata API, the action is
unavailable locally.

The model architecture maximum and server-reported serving context are
separate historical observations; absent values remain unknown. Neither
is the loaded runtime allocation from `/context-refresh`, nor the user's
requested generation limit or configured diagnostic budget. `/context`
shows all observations locally, without a request. A failed metadata
refresh retains the previous observation; a successful unknown response
replaces it. Metadata never changes loaded runtime capacity, configured
limits, generation settings, measured usage, history or chat exit status.
`/clear` and an actual model change reset the observation. This optional
feature uses the additive libai #93 model metadata API and belongs to the
persistent native interactive CLI only.

The original runtime-observation candidate #102 used libai #91 exact checkout
`2fe8a528c0f88ff08cce37ff86ea54d1d388597c4464b5c8be61a0598ce65e66`
(tree `7784bcc371a9ca60236e4080c0a4da257db162ca7b1030a0d80285e15220ae0b`).

### Explicit model catalog and selection

Provide the full listing endpoint for the selected provider, for example:

    AGENT_MODELS_URL=http://127.0.0.1:11434/api/tags ./build/agent ollama http://127.0.0.1:11434/api/chat mistral3:latest --interactive

For llama-server, use its explicitly configured full `/v1/models` URL
instead. `/models-refresh` makes one synchronous listing request (10-second
bound); there is no startup request, automatic discovery, polling, endpoint
inference, retry, model loading or provider switching. `/models` displays
only the last successful observation. A failed refresh retains the old
catalog; a successful empty result replaces it with an empty catalog.
Order and duplicates are preserved; an asterisk marks every exact match
of the selected model. The display escapes non-printing, non-ASCII and
backslash bytes as `\xNN` without changing the model identifier.

With libai ranked-index support, `/models-find LITERAL` searches the last
observed catalog locally (ASCII case-insensitive exact, prefix, then
substring matches). It retains original entry numbers and duplicates;
`/model N` still uses the original number. Searching never refreshes the
catalog, selects a model, clears history or sends a prompt.

For larger catalogs, a supporting libai build provides opt-in pages of 16
entries in the persistent native CLI. `/models-page` shows the current page;
`/models-page N`, `next` and `prev` move locally by page. `/models-find-page LITERAL`
starts a ranked, ASCII-case-insensitive search (1–4096 bytes) on the first
page; `/models-page all` removes the filter. `/models-page selected` follows
the exact active ID in the current view and enables following on subsequent
explicit refreshes. Manual page movement disables following. A successful
refresh recalculates the page using libai's geometry; if the selection is
absent, the current page is clamped without selecting any replacement.
A failed refresh preserves both the old catalog and its view. Duplicate
entries and original numbers are retained; `/model N` always expects the
original entry number, not a page number. `/models` or `/models-find LITERAL`
returns to the existing full local listing. No page command contacts a
provider, modifies the selected model, or clears history. This does not
introduce a catalog session in the one-shot Tcl GUI/TUI.

Use `/model N` to select the numbered entry explicitly, without contacting
the server. A different model requires empty, complete local chat history;
use `/clear` first if needed. No history is discarded implicitly, and
selecting the already active model is a no-op. The selected ID stays
independent of subsequent catalog refreshes (including removal or reorder),
and context observation and token measurements are cleared on actual model
change. Requested generation options remain configured; they are not
verified model capabilities. The catalog is bounded to 256 entries,
64 KiB of identifier storage and 1024 bytes per identifier; malformed or
oversized lists are never partially published. These catalog commands apply only
to the persistent native interactive CLI; optional Tcl session frontends
currently accept an explicitly typed model ID rather than discovering a catalog.


For llama.cpp/OpenAI-compatible generation use `AGENT_LLAMA_MAX_TOKENS=4096`
with a supporting libai build. It requests an output cap, not a context
window size or a verified server limit. Unset retains server defaults;
wrong-provider and unsupported-build requests are rejected.

`/help` lists the local commands; `/help COMMAND` describes a single command
(with or without its leading slash). Use `/help all` for all detailed
descriptions, or `agent --help-commands` to print the same reference on stdout
without starting a conversation. Unknown help topics remain local.
`/history`, `/context`, `/drop`,
`/undo`, `/trim BYTES` and `/clear` inspect or manage the in-memory history. `/history` includes the total
stored user and assistant byte counts separately, not token estimates. `/undo` removes the latest complete turn.
The trim byte limit accepts spaces or tabs around its decimal argument.
`/trim-preview BYTES` predicts the same complete-turn removal and remaining
storage without changing the conversation or contacting a provider.
`/history-sizes` lists each complete turn's user and assistant byte counts
oldest first, without displaying message text or estimating token usage.
Use `/history-sizes N` to show only the newest N turns (0–128), with their
original turn numbers; this does not change the stored history.
`/keep-turns N` explicitly keeps at most the newest N complete turns (0–128),
without contacting a provider. Zero discards complete turns; use `/clear`
to reset incomplete history. `/keep-preview N` predicts the same removal
and retained bytes without changing history or contacting a provider.
`--help` and `--version` do not require provider arguments or send a request.

## Tests and qualification

### Stable checkpoint: 2026-12-30

`stable/ci-2026-12-30` preserves the qualified Agent commit
`fa995a6c807ae5714b54b53ca9991d11765e006abce363f6b098dd0c0eaa3ccf`.
The native workflows verify the exact libai #115 checkout
`30ac97d8347cb30a6b5892f3b1802d2c3de23b3294f50019fff27bbc4228c296`,
tree `ffd19c36afc70dc75c7bf65819cbb79a951e151cc96fd77837fd31d072dc54a4`.
After integration into main, all four Agent jobs passed:
[C17 #396](https://github.com/lukascernohorsky/agent/actions/runs/52845288017)
and [Native make #290](https://github.com/lukascernohorsky/agent/actions/runs/52845287975)
(GNU make on Linux, BSD make on Linux and native FreeBSD). All three native
jobs ran 164/164 Tcl text tests and 147/147 real Tk tests, with zero skipped
or failed cases in those suites. The FreeBSD job recorded both kernel and
userland at 15.2-RELEASE and emitted `FREEBSD_AGENT_NATIVE_QUALIFIED`.
Libai independently passed 3/3 jobs and IDE 11/11 for the coordinated
18/18-job qualification. This tests the pinned package, local fixtures and
native frontends; it is not evidence that a live model, macOS or Windows
Agent build, remote service, packaging release, or autonomous tools have
been qualified. Older results below remain historical, not current pins.

### Test workflow and historical checkpoints

The [C17 test workflow](.github/workflows/ci.yml) runs `make check`
using an injected backend and does not require the separate libai checkout.
The [native make workflow](.github/workflows/native-make.yml) runs on
Ubuntu with GNU make and BSD make, builds the pinned libai, tests its
installed headers/archive, checks both token-usage configurations and
runs the Tcl/Tk tests and ordinary loopback fixtures. No live model is
required for these tests.

**FreeBSD test baseline:** native FreeBSD qualification must use
FreeBSD 15.2 or newer, on RELEASE (including patch levels), STABLE, CURRENT, or numbered BETA/RC.
The portable CI script and supported direct Make/Tcl test entry points
check and record the running kernel
(`freebsd-version -r`) and userland (`freebsd-version -u`) before any tests on
a FreeBSD host. Both must meet the numeric baseline; older and malformed
versions are rejected. STABLE/CURRENT/BETA/RC results are recorded as such, not
as RELEASE qualification.
The Ubuntu BSD make matrix job tests build-tool portability, not a
FreeBSD guest. The Native make workflow additionally defines a dedicated
FreeBSD 15.2 VM job with full libai native tests and staged installation
followed by Agent qualification, using native system make, strict compiler
warnings, required Xvfb/Tk tests and ordinary loopback fixtures. Native
qualification requires a successful run of that job;
the Linux release-model checks alone are not evidence of it.

Česky: lokální testy povolují FreeBSD 15.2 a novější ve větvích
RELEASE, STABLE, CURRENT, BETA i RC; minimum platí nezávisle pro kernel i userland.
Neplatné a starší verze se odmítají. Výsledky STABLE/CURRENT/BETA/RC nejsou
prohlášeny za kvalifikaci RELEASE.

The consolidated Agent source at PR #102 passed Native Make #150 and
C17 #256 on Ubuntu (88/88 text and 112/112 real Tk cases in each native
lane). This is historical evidence for that exact libai #91 pin, not a
result for a newer pin or native FreeBSD. Earlier pending notes below
refer to their respective development checkpoints. The earlier consolidated candidate #103
pinned libai #92 at commit
`92c43127ccdfa6c4a468e34a1fc37524a8cba4fa72bf3defdb2f131da0e073fe`
and tree `5ca6dcdb19a4aef2348945982fa52812befe7b8aa3edafa7d69df97967451cd1`;
both Linux native jobs and the FreeBSD job verify that pin. The earlier model
metadata candidate pinned libai #93 at commit
`c2aeac662ea333337278c2367439033294525c8e3e2d3c844880570fc206385f`
and tree `22e026ef1f812d72254154a374a224c9512c7555fafcef1d404ca1cdd8891fab`;
all native jobs verify that exact pin. Libai native #124 and C17 #230
completed successfully (3/3 jobs). Agent C17 remains independent of libai. The earlier
text-metadata qualification candidate pinned libai #94 at commit
`0d04782e1637b1712bca2c252ec96bfdfd1c8e77ba3e773753533e66546f43b0`
and tree `a1d4a3e5e86eb853914e8a6ce83baf2f57ac54aa876c847816a2a3b195f5288c`. The historical
sampling candidate pinned libai #95 at commit
`3f4244af030407a28aeaaeecf024483486de83424d1a54d34fe62a6f37fcb19d`
and tree `ac2cf2ec3d587ddc41926ca7def27d278587794e7720a64fdccaf656508ec618`.

The [portable CI script](ci/run.tcl) is also runnable locally.
For an already staged libai installation and its fixture:

    tclsh ci/run.tcl --make=make --with-libai=/tmp/libai-stage/usr/local --fixture=../libai/tests/http_fixture.tcl --stage=/tmp/agent-stage

Use `--make=bmake` for BSD make. Supply `--fixture` for the measured
token-usage and provider integration tests; without it the CI script checks
local token-mode diagnostics but does not use a sibling fixture implicitly.
The staged installation check also tests
the installed frontend help and local terminal commands without a model.
Without a graphical environment the
script reports the GUI tests as skipped; a failure-free headless run is
not evidence that the Tk event tests passed.

The original A01/A03 local qualification used libai at
`3a2cb7bb8d0e7492e61cc528f5c42ff8d8691aa308c16686e565ca41b11fb8c6`.
The earlier Agent #58 and #59 qualification used libai PR #49 at
`3c42e14156d503f1a1e7122716da592d91768fb7b764cfecb84ef6dfe3294c27`.
The Agent #58 checkpoint reported three successful hosted jobs
([C17 #204](https://github.com/lukascernohorsky/agent/actions/runs/51755493285),
[native make #98](https://github.com/lukascernohorsky/agent/actions/runs/51755493199)). Both native GUI logs actually reported 22/23; Tcltest cleanup incorrectly returned success. The GUI is not qualified by that checkpoint.
The subsequent #59 transcript-save change passed the local strict
GNU/BSD make checks with the
same installed dependency (23 Tcl text tests and 19 native regression
groups). Its two new Tk event tests were still pending at that checkpoint.
Neither checkpoint alone establishes live-model, native BSD-host or
Windows qualification.

The previous coordinated native workflow pin was libai PR #59 at
`73487ffb6dc93abd00bfe20a73870ddc0992583bff83cc2182eb51a949f68ff8`.
The coordinated qualification uses its installed headers and static archive,
not a libai build from Agent's source tree. Local strict C17 GNU and BSD
make checks both passed: 32 Tcl text tests, four synthetic FreeBSD release
baseline tests, 19 native regression groups, token usage off/on/off, and
installed frontend checks. The GUI event tests were skipped on the local
headless host; hosted and native FreeBSD qualification remain separate.

Agent #73 subsequently qualified the Tk metrics and Unicode search fixes
on exact test commit
`2441ed9142756b9dd5179546bf2b65597f1a6d521f0ebea220bf6a0e0b8ddada`.
[C17 #206](https://github.com/lukascernohorsky/agent/actions/runs/51790296261)
and [native make #100](https://github.com/lukascernohorsky/agent/actions/runs/51790296177)
passed all three hosted jobs. Both native make jobs actually ran and passed
37/37 GUI tests and 35/35 Tcl text tests, including the previous follow and
supplementary-Unicode failures. The merged transcript navigation, selection
and zoom work uses that synchronized follow implementation; its additional
GUI scenarios require a new hosted graphical qualification. The merge
candidate passed local strict GNU and BSD make checks with the same pinned
installed libai: 39/39 Tcl text, 4/4 FreeBSD baseline and 1/1 modeled GUI
test-exit checks, measured token diagnostics, native integration and
installed frontend checks. The 43 native GUI scenarios were not run on the
local headless host.

The previous Native Make #102 workflow pinned the qualified libai PR #62 test revision at
`a956547acd6026cedf1ff35e2d8524bdb4da7b15d19b7bcc103ce0bbc39917d1`.
The merged Agent candidate also passed local strict GNU and BSD make
qualification using this version's relocated CMake installation (API
0.1.0), including 39/39 text, 4/4 FreeBSD baseline and 1/1 modeled GUI
exit tests, token usage off/on/off with the measured fixture assertion,
native integration and staged CLI/frontend installation. This verifies
consumption of the installed public headers and actual static archive,
not CMake as an Agent build dependency. The existing native workflow
builds libai with native make. Native Make #102 passed 44/44 GUI tests in both Linux lanes. The new transcript accessibility candidate pins the qualified libai PR #63 test revision
`c97213306477ce66a108d83f303ed61c16463fd096537f30af9ad85a90104735` (Native Make #73 and C17 #179, all three jobs passed). Local GNU/BSD make tests against a freshly relocated standard CMake installation passed: 39/39 text, 4/4 FreeBSD baseline model, 1/1 modeled GUI exit, native integration and staged CLI/frontend installation. Native Make #103 subsequently passed 47/47 actual Tk scenarios on both make implementations and C17 #209 passed.

## Development roadmap

The original roadmap listed A05 TUI, A06 optional Tk GUI and A07–A08
context and sessions. The stable snapshot qualifies the native CLI and
optional terminal/Tk frontends described here, including explicit local
draft editing, transcript selection and review before a separate Send.
This does not implement tool authorization or automatic execution.
The later roadmap areas remain planned, not enabled by these frontends:
A09–A11 permissions and reviewed tools; A12–A15 VCS, MCP, ACP and optional
IDE integration; A16–A20 remote sessions, service mode, delegation,
adapters and packaging. Real model/provider and deployment qualification
remain separate from the isolated fixture tests.

The approved joint [native appearance plan (UI-N01–UI-N09)](doc/native-appearance-plan.md) covers Agent's graphical frontend and IDE's three launch profiles. UI-N09 (system cursor theme and size on first main/dialog window map) comes first, followed by the shared, independently shipped appearance package and adaptive appearance stages. Native qualification requires actual GUI evidence; CLI, terminal, headless builds and libai remain free of GUI dependencies. This plan adds no new mandatory runtime dependency.

## Optional frontends

For local use from the checkout, after building the CLI:

    tclsh ui/terminal.tcl ./build/agent ollama http://127.0.0.1:11434/api/chat aoo-agent-debug
    wish ui/gui.tcl ./build/agent ollama http://127.0.0.1:11434/api/chat aoo-agent-debug

After installing both targets with the default prefix, the equivalent
commands are:

    tclsh /usr/local/share/agent/terminal.tcl /usr/local/bin/agent ollama http://127.0.0.1:11434/api/chat aoo-agent-debug
    wish /usr/local/share/agent/gui.tcl /usr/local/bin/agent ollama http://127.0.0.1:11434/api/chat aoo-agent-debug

Choose the provider, endpoint and model explicitly. Unlike the native
interactive CLI, each ordinary frontend prompt starts an independent
request, without retaining previous turns in model context.

### Terminal frontend exit status

The Tcl terminal frontend continues accepting input after a failed request
or rejected prompt. On EOF or `/quit` it exits with status 0 for a clean
session, 1 if a request failed, or 2 if any input was invalid or oversized.
This lets callers distinguish a clean session without ending it early.
The Tcl terminal handles `/help` and `/status` locally. Status shows the
completed, failed and rejected prompt counts and cumulative exit status;
neither command sends a provider request or changes these counters. Unlike
the native CLI's `--interactive` mode, this frontend treats each ordinary
prompt as an independent request without retained conversational history.

### Graphical frontend

The Tk GUI accepts `/help` and `/status` in the prompt field without starting
a provider request. Status reports cumulative completed, failed and rejected
counts, retained even when the visible transcript is cleared. The
**Wrap transcript** option is on by default; turn it off to inspect long
code or output lines using the horizontal scrollbar. This changes only
presentation, not the transcript or pending prompt. Changing wrap mode keeps
the latest output visible when follow is enabled, without intentionally
moving a paused view. **Smaller text** and
**Larger text** adjust the transcript font independently of the prompt and
other controls; **Reset text size** restores the original platform font size.
The text, search highlights and request state are unchanged. **Follow new output**
is also on by default. Turn it off to read earlier transcript lines while
new output is appended; re-enable it to return to the newest output.
The view synchronizes Tk line-height metrics before scrolling to the end
on Tk 8.6.5 and newer, rather than using stale scroll fractions.
**Oldest** moves to the beginning and pauses follow mode; **Latest** moves
to the end and resumes it. Neither navigation button changes the prompt,
transcript contents or search highlight. Manual vertical scrollbar movement,
mouse-wheel scrolling, Page Up/Down and a successful transcript search also
pause follow mode, so subsequent output does not interrupt the earlier
text being read. Horizontal scrolling, empty queries and missing matches
do not pause it. The always-visible **Latest** button counts nonempty
transcript append updates while follow is paused (not requests, tokens or
unread lines). This includes local status text; retention is independent.
Choose **Latest** or re-enable **Follow new output** to
return to the newest output.
The visible transcript is retained up to approximately 2,000 logical lines
and 4 MiB of UTF-8 text. The oldest whole lines are discarded as needed,
without truncating a multibyte character. This limit affects only the local
display and its export, not request limits or model context. When lines have
been discarded, a persistent notice shows their cumulative count since the
last **Clear transcript** action; clearing resets the notice, not the
request counters.
Use the search field and **Find next** (or Return in the search field) to
highlight the next case-insensitive literal match, or **Find previous** (Shift+Return) to
search backwards. Both directions wrap around the transcript. **Match case**
is off by default; enable it to distinguish case, without interpreting the
query as a regular expression. Changing this option or editing a query clears its previous highlight and result. Newly appended output
invalidates a previous miss, and retention clears a match if any of it was
discarded. A wholly retained match stays highlighted. The matched text itself is
checked before highlighting, including supplementary Unicode characters.
**Highlight matches** marks up to the first 500 non-overlapping literal
matches in the retained transcript using the current case option; its
separate summary distinguishes a complete count from a truncated one.
It leaves the current directional match, view, native selection and follow
preference unchanged. **Clear marks** removes only these additional marks.
Editing the query, changing case, or changing the retained transcript
invalidates these snapshot marks; use **Highlight matches** again to refresh.
From the transcript, prompt or search field, Ctrl+F (also Command+F on
macOS) focuses and selects the search query; F3 and Shift+F3 find the next
and previous match without sending the pending prompt. Search, navigation
and export controls use separate rows to reduce the required window width.
In the GUI, **F5** independently toggles a right-hand read-only context pane.
Use **Transcript actions → Pin selection in side preview**, or the Draft menu's
**Pin current draft / Pin parked draft in side preview**, to capture a literal
snapshot. Previous/Next traverse bounded native pages (up to 1 MiB total);
Hide/F5 keeps the snapshot and page intact, Clear removes it. A new empty or
oversized pin leaves the previous snapshot unchanged. Explicitly clearing the
transcript also clears a pinned transcript selection. The dock uses the same
native reading font and palette as the transcript; it does not change or send a
draft, replace the native selection or execute content. **Open file...** in the
pane (or Transcript actions) explicitly selects a local UTF-8 text file using
the native chooser. The same read-only snapshot policy as the TUI applies:
a regular NUL-free UTF-8 file of at most 1 MiB and 20,000 logical lines.
The pane shows the filename, original byte count and literal paged text.
**Refresh** reads the selected file explicitly and resets to its first page;
a canceled chooser or unsuccessful refresh leaves the previous snapshot
untouched. No file is automatically reread or included in a prompt. This is
the pinned snapshot stage for files. In Transcript actions, **Pin latest
completed response** captures the most recent successful frontend output
without its synthetic transcript heading. **Follow completed responses**
explicitly opts in to replacing that dock snapshot on the next successful
completion, even if F5 currently hides it. Failed/partial responses never
replace the last successful snapshot; each new completed reply starts on
page one, while a pinned response keeps its current page. Empty success
is shown distinctly from waiting for a response. Clear transcript removes
the last response and any response preview/follow mode. No preview sends
a prompt, contacts a provider on its own or automatically rereads a file.
**F6** toggles the independent compact reading layout. It moves the existing
Latest/update indicator alongside the status, puts Wrap/Follow in Transcript
actions, and hides the search toolbar until **Ctrl+F** (Command+F on macOS),
Find transcript, or an explicit search action reveals it. Escape in the
search field or **Hide search** returns to the compact view. The search
query and marks, draft, reading position and pinned preview remain intact;
the existing F5 preview and F8 optional-tool choices are not changed.
Uncheck **Transcript tools** (F8 anywhere in the window) to collapse the
optional navigation, export and font panels and give the transcript more
space. The prompt, send control, search, retention, wrap and follow stay
available. **Transcript actions** gives access to navigation, selection,
copy, local save and information commands in both layouts. Feedback from
these actions and transcript keyboard shortcuts stays visible. Restoring
the panels keeps their state, and a paused reading
position stays at the same retained line when space permits. With focus in
the transcript, Ctrl+Plus / Ctrl+Equals, Ctrl+Minus and Ctrl+0 (Command on
macOS) zoom or reset the text even while its font panel is hidden.
See [Czech transcript instructions](doc/cs/transcript.md).
Search does
not send a request or edit the transcript. **Save transcript...** opens
a local file chooser and writes the currently retained visible transcript as
UTF-8 text with LF line endings, even while a request is running. It excludes
unsent prompts and the text widget's implicit final newline. Canceling the
dialog leaves the transcript unchanged. **Transcript info** reports the
retained text's logical line count and UTF-8 byte count, not the model
context or token usage. The summary is cleared when the transcript changes;
use the button again for the current counts. **Select transcript** selects
all retained visible text, without the implicit final newline; **Clear selection**
removes the selection without deleting text or clearing the search highlight.
**Selection info** reports a snapshot of the selected text's logical lines
and UTF-8 bytes, not model data or tokens.
**Copy selection** and **Copy transcript** explicitly copy retained visible
text to the system clipboard, excluding the widget's implicit final newline
and the pending prompt. An empty selection or transcript leaves the clipboard
unchanged; clipboard errors are shown in the transcript status.
**Find selection** uses a nonempty
single-line selection as a literal query (including punctuation and
whitespace) with the existing search options; multiline or empty selections
leave the current query unchanged. These controls are local presentation
only and do not send a request.

The Tcl frontends also support headless usage help: `tclsh ui/terminal.tcl --help` and `tclsh ui/gui.tcl --help`. Help exits with status 0; an incorrect argument count exits with status 2 before loading Tk.

Hosted native CI now uses `--require-gui`, so a missing graphical
environment fails instead of silently skipping the GUI. A headless
regression checks that the actual Tcltest cleanup preserves failure exit
status even when Tk is present. The follow-output control explicitly moves
to the bottom when reenabled. The corrected Tk tests still require a real
display; the historical 22/23 result is not called a pass.

For the coordinated pinned libai build, the local HTTP fixture must
exercise supported generation-option diagnostics; missing features no
longer count as a skip. The token-usage-enabled build also exercises the
existing measured input/headroom assertion before switching back off.
The staged executable must be byte-identical to the tested binary.

The libai #59 test-integrity update changes only tests, build checks and documentation.
The installed static archive and public headers were compared byte-for-byte with #58.
The mandatory GUI failure exit check, token-enabled local fixture and installed
frontend checks are independent of hosted desktop availability.

Native Make #101 exercised the pinned libai revision but failed GUI
scenario 43 on both GNU and BSD make when shrinking the transcript font
(42/43). The correction settles Tk idle geometry updates before syncing
the following view; paused navigation is unchanged. Scenario 43 is
unchanged and scenario 44 additionally checks reset after enlarging.
Native Make #102 subsequently passed all 44 GUI cases on both GNU and BSD
make using the exact pinned libai package; C17 #208 also passed. The new
layout, shortcut and wrap-follow cases (45–47) are additional graphical
regressions awaiting native GUI qualification, not part of that result.

The transcript-copy candidate now pins libai PR #64 test revision `891158a354928ee8273209899b3c007b44c294f87cd0c1e2441dd72adddf17c8` (Native Make #74 and C17 #180, 3/3 jobs). Four relocated libai package layouts preserve the installed LICENSE byte-for-byte; Native Make #104 passed 50/50 actual graphical cases on both GNU and BSD make; C17 #210 passed. The following explicit “Save selection...” action exports only the snapshot of selected visible text in UTF-8, never opens a chooser for an empty selection and does not change the transcript. Two new graphical tests await qualification.

The next candidate pins libai PR #65 exact qualified checkout `50ba0b2a0248fedeb290654e79beb9be6bc26154af407c811de42f2d6b1fe464` (Native Make #75 and C17 #181, 3/3 jobs). The generated header inventory regression and all four relocated package layouts passed. Downstream graphical qualification remains pending.

Native Make #105 ran all 52 GUI cases on GNU and BSD make; the two new
selection-export cases passed. The older layout assertion (45) expected
the status in row 1, now occupied by the explicit save-selection button.
The updated regression checks the new button's row and column as well
as the status row and all prior query/navigation positions. Native
requalification is pending; C17 #211 passed.

Native Make #106 qualified all 52 GUI cases on both GNU and BSD make
after correcting the export layout assertion; C17 #212 passed.
The transcript now additionally accepts Ctrl+A, Ctrl+C and Escape while
it has focus (Command+A/C on macOS), without redefining editing shortcuts
in the prompt or search field. The new keyboard regression awaits native
graphical testing.

The subsequent candidate pins libai PR #66 exact qualified checkout `7d2867359600396823eda798a68370ff313e9627c111028c82a600ac2f1b16f9` (Native Make #76 and C17 #182, 3/3 jobs). Four relocated libai package layouts with whitespace in the path passed public consumer, header, license and archive inventories. Downstream qualification uses a standard relocated prefix; downstream whitespace support is not implied.

Native Make #107 qualified the transcript selection shortcuts (53/53
graphical tests in each Linux lane). Ctrl+Home and Ctrl+End in the
transcript now jump to the oldest or latest retained output and
synchronize Follow new output. Input and selection are unchanged.
The new graphical case awaits qualification.

The next candidate pins libai PR #67 exact qualified checkout `51383eb2156d4f161275271a47ee91b162a7ed8589254e03b696b68af2070a58` (Native Make #77 and C17 #183, 3/3 jobs). Four relocated packages and an independent CMake build-tree consumer passed. Downstream graphical qualification remains pending.

The marked-matches candidate pins libai PR #69's exact qualified checkout
`8e7c3ae76cc3e3838026d8d0b71f83946a8d3a9b2decb079da00654443fa45c8`,
tree `0d2322cdbcc374194a50b485d3af133b5d8b240d0b36dc5cc18921c88b8cdf35`.
The tested revision has the same source tree as PR #69 head
`7138f973268b28129f9e2ff41da79404ce1078b662284eae165c13831e908650`.
Native Make #79 and C17 #185 passed all three libai jobs on this tree.
The embedded CMake packaging changes do not replace the standalone
installed archive consumed by Agent. Downstream graphical qualification
of the marked-matches candidate remains pending.

Native Make #110 completed the marked-matches behavior checks but reported
an exact-string mismatch in GUI case 59: its expected list had five spaces
between two elements, whereas the actual Tcl list had one. All asserted
values matched, including the 500/501 boundary. The canonical expected list
preserves the original exact assertions; requalification is pending.

Native Make #111 and C17 #217 subsequently passed all three jobs with
the exact same libai #69 checkout; both Linux make lanes passed all 59
native Tk tests. The optional collapsible transcript tools and shortcut
tests are additional work awaiting native graphical qualification.

The compact transcript tools candidate pins libai PR #70 qualified checkout
`41a8af18e928045700ad3c8155f5ee86aa68de120c39113a9f443d802bdb7ac4`,
tree `fb6b62a81139374e63f0b480159c88d862b4bab2bd2fef7eec8a5f851d24467e`,
matching PR head `cac9378ccadcaa1992db4e5b28f0ffced36de3e5b0068403b6ad69cb77574c18`.
Native Make #80 and C17 #186 passed all three libai jobs. The source-freshness
build change does not alter Agent's installed libai API.

The persistent transcript actions candidate pins libai PR #71 qualified
checkout `85fc618d4e5b161cfb3615c3ab4a463ff5a3df5fa31ba30bcef8106cf741554a`,
tree `486925864111aaad6f8e96f4918ccef3db2bb543732dfca20643b5f81e9a5e8a`.
Native Make #81 and C17 #187 passed all three libai jobs.

The paused-output indicator candidate pins libai PR #72 qualified checkout
`de8b44ff8ae9f7e29a4c89052101d8d178e8ecd3c3f1a6379fbda0cf0c9dd5b6`,
tree `27a5e82328b2d489d0e687779d3f47eaae002433cf28ac7144c324b1102684c5`.
Native Make #82 and C17 #188 passed all three libai jobs, including
the direct test-entry-point and runtime CTest host-gate failure models.
Agent applies its own native host gate for direct test entry points.
A rejecting policy in a disposable copy verifies that direct Make/Tcl
test commands stop before test work; this is not native FreeBSD qualification.


The GUI **Draft** menu lets you explicitly park one unfinished input in
memory, restore it into an empty composer, or swap it with a different
unfinished input. Both cursor and selected text are restored. An existing
slot or nonempty composer is never implicitly overwritten; Discard affects
only the parked prompt. The 1 MiB UTF-8 limit applies to parking/swapping.
No draft is saved on disk, submitted, added to request history or exported
with the transcript. It lasts only for this GUI session.

If an already-launched GUI request fails, its original prompt, cursor and
selection are held in a separate session-only recovery slot (at most
1 MiB UTF-8). The Draft menu can **Restore last failed prompt** to an empty
composer, **Park last failed prompt** when the parked slot is empty, or
**Discard last failed prompt**. An occupied current or parked draft is never
overwritten. Only the most recent failed launch replaces an older failed
snapshot; a successful request, local commands and clearing the transcript
do not discard it. Launch rejection leaves the current draft unchanged.
Recovery never retries, sends, persists or exports the failed draft; Send
remains explicit. Closing the frontend discards the recovery slot.

In **Transcript actions**, **Bookmark reading position** records the top
visible logical line (not a wrapped display line). **Go to bookmark** lists
up to 32 retained positions, ordered by their current line numbers; an
explicit jump pauses following new output. Remove the bookmark at the
current reading position, or clear all bookmarks using the same menu.
Bookmarks follow logical lines when older lines are discarded, and evicted
positions disappear rather than pointing to different content. Clearing a
transcript clears its bookmarks. These controls remain available with F8
tool panels hidden. Bookmarks persist only in memory for the GUI session;
they do not edit the transcript, change the draft, send requests or write
files. Native graphical qualification of the new bookmark actions is pending.

The next candidate uses libai #73 checkout
`ef1003f05908500f8f2bd15454d1b3b1cac9945fc1125f0a04847630774de665`
(tree `db46492fae1d8b0d429c3ab2d5ccdaef0846672f885198b5b06f81f765c2a05f`),
including exact installed public-header inventory checks. Native graphical
qualification of the draft actions is pending.


The standalone Tcl terminal frontend now offers `/transcript`,
`/transcript-info`, `/transcript-clear`, `/transcript-find LITERAL`, and
`/transcript-save PATH`. The session retains only successful ordinary
prompt/displayed-response exchanges (sanitized, at most 2000 logical
lines and 4 MiB UTF-8). It never resends them to the model. Literal
search reports up to 100 matching retained lines;
`/transcript-find-context LITERAL` also shows one neighboring line on
either side, merges adjacent groups, marks selected matches with `*`
and separates disjoint groups with `--` (max. 100 marks and 300 lines).
It preserves the current reading position and bookmarks. Export is explicit,
UTF-8/LF, and creates a new file only, refusing existing paths. A failed
export does not change request counts or session exit status. Nothing is
automatically saved when exiting the terminal.

For long retained output, `/transcript-page` displays the current numbered
page (starting at the oldest retained line initially), and
`/transcript-page LINE` starts a page at the specified retained line.
`/transcript-prev` and `/transcript-next` move by up to 40 logical lines,
and `/transcript-tail` displays the latest 40 lines. The page numbers match
`/transcript-find` and refer only to the retained snapshot, not historical
request or token numbers. Appending new output does not move a page's
retained starting position. If retention removes that line, navigation
reports the eviction and returns to the oldest retained line; clearing
the transcript also resets the reading position. At either end, paging
stays within the retained text. These commands do not call the provider,
change the request counters or exit status, or write a file. Invalid page
arguments are reported locally.

The terminal transcript candidate now qualifies against the exact libai
PR #74 test checkout
`2d939956082c1f0141b3d8a3ebcec370861a8be3a5fe7200830fe36124c76baf`
(tree `a7deef873eb20fe07a93a472fd6371ea08c03bf747c832bbc9346253ba9a0e07`).
Native Make #84 (GNU and BSD) and C17 #190 passed all three libai jobs,
including the actual relocated libcurl development paths and portable
pkg-config argument decoder. Against the freshly relocated standard
CMake libai package Agent's local GNU/BSD core/session, 46 text tests,
five host-gate models, GUI-exit check and installed frontends passed.
Native Make #116 subsequently passed 68/68 Tk scenarios in both Linux
lanes; C17 #222 passed. The new terminal paging workflow has independent
local Tcl coverage; new hosted qualification remains pending.

The paging candidate pins qualified libai PR #75 test checkout
`707581ba1664c870d140509592bc0c0f4fdd16e2753ddd9a7e7c5622d5a68a43`
(tree `0bc6aede458ca231191bf178686eb66fa5e21886b8650ac4b56606dd18465761`).
Native Make #85 and C17 #191 passed all three libai jobs, including
the generated package output freshness tests. Against the actual
fresh relocated package, Agent GNU/BSD core/session, 51/51 text tests,
5/5 modeled host gates, GUI-exit and installed functional terminal
pager passed. Hosted Agent qualification is pending.

The GUI transcript bookmarks candidate uses the exact libai PR #76
qualified checkout `416950445ae71c7462913f4f0c5ace28709db0b2962f26b9f4d95e074a48e699`
(tree `618f9646046d3062ee129b4d8407db43d211792972f30f62463849385c0a30e4`).
Native Make #86 and C17 #192 passed all three libai jobs, including
custom Make layout relocation and matching installed consumers. Local GNU
and BSD Make builds of Agent against the physically relocated #76 package
passed core/session, 53 text tests, five host-gate checks, one GUI-exit
test and installed frontend checks. Native graphical qualification of
bookmarks is pending.

### Terminal transcript bookmarks

Use `/transcript-bookmark LINE` for a numbered retained line, or omit
LINE to bookmark the current page's first line (the oldest retained
line before paging). `/transcript-bookmarks` lists up to 32 stable
decimal bookmark IDs and current retained line numbers. Use
`/transcript-bookmark-go ID` to open a 40-line page at that position,
`/transcript-unbookmark ID` to remove it, or
`/transcript-bookmarks-clear` to clear all marks without moving the page.
IDs remain stable when earlier lines are discarded; marks disappear
when their own line expires. Clearing the transcript removes them and
never reuses their previous line IDs in the same terminal session.
Malformed and expired bookmarks are reported locally. No bookmark
command sends a request, changes request statistics, or writes data.

This candidate consumes the exact qualified libai PR #77 test checkout
`4ca86fe1ff761a7b9aa17921173a65a59a79de9748f183ab235ad983ba225789`
(tree `e423661e1eea8800abbb1b484b4ae74b4feb89850d8439d523157dc411a1d721`).
Native Make #87 and C17 #193 passed 3/3 including real independent Ninja
Multi-Config Release and Debug receipt checks. Local GNU and BSD builds
against its physically relocated CMake package passed core/session, all
57 text tests, five host checks, one GUI-exit check, and the actual
installed terminal bookmark commands. Native graphical qualification
of the unchanged GUI for this candidate is pending.

For exact retained-row work, use `/transcript-show-lines FIRST LAST` and
`/transcript-save-lines FIRST LAST PATH` in the terminal. The former displays
numbered rows; the latter creates only a new UTF-8/LF file, preserving
blank lines and existing final newlines. Invalid or reversed ranges stay
local. In the GUI, **Transcript actions → Select retained lines...**
selects an inclusive range for explicit copy/save via existing selection
actions. An intact captured range may rebase after earlier retention;
a discarded, cleared or changed range is refused until refreshed.
Neither operation sends any text, changes a draft, or touches request counts.

The graphical **Transcript actions → Go to retained line...** chooser
uses the retained line numbering captured when opened. Appending output
or trimming earlier lines repositions intact captured lines; an expired
line or a cleared transcript is refused until the user refreshes the
chooser. **Reading position** reports the current logical line and total.
These actions only navigate local display text, never change the draft,
bookmarks, counters or selection, and do not send a request.

The retained-line candidate consumes exact libai #78 checkout
`f455fd20e6b492bdd9f373b04b7903f393c525147f4d54c25cc88e41b30f3a27`
(tree `e6e00ace6c72c229441b38577f8f860932afb74eb2ccd0148161713367b6ef6b`).
Native Make #88 and C17 #194 passed 3/3 including the corrected
cumulative measurement summary. Both local GNU/BSD core/session lanes,
58 text cases, five host checks, one GUI-exit check and installed
frontends passed against the relocated package. Four new graphical
cases await actual hosted Tk qualification.

This contextual terminal-search candidate uses exact libai #79 test
checkout `2f6c7c059544d2066f24df97c7c2d9cecb72dac17832fe3d09b0586b05f37a71`
(tree `00247affd19f30f5dd1dee0ba4202d66b9a31d9cec39af9900179fd933dbb59a`). Its C17 #195 and Native Make #89
passed all three hosted jobs. Local GNU/BSD core/session and 61 text
cases, five host checks, one GUI-exit check and installed frontends passed
against the physically relocated package. The new terminal commands
are tested with inert local transcript fixtures; hosted qualification
of this Agent candidate remains pending.

The GUI composer also displays live UTF-8 input bytes and how many bytes
remain (or exceed) the existing 1 MiB prompt limit. A parked draft has an
independent count; parking, restoring, swapping and discarding update it.
This is not a token estimate or a new restriction. The draft stays
editable, and the previous send and parking checks remain authoritative.

Agent #90's contextual-search candidate subsequently passed Native Make
#121 (75/75 actual Tk cases on each GNU/BSD lane) and C17 #227.
The live composer-budget candidate now consumes qualified libai #80
checkout `51605fc710279f3d0808c64b4d4df2d0a4b2145205024d90f2d0285c2873ae3f`
(tree `a11a3e890696e816e81b884074ee4c3b5721ba5c5975de596ee169375d2b6b65`).
Native Make #90 and C17 #196 completed all three libai jobs, including
effective C/API metadata disagreement rejection and the multi-config
package tests. Both local GNU/BSD Agent lanes passed core/session,
62 text cases, five host checks, one GUI-exit case and actual installed
frontends with the relocated new package. Four new graphical cases
await actual hosted Tk qualification.

The Draft menu also offers read-only, word-wrapped views of the current
and parked drafts. Previewing does not swap, send or save either draft;
it closes if the displayed draft changes, while changes to the other
draft leave the preview open. The existing 1 MiB UTF-8 limit bounds
preview memory, without changing ordinary editing or send behavior.


### Conversation outline (graphical transcript)

**Transcript actions → Conversation outline...** shows up to the newest
100 retained prompt/response display sections in chronological order.
Filter All/Prompt/Response, Refresh and Go (or double-click) navigate
retained logical lines. Entries derive from explicit display events,
never text that merely resembles a role marker. Local help/status are
not sections. Trimming earlier lines rebases intact entries; partially
discarded sections go to their first retained line, fully discarded
sections and snapshots from a cleared transcript are refused. No
transcript text is copied into the outline; neither navigation nor
filtering sends a request or changes the prompt, selection, counters or
saved data. The coordinated candidate uses the exact libai #82
qualified revision and tree.

### Reading colors (graphical transcript)

Open **Transcript actions → Reading colors** to select System, Light,
Dark or High contrast for the transcript and any open read-only draft
preview. New previews inherit the choice. System restores the actual
original colors of each widget, including selection and search highlights.
Explicit palettes preserve selection, search highlighting, font, wrapping,
follow mode, transcript and draft contents. This is a local session-only
choice; no whole-application theme or saved preference is changed.
The menu remains available with the optional tool panels collapsed.

### Expanded local composer

Draft → Edit in expanded composer opens a separate word-wrapped,
multiline native Tk editor with Undo and a live UTF-8 byte budget.
The temporary buffer is not sent or persisted. Apply updates only the
current composer when its captured revision still matches, the draft
is within the existing 1 MiB UTF-8 limit, and the native entry preserves
the exact content. An unchanged Apply retains the original caret and
selection. If the current composer, its parked/restore workflow or the
byte limit changes, the editor refuses an unsafe overwrite; discard
the temporary edit and reopen to start from the new prompt. Both scopes
show whether there are unapplied edits. Escape, closing the window, or
quitting the application cannot silently discard changed text: use Apply
or the explicit Discard edits button. An unchanged editor closes normally.
Neither action sends a request; the ordinary Send action remains separate.

The expanded composer includes a local literal, case-insensitive Find field.
Use Ctrl+F (Command+F on macOS), Enter/Shift+Enter or Previous/Next
(F3/Shift+F3) to move through matches with wraparound. It highlights only the
current match without moving the insertion point or modifying the draft.
Editing text or the query clears the highlight. Searches are bounded to a
4 KiB UTF-8 query and the existing 1 MiB draft limit; they never send data.

Use Go to line (Ctrl+G, or Command+G on macOS) in the expanded editor
to jump to the beginning of a logical line, independent of wrapping.
The position indicator follows the native caret and actual line count.
The line entry accepts decimal numbers, including leading zeroes, and
rejects invalid or out-of-range input without moving the caret or
selection. A trailing newline creates a real blank line, not an extra
Tk sentinel line. Navigation stays local until Apply; it never sends text.

Use **Range first**, **Last** and **Before** with **Delete rows** or
**Move rows** or **Copy rows** for inclusive existing rows. Move and copy use the original row
numbering; Before one past the last existing row means the end.
The range's Rows indicator excludes the phantom row after a terminal LF
(unlike Go to line, which can navigate to that blank insertion position).
Use positive decimal row numbers without leading zeroes. A move inside
or immediately following the selected range is a no-op. Each successful
edit is a single native Undo/Redo step and preserves UTF-8 BOM, LF/CRLF
and trailing newline for moved text. Ambiguous boundaries, empty-result
deletion and invalid ranges are refused without modifying the draft.
Copy duplicates the original range before the selected row (even inside
that range); source rows remain. It preserves the BOM, source separators
and final-newline state, refuses ambiguous boundaries and obeys the prompt
byte limit. These controls work on both expanded current and parked editors; the
actual prompt remains unchanged until Apply, and nothing sends a request.

**Select rows** highlights the exact original range, including the selected
line separators, without editing the draft; use native Copy to copy that
selection. **Save rows...** writes the same range to a new UTF-8 file.
Both use First and Last only; Before is ignored. The source bytes are
preserved, including an original leading BOM when row 1 is selected and
all selected LF/CRLF delimiters. An unterminated final row stays unterminated;
there is no extra row after a terminal LF. The save captures a snapshot
before opening the chooser and refuses existing files, invalid ranges or
invalid/oversized text. No undo history, current prompt or parked draft is
changed and no provider request is made.

**Replace in rows (exact)** limits a literal, case-sensitive replacement to
the inclusive First–Last range, using the existing Find and Replace fields.
Unlike whole-draft Replace all, it never searches across an original row
separator. It preserves the original leading BOM, LF/CRLF and final-row
termination; neither query nor replacement may contain CR, LF or NUL.
Empty replacement deletes a match, but an ambiguous new row boundary is
refused. At most 1024 original matches are replaced in one native undo step;
newly inserted text is never searched again. The existing byte limits
continue to apply. Before is ignored; the actual current/parked prompt is
unchanged until Apply, and nothing sends a request.

**Order rows** rearranges the contents of the inclusive First–Last range
using the adjacent **ascending**, **descending** or **reverse** choice.
Ascending/descending use Tcl's literal, case-sensitive ASCII/character
ordering, not locale-aware or numeric ordering; reverse simply reverses
the selected contents. The existing LF, CRLF and unterminated EOF
boundaries stay at their original positions, rather than following the
reordered text. Any leading BOM remains metadata. Content outside the
selected range stays exact; Before is ignored. At most 16,384 rows can
be ordered at once, within the same draft byte limit. Ambiguous new row
boundaries (e.g. moving an empty row to unterminated EOF or a bare CR
before LF) are refused. Each changed arrangement is one undo step.
An unchanged or refused operation leaves both text and history untouched.
The actual prompt is not changed until Apply and nothing is sent.

**Indent rows** and **Unindent rows** use the inclusive First–Last range
and the adjacent Spaces choice (1–16, default 4). Indent adds exactly
that many ASCII spaces; unindent removes exactly that prefix only from
rows that have it. Tabs and shorter prefixes are unchanged. Blank rows,
Unicode, original BOM, LF/CRLF and EOF boundaries are preserved; an
ambiguous new boundary is refused. Up to 16,384 rows within the existing
byte limit can be edited. A changed operation is one undo step; no-op or
refusal preserves text and history. Before is ignored. The current or
parked draft remains unchanged until Apply, and nothing sends a request.

**Trim trailing spaces/tabs** removes only ASCII spaces and tabs at the
end of each selected logical row (First–Last), preserving leading and
internal whitespace, Unicode whitespace, BOM and original LF/CRLF.
It refuses a newly ambiguous separator or an empty unterminated final
row. The 16,384-row limit applies; a change is one undo step. No-op or
refusal preserves history, and nothing sends a request or applies the draft.

**Review changes** compares the expanded draft against the snapshot taken
when the editor opened. It reports exact UTF-8 bytes, logical row counts
and leading BOM presence before and after the edits. It treats LF/CRLF and
an unterminated last row as distinct and identifies unchanged leading and
trailing rows. The enclosing changed region (not a line-by-line diff)
may include unchanged rows between separate edits; its current rows are
highlighted for native selection/copy. A deletion-only region has no current
rows to select. The report contains no draft text and is cleared by another
edit. Reviewing never edits, applies or sends the draft.

Use **Convert line endings** with the adjacent lf or crlf choice in the
expanded editor, or /draft-eol lf or /draft-eol crlf in the terminal.
The explicit conversion changes only existing LF/CRLF separators, preserving
the BOM, Unicode, blank rows and whether the last row is terminated.
A bare CR, invalid text or oversized result is refused. A changed draft
creates one undo step; a no-op preserves history. Neither action applies,
sends, or changes the original baseline.

**Restore original** explicitly restores the exact opening snapshot of
the expanded current or parked draft, including a leading BOM, mixed
LF/CRLF and an unterminated final row. It is a single local native Undo
step, so the complete previously edited buffer can be recovered with
Undo and the restored original with Redo. If the editor opened with an
empty current prompt, restoring it makes the expanded buffer empty.
A valid original can also recover from oversized or invalid manually
typed editing content; an invalid/oversized original is refused.
An unchanged restore does not create an undo step or clear redo.
The actual prompt and parked draft remain unchanged until Apply;
the existing stale-revision check still applies. Nothing is sent.

Use the **Replace** field with the existing Find query to replace the
currently highlighted match or all non-overlapping matches in the expanded
draft. Both actions are literal and case-insensitive, and an empty
replacement deletes the matched text. Replace all uses the current draft
snapshot only (new replacement text is not searched again). Each successful
action is one native Undo/Redo step and leaves the current/parked prompt
unchanged until Apply. The query and replacement are each limited to
4 KiB UTF-8, the resulting draft must fit the existing 1 MiB budget, and
Replace all rejects more than 1024 matches instead of partially editing.
Invalid, missing or excessive matches leave the text and caret unchanged.

**Draft → Edit parked draft in expanded composer...** opens an existing
parked prompt for independent editing with the same local Find/Replace,
Undo and line-navigation tools. The window title and Apply button name the
parked target. Apply changes only the parked snapshot, even if the current
composer has changed since opening it. A changed, discarded, swapped or
re-created parked slot is refused using its independent revision, including
a replacement with identical text. Empty text is refused: use the explicit
Discard parked prompt command to remove the slot. Apply also checks the
existing byte limit and native entry representation before storing the
result, so subsequent Restore can recover the exact text. Unchanged Apply
preserves the original parked caret and selection; Discard edits does not
change either actual draft. Only one expanded editor can be open at a
time; requesting the other scope never silently replaces temporary work.

### Explicit draft file interchange

Both expanded editor scopes offer **Insert text file...** and
**Save draft copy...**. Insertion reads only the selected regular file,
accepts NUL-free UTF-8 (including supplementary Unicode) and preserves
line endings and a UTF-8 BOM literally. It replaces the selected range
or inserts at the caret as one native Undo/Redo step; the Tk sentinel
newline is not counted. Empty, malformed or oversized files and edits
exceeding the existing 1 MiB prompt budget are refused without changing
the buffer. A changed buffer, caret/selection or closed/reopened editor
during the file chooser also refuses insertion. Save captures the exact
local buffer before the chooser, writes a new UTF-8 file only, and never
overwrites an existing file. Cancellation does nothing. Neither action
automatically opens or saves anything, applies the current/parked draft,
or sends a request. Imported text is still temporary until separate Apply.

### Terminal multiline draft

The native `agent … --interactive` CLI also provides the seven in-memory
commands below (begin, end, abort, show, info, send, discard). It preserves
input bytes after the existing terminal CRLF normalization, joins with LF,
and displays non-printable/non-ASCII bytes using `\xNN` escapes. The
1 MiB capture bound is separate from the history budget: a full-size
staged prompt may be refused by history preflight without a network request.
Invalid capture drains until an explicit delimiter. A failed send retains
the draft; successful provider completion clears it. Native staging does
not provide draft file load/save and never persists a draft automatically.

The Tcl terminal also supports a session-only staged prompt. Enter
`/draft-begin`, type literal lines, then `/draft-end` to stage the
buffer without sending it. Lines are joined with LF; an ending blank line
preserves a trailing LF. Only `/draft-end` and `/draft-abort` are capture
delimiters, so commands such as `/help` or `/quit` are literal input inside
the capture. Prefix either delimiter with another slash to include it
literally (for example `//draft-end`). Abort or EOF discards an unfinished
capture. Invalid or oversized captures are drained through an explicit
delimiter and never interpreted as ordinary requests.

Use `/draft-show` to see the sanitized local text, `/draft-info` to see
logical lines and UTF-8 bytes, and `/draft-discard` to remove it. Only
`/draft-send` sends the staged prompt as an ordinary independent request,
even when the entire prompt happens to match a local command. Successful
Send clears the staged text; a failed request retains it for explicit retry.
Ordinary prompts remain independent of staged text. The existing 1 MiB
UTF-8 budget applies, NUL is rejected, and a staged send refuses a terminal
encoding that would transcode the requested bytes (use a UTF-8 locale);
local staging commands do not change request counters. A new capture or
load cannot overwrite an existing staged prompt.

`/draft-load PATH` stages a selected regular NUL-free UTF-8 text file
without sending, preserving BOM and line endings exactly. `/draft-save PATH`
writes a new UTF-8 file only; it refuses an existing path and does not
clear the draft. Paths containing spaces are taken literally after the
command separator. These are explicit local file operations, not automatic
persistence: unsent draft text is discarded on exit.

Use `/draft-find LITERAL` to show at most 100 matching lines of the staged
draft, with terminal control characters sanitized. `/draft-replace-all QUERY
REPLACEMENT` accepts exactly two literal Tcl-list elements, for example
`/draft-replace-all {old text} {new text}`; use `{}` as the replacement to
remove matches. Matching is case-sensitive and non-overlapping. Neither
command evaluates the text or sends a request. Replacement preflights the
1 MiB UTF-8 draft limit, 4096-byte arguments and 1024 matches. A rejected
replacement retains the original; use `/draft-discard` to empty it explicitly.
Use /draft-replace-line LINE TEXT to replace one existing numbered line
(e.g. /draft-replace-line 2 {new text}). The two Tcl-list elements
are literal, with positive decimal line numbers (as in /draft-find).
Use {} for an empty line; LF/CRLF and the leading BOM remain unchanged.
The replacement is limited to 4096 UTF-8 bytes and must contain no line
break or NUL. The final LF does not create another editable line.
Use `/draft-insert-line LINE TEXT` to insert before an existing line,
`/draft-delete-line LINE` to remove that line (with its separator), and
`/draft-append-line TEXT` to append a nonempty line. Insertion uses the
selected line separator, or the nearest preceding one for an unterminated
line; append preserves whether the draft ended in LF and uses its last
separator (LF if absent). The leading BOM and all unaffected text remain
unchanged. Deleting the entire draft or leaving only its BOM is refused;
use `/draft-discard` instead. All edits are local and obey the same limits.
`/draft-delete-lines FIRST LAST` removes an inclusive range of existing
rows. `/draft-move-lines FIRST LAST BEFORE` moves the range before the
specified original row; one past the last existing row means EOF. A
position inside or immediately after the range is a no-op. Movement
keeps the byte count, BOM, LF/CRLF counts and final-newline state; for
an unterminated EOF it relocates the boundary separator, and refuses
ambiguous empty final rows or bare-CR boundaries instead of normalizing
content. All successful range edits are single undo steps. Deletion of
the entire draft is refused, as above. `/draft-copy-lines FIRST LAST BEFORE`
duplicates the original range at that original boundary, including within
the source range, without removing source rows. It retains source LF/CRLF
and BOM, preserves the final-newline state, refuses ambiguous boundaries
and over-limit results, and is one undo step. No command sends a request.
For read-only extraction, `/draft-show-lines FIRST LAST` displays the
selected existing rows with an exact external UTF-8 byte count. The
terminal display sanitizes control characters and adds a display-only
final newline when needed. `/draft-save-lines FIRST LAST PATH` writes
exact original bytes (the leading BOM only when row 1 is included; LF,
CRLF and unterminated EOF preserved) to an exclusively created new file.
Arguments are literal Tcl list elements, so quote a path with spaces as
one element. Neither command changes the draft, its undo/redo history or
request count; invalid/oversized data and out-of-range rows are refused.
`/draft-replace-in-lines FIRST LAST QUERY REPLACEMENT` applies literal
case-sensitive matching within each selected original row, with the same
separator and BOM preservation, ambiguity refusal, 1024-match and UTF-8
byte limits as the expanded editor's exact range replacement. Query and
replacement must not contain CR, LF or NUL; an empty replacement deletes
matches. Arguments are literal Tcl list elements (e.g. `{}` for an empty
replacement), never evaluated. One successful operation takes one undo
step and does not send anything.
`/draft-order-lines FIRST LAST ascending|descending|reverse` uses the
same exact row-content ordering, separator positions, validation and
16,384-row limit as the expanded editor. Arguments are literal Tcl list
elements and are never evaluated. One changed arrangement is one local
undo step, while a refusal or no-op preserves history. Nothing sends.
`/draft-indent-lines FIRST LAST WIDTH` and
`/draft-unindent-lines FIRST LAST WIDTH` perform the same exact-space
operations (WIDTH 1–16) locally. Successful changes take one undo step;
no-op and invalid arguments preserve redo history. No request is sent.
`/draft-trim-lines FIRST LAST` performs the same local trailing-space/tab
cleanup on selected rows with exact boundary and undo semantics.
`/draft-tab-lines FIRST LAST spaces|tabs WIDTH` (1–16) converts only
the leading ASCII indentation on selected rows, measuring tabs at the
next tab stop. In the expanded editor, use **Leading tabs to spaces**
or **Leading spaces to tabs** with the Width control. The latter uses
the maximum number of full tabs followed by residual spaces. Interior
tabs, BOM, LF/CRLF, and EOF boundaries are unchanged. The 16,384-row
and prompt byte limits apply; each change is one local undo step.
No-op or refusal preserves history, and nothing sends.
`/draft-affix-lines FIRST LAST add-prefix|remove-prefix|add-suffix|remove-suffix TEXT`
adds or removes one exact literal affix on each selected logical row.
Use the expanded editor's affix operation selector, text field and
**Apply affix** button for the same operation. Removal only affects rows
that match exactly at the chosen edge; no regex or evaluation occurs.
For example, `/draft-affix-lines 1 3 add-prefix {> }` quotes three rows.
TEXT must be nonempty, at most 4096 UTF-8 bytes, and contain no CR, LF or
NUL. BOM, original separators, untouched rows and EOF shape are preserved;
ambiguous boundaries are refused. The 16,384-row and prompt byte limits
apply. One successful operation takes one undo step; refusal and no-op
preserve history. Nothing sends.
`/draft-reshape-lines FIRST LAST join|split-lf|split-crlf DELIMITER`
joins selected logical rows using a literal delimiter or splits each
selected row at each non-overlapping literal occurrence. For a join,
the last selected row's exact terminator is retained and other
selected separators are replaced by the delimiter (which may be empty).
Split requires a nonempty delimiter; inserted line endings use the
explicit LF/CRLF mode while all original terminators remain unchanged.
Use the expanded editor's **Join / split** control for the same
operations. For example, `/draft-reshape-lines 1 3 join {, }` joins three
rows using comma-space. Delimiters are literal, at most 4096 UTF-8 bytes,
and may not contain CR, LF or NUL. Original BOM, outside rows, final EOF
shape and the 16,384 selected/result-row and byte limits are preserved;
ambiguous boundaries are refused. Each changed operation is one undo
step; no-op/refusal preserves history. Nothing sends.
`/draft-filter-lines FIRST LAST keep|drop|unique|nonblank TEXT`
filters selected logical rows; `/draft-filter-preview` with the same
arguments reports how many would be removed without editing. In the
expanded editor choose a filter mode and literal, then select **Preview
filter** or explicitly **Apply filter**. Keep/drop match a case-sensitive
literal anywhere in the row; unique keeps the first occurrence of each
exact row body within the selection; nonblank removes only empty and
ASCII space/tab-only rows. Use `{}` (or an empty GUI input) with unique
and nonblank. TEXT for keep/drop must be nonempty, at most 4096 UTF-8 bytes
and contain no CR, LF or NUL. Each retained row keeps its original exact
terminator; deleting a final unterminated row leaves the previous retained
terminator, as with ordinary row deletion. The original BOM and outside
rows are preserved. Removing the entire draft, exposing a new leading
BOM, and selecting more than 16,384 rows are refused. Apply is one undo
step; preview, refusal and no-op preserve undo/redo and never send.
`/draft-changes` gives the same read-only comparison against the original
staged text (from capture or file load), not just the preceding edit. Undo
and redo affect the reported changes but do not reset this baseline. A
discard or successful explicit send clears it; a new draft sets its own
baseline. No text is changed, displayed or sent by the review itself.
`/draft-restore` explicitly restores the exact original staged text (from
capture or load), regardless of the number of intervening edits. It
creates one local undo step if the text changed; a no-op preserves history.
A failed send retains this baseline, while discard or a successful
explicit send clears it. This command never sends anything.
`/draft-undo` restores the exact text before the last successful edit,
and `/draft-redo` restores the replaced text. Repeat either command to
traverse the available edits. Each direction retains up to 32 exact
snapshots and 4 MiB of UTF-8 text, dropping the oldest whole snapshots
when necessary; the independently retained original remains available
through `/draft-restore`. A new successful edit clears redo. No-op or
refused edits and a failed send retain history. Discard, a new staged
draft, or successful send clears history. History is session-local and
never sends a request. Unknown `/draft-*` commands are refused locally,
never sent.

At its original development checkpoint, the failed-prompt recovery
candidate was locally qualified against the relocated libai #99 SDK (commit
`13c9603881bc8a38f4ff8dec6aec9caa6b44363acc05dc2d244f08b784eff4d3`,
tree `7796f4ec70cfcdc3a0c3bf42d41f0c6c23b4cde29f85b0897964ce19e1a42025`).
GNU/BSD native headless integration and staged install passed; the five
new GUI recovery scenarios passed with a headless widget model using
the real Tcl callbacks, including a real local child exit failure. Actual
Tk qualification was pending at that historical checkpoint; the later
stable snapshot passed the complete Tk suite listed above. This feature did not
consume the new libai cache-detail interface.

For token-usage-enabled native interactive builds with the detailed
libai API, set `AGENT_CACHE_DETAILS=1` to include provider-reported cache
measurements in `/usage`. Omit it or use `0` for exactly the legacy request
and diagnostics path. An unsupported build or a noninteractive invocation
rejects this explicit option locally, before a request. Cached input is a
subset of total input, not additional usage; uncached is shown only when
both measured counts are consistent. A reported zero is shown as zero,
unknown stays unavailable, and configured context budgets still use total
input. No extra HTTP request or fallback is made. A failed completion
retains the preceding successful measurement; a successful completion
with absent metrics replaces it. Existing history mutations, archive load,
model selection and changed/unreported runtime observations invalidate the
last measurement. Cache metrics and this option are not stored in archives.
The libai #102 dependency introduced atomic detailed results
after successful completion while preserving the original ABI.

With libai #101 or newer, the opt-in display additionally reports process
lifetime successful detailed completions and the measured cached-token sum,
with measured-completion coverage. The uncached sum uses only completions
where both input and cached input were measured together; independent totals
are never subtracted. These are measured sums, not estimates of complete
usage. Failure, history changes, clearing and loading archives do not undo
past successful accounting; restarting the process resets it. The summary
is not archived, does not alter budgets, and is omitted for older SDKs.

With the libai #102 report helper the same opt-in view additionally
shows the exact paired cached/input fraction as token counts, alongside
the number of completions where both observations were available. Missing
observations are excluded, not estimated; a measured zero denominator
is explicitly unavailable rather than a percentage. Older compatible
SDKs retain the measured-sum display.

### Coordinated native qualification

The historical CI checkpoint used libai #105, exact qualified checkout
`3e75ef5b504db1c3ae2bdf722847e05bc4080414d702385e742690077054cbbf`,
tree `1a1efce954fddacd8cc17aa4d45a75b8bce002695f8c177c93cf689efdd151a9`.
Libai Native Make #156 (GNU/BSD) and C17 #262 completed all three
jobs. The installed archive and public headers are usable without
changing existing Agent API behavior. The local GNU and BSD make suites
each passed all 101 Tcl text cases, native C and loopback checks, and
installed frontend checks against the relocated #105 package. At that
checkpoint, actual Tk and native FreeBSD qualification were separate.

An explicitly selected push to `tests/agent-linux-native-*` runs the
native GNU/BSD make and C17 Linux lanes without allocating a FreeBSD VM.
This is Linux-only evidence, not a successful FreeBSD qualification.
All regular non-draft branches, ready PRs, and manual runs retain the
FreeBSD lane with minimum FreeBSD 15.2-RELEASE. The dedicated scope
allows Linux regressions to be checked without repeating an unavailable
VM download.

Native range-export qualification: the first hosted test exposed queued
Tk modification feedback clearing the successful save status when the
chooser allowed a local edit. The editor now consumes the pending
modification before reporting the result. The saved validated snapshot,
exclusive file creation and original draft behavior are unchanged.

With libai #107, token-enabled builds use the combined response period for
the existing `/output-total` and opt-in cache summary in `/usage`.
Successful completed text and measured token/cache coverage are recorded
together, so a failed finish, invalid accounting or overflow cannot advance
only one report. Unknown provider measurements remain unknown. No new
provider request, command, archive data or dependency is required; the
previous accounting paths remain available for older SDKs and token-off
builds.

### Stage a retained transcript excerpt for review

In the terminal, `/transcript-stage-lines FIRST LAST` stages the exact
selected retained rows (including their original line endings) as a local
draft. An existing staged draft is never replaced. Use `/draft-show` to
review or `/draft-discard` to remove it. Only a separate `/draft-send`
transmits the reviewed draft.

In the GUI, select transcript text and choose **Stage selection as prompt...**
from Transcript actions. The composer must be empty, no request may be
active, and the expanded draft editor must be closed. The selected text
is preserved exactly or staging is refused. Review or edit it locally;
Send is separate. Neither command executes transcript text, reads other
files, or sends the whole transcript automatically.

### Insert a text file into an existing local draft

Use `/draft-insert-file BEFORE PATH` in the terminal to insert an explicitly
selected regular, NUL-free UTF-8 text file at an original draft row
boundary (one past the last real row means EOF). For example,
`/draft-insert-file 2 {notes with spaces.txt}`. A leading BOM of the
existing draft stays at the beginning. All inserted bytes are preserved;
no line ending is added, so an unterminated excerpt joins the following
text. File paths are literal Tcl list elements, never evaluated. Empty,
invalid, oversized or unavailable files and invalid row numbers leave
the draft and undo/redo history unchanged. Successful insertion is one
undo step; the original draft remains available through `/draft-restore`.
The combined draft stays within the 1 MiB UTF-8 budget. Review with
`/draft-show` and explicitly use `/draft-send` only when ready.
The GUI's existing **Insert UTF-8 text file** action provides the same
local insertion at the caret or selected range in the expanded draft editor.

[Optional defensive qualification](doc/defensive-qualification.md) records stack usage and instrumented ordinary native tests separately from the normal CI matrix.

The local history search keeps its exact 4,096-byte literal query limit and
linear matching algorithm. Its bounded prefix workspace now stores values
as 16-bit integers, with a compile-time limit check, instead of machine-sized
indices. No heap allocation, new provider call or change to matching semantics
is introduced. The existing byte-oriented oracle and repeated full-length
literal checks cover both roles.

For expanded native OS coverage and the opt-in matrix, see [platform qualification](doc/platform-qualification.md).
