# SPDX-License-Identifier: Apache-2.0
# Local preflight: neither input fits a complete turn, so the provider
# is never called. Verify the distinct interactive input error status.
if {$argc != 1} {error "usage: interactive-status.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set fullLine [string repeat x 1048576]
set invalidLine "${fullLine}x"
foreach {input expected} [list "$fullLine\n/quit\n" 1 "$invalidLine\n$fullLine\n/quit\n" 2 "$fullLine\n$invalidLine\n/quit\n" 2] {
    set failed [catch {exec -- $exe ollama http://127.0.0.1:1/api/chat abc --interactive << $input 2>@1} output options]
    if {!$failed || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" ||
        [lindex [dict get $options -errorcode] 2] != $expected ||
        [string first "History full" $output] < 0 ||
        ($expected == 2 && [string first "Invalid input line" $output] < 0)} {
        error "Unexpected interactive exit status: $expected"
    }
}
puts "PASS: three local interactive exit-status checks"

foreach provider {ollama llama} {
    set channel [file tempfile diagnostic]
    try {
        set endpoint http://127.0.0.1:1/api/chat
        set reply [exec -keepnewline -- $exe $provider $endpoint local-demo --interactive << "/provider\n/help\n/quit\n" 2>@ $channel]
        if {$reply ne {}} {error "Provider info produced stdout"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        foreach fragment [list "Provider: $provider" "Model: local-demo" {Chat endpoint: configured (not verified)} {Model listing endpoint: not configured} {CLI request mode: chat (non-streaming)} /provider] {
            if {[string first $fragment $report] < 0} {error "Missing local provider info ($provider): $fragment"}
        }
        if {[string first $endpoint $report] >= 0} {error "Provider info exposed endpoint URL"}
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
if {[string first /provider [exec -- $exe --help]] < 0} {error "Provider info omitted from CLI help"}
puts "PASS: local provider information for both adapters"
