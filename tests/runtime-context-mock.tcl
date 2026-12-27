# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc != 2 || [lindex $argv 1] ni {on off}} {error "usage: runtime-context-mock.tcl PATH on|off"}
lassign $argv exe mode
set exe [file normalize $exe]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL} {
    unset -nocomplain ::env($key)
}
proc mockRun {provider input} {
    global exe
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/api/chat test:current --interactive << $input 2>@ $fd]
        flush $fd; seek $fd 0
        return [list $reply [read $fd]]
    } finally {close $fd; file delete -- $diagnostic}
}
proc require {condition label} {
    if {![uplevel 1 [list expr $condition]]} {error "Runtime context fixture: $label"}
}
lassign [mockRun ollama "/context\n/context-refresh\n/context-refresh extra\n/quit\n"] reply report
require {$reply eq "" && [string first {Runtime context refresh unavailable} $report]>=0 &&
    [string first {Usage: /context-refresh} $report]>=0 &&
    [string first {Runtime fixture} $report]<0} {unconfigured and malformed refresh must be local}
set ::env(AGENT_OLLAMA_PS_URL) http://127.0.0.1:1/api/ps
lassign [mockRun llama "/provider\n/context-refresh\n/context\n/quit\n"] reply report
require {$reply eq "" && [string first {Runtime context refresh unavailable} $report]>=0 &&
    [string first {Runtime fixture} $report]<0} {llama does not dispatch Ollama query}
lassign [mockRun ollama "/provider\n/context\n/help context-refresh\n/quit\n"] reply report
require {$reply eq "" && [string first {Runtime context endpoint: configured (not verified)} $report]>=0 &&
    [string first $::env(AGENT_OLLAMA_PS_URL) $report]<0 && [string first {Runtime fixture} $report]<0} {configuration is not discovery}
if {[string first {Ollama runtime observation: AGENT_OLLAMA_PS_URL} [exec -- $exe --help]] < 0} {
    lassign [mockRun ollama "/context-refresh\n/quit\n"] reply report
    require {$reply eq "" && [string first {requires a newer libai build} $report]>=0 &&
        [string first {Runtime fixture} $report]<0} {legacy compatibility}
    puts "PASS: local runtime query unavailable with older libai ($mode)"
    exit 0
}
set ::env(AGENT_OLLAMA_NUM_CTX) 32768
set input "/context-refresh\nhi\n/context-refresh\n/usage\n/context-refresh\n/usage\n/context-refresh\n/usage\nhi\n/context-refresh\n/usage\nhi\n/context-refresh\n/usage\n/context-refresh\n/context-refresh\n/context\n/clear\n/context\n/usage\n/status\n/quit\n"
lassign [mockRun ollama $input] reply report
require {$reply eq "ok\nok\nok\n"} {only explicit ordinary requests produce stdout}
require {[regexp -all {Runtime fixture GET [0-9]+} $report]==8 &&
    [regexp -all {Runtime fixture CHAT} $report]==3} {exact explicit dispatch count}
require {[regexp -all {previous observation retained} $report]==2 &&
    [regexp -all {Runtime context capacity: 32768 tokens} $report]==2 &&
    [regexp -all {Runtime context capacity: 16384 tokens} $report]==2 &&
    [regexp -all {Requested runtime limit 32768: matches last observation} $report]==2 &&
    [regexp -all {Requested runtime limit 32768: differs from last observation} $report]==2 &&
    [regexp -all {model loaded; context length not reported} $report]==2 &&
    [regexp -all {selected model not loaded} $report]==1} {observation states and failures}
require {[string first {Runtime context capacity: unknown (requested limit not verified)} [string range $report [string last {History storage:} $report] end]]>=0 &&
    [string first {Session exit status so far: 0 (clean)} $report]>=0} {clear resets observation; diagnostics not chat errors}
if {$mode eq "on"} {
    require {[regexp -all {Last input tokens: 64} $report]==2 &&
        [regexp -all {Token usage unavailable} $report]==4} {same positive observation and failure preserve usage; unknown and clear invalidate it}
} else {
    require {[regexp -all {Token usage support not compiled in} $report]==6} {token off mode still supports observation}
}
puts "PASS: exact mocked runtime query/usage lifecycle ($mode), no network"
