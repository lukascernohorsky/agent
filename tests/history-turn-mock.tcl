# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=2} {error "usage: history-turn-mock.tcl PATH_TO_AGENT on|off"}
lassign $argv exe mode
set exe [file normalize $exe]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
proc invoke {provider input} {
    global exe
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/no-chat abc --interactive << $input 2>@ $fd]
        flush $fd;seek $fd 0;return [list $reply [read $fd]]
    } finally {close $fd;file delete -- $diagnostic}
}
proc expect {value description} {if {![uplevel 1 [list expr $value]]} {error $description}}
foreach provider {ollama llama} {
    set long [string repeat x 4097]
    set input "/history-find needle\n/history-turn 1\n/history-remove 1\n/history-find\n/history-find $long\n/history-remove-preview 0\n/history-remove 999999999999999999\nfirst needle\nremove secret\nthird\n/history-find needle\n/history-find NEEDLE\n/history-find  needle\n/history-find secret\n/history-turn 01\n/history-turn 4\n/history-remove-preview 02\n/history\n/usage\n/history-remove 2\n/history\n/history-find secret\n/history-turn 2\n/usage\nlast\n/history\n/status\n/quit\n"
    lassign [invoke $provider $input] reply report
    expect {$reply eq "a\x00b\x1bneedle\nneedle remove\nomega\ndone\n" && [regexp -all {Turn fixture CHAT } $report]==4} {Local history actions made unexpected requests or altered visible response}
    expect {[string first {Turn 1: user and assistant} $report]>=0 && [string first {Turn 2: assistant} $report]>=0 && [string first {Turn 2: user} $report]>=0 && [regexp -all {History find: 0 matching complete turns} $report]>=3 && [string first {History find: 2 matching complete turns} $report]>=0} {Literal search roles/spacing/case incorrect}
    expect {[string first {User (12 bytes): first needle} $report]>=0 && [string first {Assistant (10 bytes): a\x00b\x1Bneedle} $report]>=0 && [string first "\x1b" $report]<0 && [string first "\x00" $report]<0} {Inspection output not safely escaped}
    expect {[string first {History remove preview: turn 2, 26 bytes; 2 turns and 32 bytes would remain (unchanged)} $report]>=0 && [string first {History: 3 turns, 58 bytes} $report]>=0 && [string first {History turn 2 removed; 2 turns, 32 bytes remain (turns renumbered)} $report]>=0 && [string first {History: 2 turns, 32 bytes} $report]>=0 && [string first {User (5 bytes): third} $report]>=0 && [string first {History: 3 turns, 40 bytes} $report]>=0} {Preview, indexed removal, renumber or resumed history incorrect}
    expect {[regexp -all {Usage: /history-find LITERAL} $report]==2 && [regexp -all {Specify a complete turn number} $report]==2 && [regexp -all {History turn unavailable} $report]==3 && [string first {Session exit status so far: 0 (clean)} $report]>=0} {Invalid local controls changed session status}
    if {$mode eq "on"} {expect {[string first {Last input tokens: 64} $report]>=0 && [string first {Token usage unavailable} $report]>=0} {Removal failed to invalidate usage or read-only actions changed it}}
    lassign [invoke $provider "incomplete\n/history-find z\n/history-remove-preview 1\n/history-remove 1\n/history\n/status\n/quit\n"] reply report
    expect {[string length $reply]==1048577 && [regexp -all {Turn fixture CHAT } $report]==1 && [string first {History incomplete; searching stored complete turns only} $report]>=0 && [string first {History state: incomplete} $report]>=0 && [string first {History: 0 turns, 0 bytes} $report]>=0} {Incomplete history was treated as complete}
    lassign [invoke $provider "first needle\nincomplete\n/history-find needle\n/history-turn 1\n/history-remove-preview 1\n/history-remove 1\n/history\n/status\n/quit\n"] reply report
    expect {[string length $reply]==1048588 && [regexp -all {Turn fixture CHAT } $report]==2 && [string first {History incomplete; inspecting stored complete turn only} $report]>=0 && [regexp -all {History incomplete; use /clear to reset} $report]==2 && [string first {History: 1 turns, 22 bytes} $report]>=0 && [string first {History turn 1 removed} $report]<0} {Incomplete history allowed removal of a stored pair}
}
puts "PASS: exact native history turn search, escaped inspection, preview and targeted removal for both providers ($mode), no network"
