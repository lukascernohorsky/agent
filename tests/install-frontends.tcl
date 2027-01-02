# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
# Validate staged frontend files and exercise installed scripts locally.
if {[llength $argv] != 1} {error "Usage: tclsh install-frontends.tcl PREFIX"}
set prefix [file normalize [lindex $argv 0]]
set root [file dirname [file dirname [file normalize [info script]]]]
set installed [file join $prefix share agent]
foreach key {AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED} {unset -nocomplain ::env($key)}
proc bytes {path} {
    set fd [open $path rb]
    try {return [read $fd]} finally {close $fd}
}
foreach name {agent.tcl terminal.tcl tui.tcl tui-keys.tcl gui.tcl text.tcl session.tcl appearance.tcl nativeui/cursor.tcl nativeui/appearance.tcl nativeui/pkgIndex.tcl nativeui/nativecursor.c nativeui/nativecursor.mk} {
    set path [file join $installed $name]
    if {![file isfile $path] || [bytes $path] ne [bytes [file join $root ui $name]]} {
        error "Missing or differing installed frontend: $name"
    }
}
# The optional binary is installed only when explicitly built. Validate it
# byte-for-byte when present in the source package.
set optional [file join $root ui nativeui nativecursor.so]
if {[file isfile $optional]} {
    set path [file join $installed nativeui nativecursor.so]
    if {![file isfile $path] || [bytes $path] ne [bytes $optional]} {
        error "Missing or differing installed optional native cursor module"
    }
}
foreach {name launch} {terminal tclsh gui wish} {
    set path [file join $installed $name.tcl]
    if {[exec -- [info nameofexecutable] $path --help] ne "Usage: $launch $name.tcl ?--session? AGENT PROVIDER URL MODEL"} {
        error "Installed frontend help differs: $name"
    }
    set rc [catch {exec -- [info nameofexecutable] $path 2>@1} result options]
    if {!$rc || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" ||
        [lindex [dict get $options -errorcode] 2] != 2} {
        error "Installed frontend invalid argument status differs: $name"
    }
}
# Installed mode dispatcher is headless for help and rejects TUI without
# a terminal, with no attempt to run the deliberately absent executable.
set dispatcher [file join $installed agent.tcl]
if {[exec -- [info nameofexecutable] $dispatcher --help] ne {Usage: tclsh agent.tcl --cli|--tui|--gui [--session] AGENT [PROVIDER URL MODEL]}} {
    error "Installed mode dispatcher help differs"
}
set rc [catch {exec -- [info nameofexecutable] $dispatcher --tui missing-agent ollama unused unused << "/quit\n" 2>@1} result options]
if {!$rc || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" ||
    [lindex [dict get $options -errorcode] 2]!=2 || [string first "TUI requires an attached ANSI terminal" $result]<0} {
    error "Installed redirected TUI should fail before dispatch"
}
# Exercise actual installed terminal and its sibling helper, with no live
# provider or executable. Only local commands are sent.
set terminal [file join $installed terminal.tcl]
set absent [file join $prefix share agent "missing-agent-[pid]"]
set output [exec -- [info nameofexecutable] $terminal $absent ollama unused unused << "/help\n/transcript-page\n/transcript-tail\n/transcript-find-context\n/status\n/quit\n"]
if {[string first {Local commands: /help, /status, /quit} $output] < 0 ||
    [string first {/transcript-prev, /transcript-next, /transcript-tail} $output] < 0 ||
    [regexp -all -- {No retained transcript} $output] != 2 ||
    [string first {Usage: /transcript-find-context LITERAL} $output] < 0 ||
    [string first {Session: 0 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0} {
    error "Installed terminal local commands differ"
}
# Exercise installed row ordering with an absent agent executable. Any
# unintended request would fail and change the session exit status.
set output [exec -- [info nameofexecutable] $terminal $absent ollama unused unused << "/draft-begin\nc\na\nb\n/draft-end\n/draft-order-lines 1 3 ascending\n/draft-show\n/draft-undo\n/draft-show\n/draft-redo\n/draft-show\n/status\n/quit\n"]
if {[regexp -all -- {Ordered 3 draft rows} $output] != 1 ||
    [regexp -all -- "a\nb\nc\n" $output] != 2 ||
    [regexp -all -- "c\na\nb\n" $output] != 1 ||
    [string first {Session: 0 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0} {
    error "Installed terminal local row ordering differs"
}
puts "PASS: installed terminal exact local row ordering, undo and redo"
set output [exec -- [info nameofexecutable] $terminal $absent ollama unused unused << "/draft-begin\noriginal\n/draft-end\n/draft-replace-line 1 changed\n/draft-restore\n/draft-show\n/draft-undo\n/draft-show\n/draft-redo\n/draft-show\n/status\n/quit\n"]
if {[regexp -all -- {Original draft restored; draft staged} $output] != 1 ||
    [regexp -all -- "> original\n" $output] != 2 ||
    [regexp -all -- "> changed\n" $output] != 1 ||
    [string first {Session: 0 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0} {
    error "Installed terminal local baseline restore differs"
}
puts "PASS: installed terminal exact baseline restore, undo and redo"
# Confirm multiple edits traverse both directions in the installed entry
# point. The absent executable makes accidental dispatch a hard failure.
set output [exec -- [info nameofexecutable] $terminal $absent ollama unused unused << "/draft-begin\noriginal\n/draft-end\n/draft-replace-line 1 middle\n/draft-replace-line 1 final\n/draft-undo\n/draft-show\n/draft-undo\n/draft-show\n/draft-redo\n/draft-show\n/draft-redo\n/draft-show\n/status\n/quit\n"]
if {[regexp -all -- {Draft replacement undone} $output] != 2 ||
    [regexp -all -- {Draft replacement redone} $output] != 2 ||
    [regexp -all -- "> middle\n" $output] != 2 ||
    [regexp -all -- "> original\n" $output] != 1 ||
    [regexp -all -- "> final\n" $output] != 1 ||
    [string first {Session: 0 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0} {
    error "Installed terminal local multilevel history differs"
}
puts "PASS: installed terminal multi-level local undo and redo"
# Reopen the installed script against an ordinary inert local echo fixture
# to confirm that its sibling helper serves populated pages as well.
set fd [file tempfile mock]
try {
    puts $fd {puts -nonewline "reply:[read stdin]"}
    close $fd
    set fd ""
    set output [exec -- [info nameofexecutable] $terminal [info nameofexecutable] $mock unused unused << "hello\n/transcript-page 2\n/transcript-bookmark\n/transcript-bookmarks\n/transcript-find-context reply:hello\n/transcript-bookmark-go 2\n/transcript-unbookmark 2\n/transcript-bookmarks\n/status\n/quit\n"]
    if {[string first "Lines 2-2 of 2\n2: Agent: reply:hello" $output] < 0 ||
        [string first {Bookmark 2 added at retained line 2} $output] < 0 ||
        [string first {Bookmark 2: retained line 2} $output] < 0 ||
        [string first "1:   You: hello\n2: * Agent: reply:hello" $output] < 0 ||
        [regexp -all -- {Lines 2-2 of 2} $output] != 2 ||
        [string first {Bookmark 2 removed} $output] < 0 ||
        [string first {No transcript bookmarks} $output] < 0 ||
        [string first {Session: 1 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0} {
        error "Installed terminal page differs"
    }
} finally {
    if {$fd ne ""} {close $fd}
    file delete -- $mock
}
# Installed terminal's staged multiline workflow must reach the native
# request path only at explicit Send, and clear the draft after success.
set fd [file tempfile mock]
try {
    puts $fd {puts -nonewline "reply:[read stdin]"}
    close $fd
    set fd ""
    set output [exec -- [info nameofexecutable] $terminal [info nameofexecutable] $mock unused unused << "/draft-begin\none\n/help\n/draft-end\n/draft-find one\n/draft-replace-all one two\n/draft-replace-line 2 {/help literal}\n/draft-insert-line 2 temporary\n/draft-delete-line 2\n/draft-append-line tail\n/draft-move-lines 3 3 1\n/draft-delete-lines 1 1\n/draft-undo\n/draft-redo\n/draft-unknown\n/status\n/draft-send\n/draft-show\n/draft-undo\n/status\n/quit\n"]
    if {[regexp -all -- {reply:} $output] != 1 ||
        [string first "reply:two\n/help literal" $output] < 0 ||
        [string first "1: one" $output] < 0 ||
        [string first {Replaced 1 literal matches; draft staged} $output] < 0 ||
        [string first {Replaced line 2; draft staged} $output] < 0 ||
        [regexp -all -- {Draft line edit staged} $output] != 3 ||
        [regexp -all -- {Draft range edit staged} $output] != 2 ||
        [string first {Draft replacement undone} $output] < 0 ||
        [string first {Draft replacement redone} $output] < 0 ||
        [string first {Unknown local draft command} $output] < 0 ||
        [string first {No draft replacement to undo} $output] < 0 ||
        [string first {No staged draft} $output] < 0 ||
        [string first {Session: 0 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0 ||
        [string first {Session: 1 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0} {
        error "Installed terminal multiline draft differs"
    }
} finally {
    if {$fd ne ""} {close $fd}
    file delete -- $mock
}
# The installed native binary exposes the catalog commands but makes no
# requests without an explicitly configured endpoint. Do not rely on a
# caller's environment to keep this preflight local.
set exeext [expr {$::tcl_platform(platform) eq "windows" ? ".exe" : ""}]
set agent [file join $prefix bin agent$exeext]
if {[file executable $agent] && [string first {Model catalog: AGENT_MODELS_URL} [exec -- $agent --help]]>=0} {
    foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $agent ollama http://127.0.0.1:1/no-chat initial --interactive << "/models\n/models-refresh\n/model 1\n/provider\n/quit\n" 2>@ $fd]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$reply ne {} || [string first {Model catalog unavailable} $report]<0 || [string first {Model catalog refresh unavailable} $report]<0 || [string first {Model: initial} $report]<0} {error "Installed native local catalog behavior differs"}
    } finally {close $fd; file delete -- $diagnostic}
    puts "PASS: installed native model catalog commands remain local without endpoint"
}
if {[file executable $agent] && [string first {Ollama model info: AGENT_MODEL_INFO_URL} [exec -- $agent --help]]>=0} {
    foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $agent ollama http://127.0.0.1:1/no-chat initial --interactive << "/model-info\n/context\n/provider\n/quit\n" 2>@ $fd]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$reply ne {} || [string first {Model info unavailable} $report]<0 || [string first {Architecture model context maximum: unknown} $report]<0 || [string first {Model info endpoint: not configured} $report]<0} {error "Installed native local model info behavior differs"}
    } finally {close $fd; file delete -- $diagnostic}
    puts "PASS: installed native model info remains local without endpoint"
}
if {[file executable $agent]} {
    foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
    set fd [file tempfile archive]
    close $fd;file delete -- $archive
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $agent ollama http://127.0.0.1:1/no-chat initial --interactive << "/history-save $archive\n/history-load $archive\n/history\n/quit\n" 2>@ $fd]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$reply ne {} || [string first {History saved: 0 complete turns, 0 bytes} $report]<0 || [string first {History loaded: 0 complete turns, 0 bytes} $report]<0} {error "Installed native local archive behavior differs"}
    } finally {close $fd; file delete -- $diagnostic $archive}
    puts "PASS: installed native history archive save/load remain local"
}
if {[file executable $agent]} {
    foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $agent ollama http://127.0.0.1:1/no-chat initial --interactive << "/history-find needle\n/history-turn 1\n/history-remove-preview 1\n/history-remove 1\n/status\n/quit\n" 2>@ $fd]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$reply ne {} || [string first {History find: 0 matching complete turns} $report]<0 || [regexp -all {History turn unavailable} $report]!=3 || [string first {Session exit status so far: 0 (clean)} $report]<0} {error "Installed native local turn controls differ"}
    } finally {close $fd;file delete -- $diagnostic}
    puts "PASS: installed native history turn controls remain local"
}
if {[file executable $agent] && [string first {Sampling options (explicit integers;} [exec -- $agent --help]]>=0} {
    foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
    set ::env(AGENT_TEMPERATURE_MILLI) 0
    set ::env(AGENT_TOP_P_MILLI) 875
    foreach provider {ollama llama} {
        set fd [file tempfile diagnostic]
        try {
            set reply [exec -keepnewline -- $agent $provider http://127.0.0.1:1/no-chat initial --interactive << "/provider\n/quit\n" 2>@ $fd]
            flush $fd;seek $fd 0;set report [read $fd]
            if {$reply ne {} || [string first {Requested temperature: 0.000 (not verified)} $report]<0 || [string first {Requested top_p: 0.875 (not verified)} $report]<0 || [string first {Requested top_k: server default} $report]<0} {error "Installed native sampling diagnostics differ"}
        } finally {close $fd;file delete -- $diagnostic}
    }
    unset ::env(AGENT_TEMPERATURE_MILLI) ::env(AGENT_TOP_P_MILLI)
    puts "PASS: installed native sampling diagnostics are explicitly configured and local"
}
if {[file executable $agent]} {
    foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED} {unset -nocomplain ::env($key)}
    set ::env(no_proxy) 127.0.0.1
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $agent ollama http://127.0.0.1:1/no-chat initial --interactive << "/draft-begin\none\n/help\n/draft-end\n/draft-info\n/draft-show\n/draft-discard\n/quit\n" 2>@ $fd]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$reply ne {} || [string first {Lines: 2; bytes: 9} $report]<0 || [string first {Draft (escaped bytes): one\x0A/help} $report]<0 || [string first {Staged draft discarded} $report]<0} {error "Installed native draft controls differ"}
    } finally {close $fd; file delete -- $diagnostic}
    puts "PASS: installed native multiline draft controls remain local"
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $agent ollama http://127.0.0.1:1/no-chat initial --interactive << "/help output\n/output\n/output extra\n/help output-total\n/output-total\n/output-total extra\n/quit\n" 2>@ $fd]
        flush $fd; seek $fd 0; set report [read $fd]
        if {$reply ne {} || [string first {/output: show measured visible reply} $report]<0 ||
            [string first {Visible output: unavailable} $report]<0 || [string first {Usage: /output} $report]<0} {
            error "Installed native visible output query differs"
        }
        if {[string first {/output-total: show cumulative completed reply} $report]<0 ||
            [string first {Usage: /output-total} $report]<0 ||
            ([string first {Process visible output: 0 completed replies; 0 bytes; 0 logical lines; 0 LF breaks} $report]<0 &&
             [string first {Process visible output: unavailable (requires newer libai text-output support)} $report]<0)} {
            error "Installed native cumulative output query differs"
        }
    } finally {close $fd; file delete -- $diagnostic}
    puts "PASS: installed native visible output and cumulative query remain local"
}
puts "PASS: installed frontend files, headless help, invalid argv and local terminal commands"
