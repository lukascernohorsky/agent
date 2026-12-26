# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc != 2 || [lindex $argv 1] ni {on off}} {error "usage: token-toggle.tcl PATH_TO_AGENT on|off"}
lassign $argv exe mode
set exe [file normalize $exe]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_LLAMA_MAX_TOKENS AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE} {unset -nocomplain ::env($key)}
set usageCommand [expr {[string first /usage [exec -- $exe --help]] >= 0}]
if {$usageCommand != ($mode eq "on")} {error "Token support help mismatch: $mode"}
foreach provider {ollama llama} {
    set channel [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/api/chat local-demo --interactive << "/usage\n/context\n/trim-preview 0\n/history\n/quit\n" 2>@ $channel]
        if {$reply ne {}} {error "Local token diagnostics produced stdout ($provider/$mode)"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        if {$mode eq "on"} {
            set required [list {Token usage unavailable} {Last measured input budget used: unknown} {Last measured input budget remaining: unknown}]
        } else {
            set required [list {Token usage support not compiled in} {Last measured input budget used: unknown (token usage support not compiled in)} {Last measured input budget remaining: unknown (token usage support not compiled in)}]
        }
        lappend required {Runtime context capacity: unknown} {History trim preview: 0 turns would be removed, 0 bytes would remain (unchanged)} {History: 0 turns, 0 bytes}
        foreach fragment $required {
            if {[string first $fragment $report] < 0} {error "Missing local token diagnostic ($provider/$mode): $fragment"}
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: local token mode $mode for both providers"
set detailed [exec -- $exe --help-commands]
if {$mode eq "on"} {
    set expected {/usage: report the last measured token usage}
} else {
    set expected {/usage: token usage support is not compiled in.}
}
if {[string first $expected $detailed] < 0} {error "Detailed token help mismatch: $mode"}
