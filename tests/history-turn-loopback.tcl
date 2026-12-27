# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: history-turn-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
foreach {provider endpoint} {ollama /api/chat llama /v1/chat/completions} {
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "first\nremove secret\nthird\n/history-find secret\n/history-remove-preview 2\n/history-remove 2\n/history-find secret\n/history-turn 2\nlast\n/history\n/status\n/quit\n" 2>@ $fd]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$reply ne "alpha\ndelete\nomega\ndone\n" || [string first {Turn 2: user} $report]<0 || [string first {History remove preview: turn 2, 19 bytes; 2 turns and 20 bytes would remain (unchanged)} $report]<0 || [string first {History turn 2 removed; 2 turns, 20 bytes remain} $report]<0 || [string first {History find: 0 matching complete turns} $report]<0 || [string first {User (5 bytes): third} $report]<0 || [string first {Assistant (5 bytes): omega} $report]<0 || [string first {History: 3 turns, 28 bytes} $report]<0 || [string first {Session exit status so far: 0 (clean)} $report]<0} {error "Unexpected turn history behavior for $provider"}
    } finally {close $fd;file delete -- $diagnostic}
}
puts "PASS: actual isolated HTTP next chat omits exact removed middle turn for Ollama and llama; no local action requests"
