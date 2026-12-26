# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
# Explicitly run with the local libai fixture supporting /llama-options.
set exe [lindex $argv 0]
unset -nocomplain ::env(AGENT_OLLAMA_NUM_CTX) ::env(AGENT_OLLAMA_NUM_PREDICT)
set ::env(AGENT_LLAMA_MAX_TOKENS) 4096
set base $::env(IDE_TEST_ENDPOINT)
set reply [exec -keepnewline -- $exe llama $base/llama-options abc << hi]
if {$reply ne "a\x00b"} {error "Unexpected local llama generation reply"}
puts "PASS: explicit llama output setting reached local request fixture"
if {[info exists ::env(AGENT_REQUIRE_TOKEN_USAGE)] && $::env(AGENT_REQUIRE_TOKEN_USAGE) eq "1" &&
    [string first /usage [exec -- $exe --help]] < 0} {error "Required token usage diagnostics unavailable"}
if {[string first /usage [exec -- $exe --help]] >= 0} {
    set ::env(AGENT_CONTEXT_TOKENS) 100
    set ::env(AGENT_CONTEXT_RESERVE) 20
    set ch [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe llama $base/llama-options abc --interactive << "hi\n/context\n/quit\n" 2>@ $ch]
        if {$reply ne "a\x00b\n"} {error "Unexpected local interactive reply"}
        flush $ch
        seek $ch 0
        set report [read $ch]
        foreach fragment {{Last measured input: 42 tokens} {Last measured input budget remaining: 38 tokens (configured diagnostic budget; not verified)}} {
            if {[string first $fragment $report] < 0} {error "Missing local measured context: $fragment"}
        }
    } finally {
        close $ch
        file delete -force -- $diagnostic
    }
    puts "PASS: measured diagnostic headroom with local llama fixture"
}
