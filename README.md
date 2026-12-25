# agent

A01 / A03. Standalone C17 request core and one-shot CLI. Independent of IDE,
Tk and display servers. Requires a sibling libai checkout for the CLI.
Tested locally with lukascernohorsky/libai at
3a2cb7bb8d0e7492e61cc528f5c42ff8d8691aa308c16686e565ca41b11fb8c6. Both repositories are private.

Build libai first. With C17, make, pkg-config and libcurl installed, run

    (cd ../libai && make)
    make
    make check
    make integration
    ./build/agent --help
    printf '%s' 'Ahoj' | ./build/agent ollama http://127.0.0.1:11434/api/chat aoo-agent-debug
    printf '%s' 'Hello' | ./build/agent llama http://127.0.0.1:8080/v1/chat/completions local-model

Use LIBAI=/path/to/libai for a different checkout. On FreeBSD use
TCLSH=tclsh8.6 for integration tests. Only tests need Tcl.
The CLI reads a single prompt until EOF, sends it to the explicit endpoint
and writes the reply bytes to stdout. Only use trusted endpoints. HTTP
is plaintext. The core limits each buffer to 1 MiB and discards failed
responses. No implicit workspace reads, shell access, persistent history,
automatic fallback or autonomous tools. The output is raw model data.

CI runs make check against an injected backend without cross-repo credentials.
make integration builds the CLI and tests both protocols on loopback.
Linux local checks passed. Live model, BSD and Windows verification pending.

The optional final argument `--interactive` enables line-oriented input.
Complete user/assistant turns are kept in memory during the session.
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
change requests. With known token usage, `/context` shows remaining input
budget computed from the last measured input and configured diagnostics,
not verified runtime capacity or the size of the next request.
`/provider` reports requested values, not verified model
limits. Older libai builds or other providers reject these Ollama-specific
options instead of silently ignoring them.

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

Next steps are A05 TUI, A06 optional Tk GUI,
A07–A08 context and sessions, A09–A11 permissions and reviewed tools,
A12–A15 VCS, MCP, ACP and optional IDE integration, A16–A20 remote
sessions, service mode, delegation, adapters and packaging.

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

The Tk GUI accepts `/help` and `/status` in the prompt field without starting
a provider request. Status reports cumulative completed, failed and rejected
counts, retained even when the visible transcript is cleared. The
**Wrap transcript** option is on by default; turn it off to inspect long
code or output lines using the horizontal scrollbar. This changes only
presentation, not the transcript or pending prompt. **Follow new output**
is also on by default. Turn it off to read earlier transcript lines while
new output is appended; re-enable it to return to the newest output.
The existing transcript retention limit remains in effect. Use the search
field and **Find next** (or Return in the search field) to highlight the
next case-insensitive literal match, or **Find previous** (Shift+Return) to
search backwards. Both directions wrap around the transcript. Search does
not send a request or edit the transcript. **Save transcript...** opens
a local file chooser and writes the currently retained visible transcript as
UTF-8 text with LF line endings, even while a request is running. It excludes
unsent prompts and the text widget's implicit final newline. Canceling the
dialog leaves the transcript unchanged.

The Tcl frontends also support headless usage help: `tclsh ui/terminal.tcl --help` and `tclsh ui/gui.tcl --help`. Help exits with status 0; an incorrect argument count exits with status 2 before loading Tk.
