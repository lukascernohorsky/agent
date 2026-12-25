# SPDX-License-Identifier: Apache-2.0
# Usage: tclsh terminal.tcl AGENT PROVIDER URL MODEL
if {$argv eq {--help}} {
    puts "Usage: tclsh terminal.tcl AGENT PROVIDER URL MODEL"
    exit 0
}
if {[llength $argv] != 4} {
    puts stderr "Usage: tclsh terminal.tcl AGENT PROVIDER URL MODEL"
    exit 2
}
source [file join [file dirname [info script]] text.tcl]
lassign $argv exe provider url model
proc safeText {s} {
    regsub -all {[\x00-\x08\x0b-\x1f\x7f-\x9f]} $s {?}
}
puts "Agent terminal — /help for local commands, /quit to exit"
set status 0
set completed 0
set failed 0
set rejected 0
while {1} {
    puts -nonewline "> "
    flush stdout
    if {[gets stdin prompt] < 0 || $prompt eq "/quit"} break
    if {$prompt eq ""} continue
    if {$prompt eq "/help"} {
        puts "Local commands: /help, /status, /quit"
        puts "Each ordinary prompt starts an independent request; this frontend does not keep conversation history."
        continue
    }
    if {$prompt eq "/status"} {
        puts "Session: $completed completed, $failed failed, $rejected rejected; exit status so far: $status"
        continue
    }
    if {[::agent::utf8Bytes $prompt] > 1048576 || [string first "\u0000" $prompt] >= 0} {
        puts stderr "Invalid or oversized prompt"
        incr rejected
        set status 2
        continue
    }
    if {[catch {exec -keepnewline -- $exe $provider $url $model << $prompt} reply]} {
        incr failed
        puts stderr "Request failed"
        if {$status == 0} {set status 1}
    } else {
        incr completed
        puts -nonewline [::agent::withFinalNewline [safeText $reply]]
    }
}

exit $status
