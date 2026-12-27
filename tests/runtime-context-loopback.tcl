# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc != 1} {error "usage: runtime-context-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
# This qualification only accepts the actual isolated loopback fixture.
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
if {[string first {Ollama runtime observation: AGENT_OLLAMA_PS_URL} [exec -- $exe --help]] < 0} {
    puts "SKIP: older libai runtime query unsupported"
    exit 0
}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL} {
    unset -nocomplain ::env($key)
}
set ::env(AGENT_OLLAMA_NUM_CTX) 65536
set ::env(AGENT_CONTEXT_TOKENS) 100000
set ::env(AGENT_CONTEXT_RESERVE) 4096
foreach {path model required} {
    /api/ps mistral3:latest {Runtime context capacity: 32768 tokens}
    /api/ps mistral3 {selected model not loaded}
    /ps-empty mistral3:latest {selected model not loaded}
    /ps-bad mistral3:latest {refresh failed; no observation available}
    /ps-http mistral3:latest {refresh failed; no observation available}
} {
    set ::env(AGENT_OLLAMA_PS_URL) $base$path
    set fd [file tempfile diagnostic]
    try {
        # No chat is made; use a deliberately invalid local chat path.
        set reply [exec -keepnewline -- $exe ollama $base/no-chat $model --interactive << "/context\n/context-refresh\n/context\n/clear\n/context\n/status\n/quit\n" 2>@ $fd]
        flush $fd; seek $fd 0; set report [read $fd]
        if {$reply ne "" || [string first $required $report]<0 ||
            [string first {Configured context capacity: 100000 tokens (not verified)} $report]<0 ||
            [string first {Runtime context capacity: unknown (requested limit not verified)} [string range $report [string last {History storage:} $report] end]]<0 ||
            [string first {Runtime context capacity: 393216 tokens} $report]>=0 ||
            [string first {Session exit status so far: 0 (clean)} $report]<0 ||
            [string first $::env(AGENT_OLLAMA_PS_URL) $report]>=0} {
            error "Unexpected isolated runtime context result ($path,$model): $report"
        }
        if {$path eq "/api/ps" && $model eq "mistral3:latest" &&
            [string first {Requested runtime limit 65536: differs from last observation} $report]<0} {
            error "Requested num_ctx confused with observed context length"
        }
    } finally {close $fd; file delete -- $diagnostic}
}
puts "PASS: five actual isolated Ollama runtime observations (exact target, unloaded, malformed and HTTP error)"
