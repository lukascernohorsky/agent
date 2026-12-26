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
set transcript {}
set discarded 0
set transcriptPageAnchor 0
while {1} {
    puts -nonewline "> "
    flush stdout
    if {[gets stdin prompt] < 0 || $prompt eq "/quit"} break
    if {$prompt eq ""} continue
    if {$prompt eq "/help"} {
        puts "Local commands: /help, /status, /quit, /transcript, /transcript-info, /transcript-clear, /transcript-find LITERAL, /transcript-save PATH"
        puts "Read a numbered transcript page (up to 40 lines): /transcript-page ?LINE?, /transcript-prev, /transcript-next, /transcript-tail"
        puts "Each ordinary prompt starts an independent request; this frontend does not keep conversation history."
        puts "The local transcript retains only successful displayed exchanges for this session; it is never sent with a request."
        continue
    }
    if {$prompt eq "/status"} {
        puts "[::agent::sessionCounts $completed $failed $rejected]; exit status so far: $status"
        continue
    }
    if {$prompt eq "/transcript"} {
        if {$transcript eq ""} {
            puts "No retained transcript"
        } else {
            puts -nonewline $transcript
        }
        continue
    }
    if {$prompt eq "/transcript-info"} {
        puts [::agent::transcriptSummary $transcript]
        puts "Older lines discarded: $discarded"
        continue
    }
    if {$prompt eq "/transcript-clear"} {
        set transcript {}
        set discarded 0
        set transcriptPageAnchor 0
        puts "Transcript cleared"
        continue
    }
    if {[regexp {^/transcript-(page|prev|next|tail)([ \t]|$)} $prompt -> action]} {
        set arg [string trim [string range $prompt [string length "/transcript-$action"] end] " \t"]
        if {$action eq "page"} {
            if {$arg ne ""} {set action jump}
        } elseif {$arg ne ""} {
            puts "Usage: /transcript-$action"
            continue
        }
        if {[catch {
            ::agent::terminalTranscriptPage $transcript $discarded $transcriptPageAnchor $action $arg
        } result]} {
            puts $result
            continue
        }
        lassign $result transcriptPageAnchor total rows expired
        if {$total == 0} {
            puts "No retained transcript"
            continue
        }
        if {$expired} {puts "Earlier page discarded; showing oldest retained lines"}
        puts "Lines [lindex $rows 0 0]-[lindex $rows end 0] of $total"
        foreach row $rows {
            lassign $row number line
            puts "$number: $line"
        }
        continue
    }
    if {$prompt eq "/transcript-find" || [string first "/transcript-find " $prompt] == 0} {
        set query [string range $prompt [string length "/transcript-find "] end]
        if {$query eq ""} {
            puts "Usage: /transcript-find LITERAL"
        } else {
            lassign [::agent::terminalTranscriptFind $transcript $query 100] rows more
            if {$rows eq {}} {puts "No transcript matches"}
            foreach row $rows {
                lassign $row number line
                puts "$number: $line"
            }
            if {$more} {puts "Only first 100 matching lines shown"}
        }
        continue
    }
    if {$prompt eq "/transcript-save" || [string first "/transcript-save " $prompt] == 0} {
        set path [string range $prompt [string length "/transcript-save "] end]
        if {$path eq ""} {
            puts "Usage: /transcript-save PATH"
        } elseif {$transcript eq ""} {
            puts "No retained transcript"
        } elseif {[catch {::agent::writeNewTranscript $path $transcript}]} {
            puts stderr "Unable to save transcript to a new file"
        } else {
            puts "Transcript saved"
        }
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
        set displayReply [::agent::withFinalNewline [safeText $reply]]
        puts -nonewline $displayReply
        append transcript "You: [safeText $prompt]\nAgent: $displayReply"
        lassign [::agent::trimTerminalTranscript $transcript 2000 4194304] transcript removed
        incr discarded $removed
    }
}

exit $status
