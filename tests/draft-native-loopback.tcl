# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: draft-native-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED} {unset -nocomplain ::env($key)}
foreach {provider endpoint} {ollama /api/chat llama /v1/chat/completions} {
    set fd [file tempfile diagnostic]
    try {
        # The first explicit send fails; only explicit retry sends again.
        # Ordinary chat does not consume an unrelated staged draft.
        set input "/draft-begin\n/help\n//draft-end\n///draft-abort\n\n/draft-end\n/draft-show\n/draft-send extra\n/draft-send\n/draft-info\n/draft-send\n/draft-info\n/draft-begin\nunsent\n/draft-end\nordinary\n/draft-info\n/draft-discard\n/history\n/status\n/quit\n"
        set failed [catch {exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $fd} reply opts]
        flush $fd;seek $fd 0;set report [read $fd]
        if {!$failed || [lindex [dict get $opts -errorcode] 0] ne "CHILDSTATUS" || [lindex [dict get $opts -errorcode] 2]!=1 || ![string match "alpha\ndone\n*" $reply] || [string first {Staged draft retained} $report]<0 || [string first {Lines: 4; bytes: 31} $report]<0 || [string first {No staged draft} $report]<0 || [string first {Lines: 1; bytes: 6} $report]<0 || [string first {Session exit status so far: 1 (request failed)} $report]<0} {error "Unexpected native draft lifecycle for $provider: $report"}
    } finally {close $fd;file delete -- $diagnostic}
    # Exact raw bytes from the frontend must reach the noninteractive
    # native agent without Windows CRT newline or EOF translation.
    set raw [file tempfile]
    try {
        fconfigure $raw -translation binary
        puts -nonewline $raw [encoding convertto utf-8 "\ufeff\u010d\r\n"]
        flush $raw; seek $raw 0
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc <@ $raw]
        if {$reply ne "wire"} {error "Noninteractive UTF-8/CRLF wire changed for $provider"}
    } finally {close $raw}
}
puts "PASS: actual isolated HTTP staged prompt failure/retry, exact payload, retained history, ordinary send independence, both providers; exact noninteractive BOM/UTF-8/CRLF"
