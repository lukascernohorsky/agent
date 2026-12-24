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
