# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: session-archive-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
set fd [file tempfile temp];close $fd;file delete -- $temp;file mkdir $temp
proc invoke {provider endpoint input} {
    global exe base
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $fd]
        flush $fd;seek $fd 0;return [list $reply [read $fd]]
    } finally {close $fd;file delete -- $diagnostic}
}
try {
    foreach {provider endpoint} {ollama /api/chat llama /v1/chat/completions} {
        set archive [file join $temp "$provider archive.ag"]
        lassign [invoke $provider $endpoint "hi\n/history-save $archive\n/quit\n"] reply report
        if {$reply ne "a\x00b\n" || [string first {History saved: 1 complete turns, 5 bytes} $report]<0} {error "Archive save failed for $provider"}
        lassign [invoke $provider $endpoint "/history-load $archive\n/history\n/quit\n"] reply report
        if {$reply ne {} || [string first {History loaded: 1 complete turns, 5 bytes} $report]<0} {error "Archive local-only load failed for $provider"}
        lassign [invoke $provider $endpoint "/history-load $archive\nagain\n/history\n/quit\n"] reply report
        if {$reply ne "second\n" || [string first {History: 2 turns, 16 bytes} $report]<0} {error "Archive resume failed for $provider"}
    }
} finally {file delete -force -- $temp}
puts "PASS: actual isolated HTTP resumed exact binary user/assistant pair for Ollama and llama; no implicit save/load request"
