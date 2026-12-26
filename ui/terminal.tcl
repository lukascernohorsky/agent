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
proc showTranscriptPage {result} {
    lassign $result anchor total rows expired
    if {$total == 0} {
        puts "No retained transcript"
        return $anchor
    }
    if {$expired} {puts "Earlier page discarded; showing oldest retained lines"}
    puts "Lines [lindex $rows 0 0]-[lindex $rows end 0] of $total"
    foreach row $rows {
        lassign $row number line
        puts "$number: $line"
    }
    return $anchor
}
puts "Agent terminal — /help for local commands, /quit to exit"
set status 0
set completed 0
set failed 0
set rejected 0
set transcript {}
set discarded 0
set transcriptPageAnchor 0
set transcriptBookmarks {}
set bookmarkBase 0
while {1} {
    puts -nonewline "> "
    flush stdout
    if {[gets stdin prompt] < 0 || $prompt eq "/quit"} break
    if {$prompt eq ""} continue
    if {$prompt eq "/help"} {
        puts "Local commands: /help, /status, /quit, /transcript, /transcript-info, /transcript-clear, /transcript-find LITERAL, /transcript-find-context LITERAL, /transcript-save PATH"
        puts "Read a numbered transcript page (up to 40 lines): /transcript-page ?LINE?, /transcript-prev, /transcript-next, /transcript-tail"
        puts "Transcript bookmarks: /transcript-bookmark ?LINE?, /transcript-bookmarks, /transcript-bookmark-go ID, /transcript-unbookmark ID, /transcript-bookmarks-clear"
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
        incr bookmarkBase [expr {$discarded + [::agent::transcriptLineCount $transcript]}]
        set transcript {}
        set discarded 0
        set transcriptPageAnchor 0
        set transcriptBookmarks {}
        puts "Transcript cleared"
        continue
    }
    if {[regexp {^/transcript-(bookmark|bookmarks|bookmark-go|unbookmark|bookmarks-clear)([ \t]|$)} $prompt -> action]} {
        set arg [string trim [string range $prompt [string length "/transcript-$action"] end] " \t"]
        set total [::agent::transcriptLineCount $transcript]
        set bookmarkDiscarded [expr {$bookmarkBase + $discarded}]
        if {$action in {bookmarks bookmarks-clear} && $arg ne ""} {
            puts "Usage: /transcript-$action"
            continue
        }
        switch -- $action {
            bookmark {
                if {[catch {::agent::terminalBookmarkLine $total $discarded $transcriptPageAnchor $arg} line]} {
                    puts $line
                    continue
                }
                lassign [::agent::transcriptBookmarkEdit $transcriptBookmarks $bookmarkDiscarded $total $line add] transcriptBookmarks outcome
                set id [expr {$bookmarkDiscarded + $line}]
                switch -- $outcome {
                    added {puts "Bookmark $id added at retained line $line"}
                    exists {puts "Bookmark $id already exists at retained line $line"}
                    full {puts "Transcript bookmark limit is 32"}
                    default {puts "No retained transcript"}
                }
            }
            bookmarks {
                set transcriptBookmarks [::agent::transcriptBookmarkPositions $transcriptBookmarks $bookmarkDiscarded $total]
                if {$transcriptBookmarks eq {}} {puts "No transcript bookmarks"}
                foreach id $transcriptBookmarks {
                    puts "Bookmark $id: retained line [expr {$id - $bookmarkDiscarded}]"
                }
            }
            bookmarks-clear {
                set transcriptBookmarks {}
                puts "Transcript bookmarks cleared"
            }
            bookmark-go - unbookmark {
                if {[catch {::agent::terminalBookmarkId $arg} id]} {
                    puts $id
                    continue
                }
                set line [::agent::transcriptBookmarkLine $transcriptBookmarks $bookmarkDiscarded $total $id]
                if {!$line} {
                    puts "No retained bookmark with ID $id"
                    continue
                }
                if {$action eq "bookmark-go"} {
                    set transcriptPageAnchor [showTranscriptPage [::agent::terminalTranscriptPage $transcript $discarded $transcriptPageAnchor jump $line]]
                } else {
                    lassign [::agent::transcriptBookmarkEdit $transcriptBookmarks $bookmarkDiscarded $total $line remove] transcriptBookmarks outcome
                    puts "Bookmark $id removed"
                }
            }
        }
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
        set transcriptPageAnchor [showTranscriptPage $result]
        continue
    }
    if {[regexp {^/transcript-find-context([ \t]|$)} $prompt]} {
        set query [string range $prompt [string length "/transcript-find-context "] end]
        if {$query eq ""} {
            puts "Usage: /transcript-find-context LITERAL"
        } else {
            lassign [::agent::terminalTranscriptContext $transcript $query] groups count more
            if {!$count} {puts "No transcript matches"}
            set separator 0
            foreach group $groups {
                if {$separator} {puts "--"}
                set separator 1
                foreach row $group {
                    lassign $row number selected line
                    set mark [expr {$selected ? "*" : " "}]
                    puts "$number: $mark $line"
                }
            }
            if {$more} {puts "Only first 100 matching lines marked; context can contain later occurrences"}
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
    if {[::agent::utf8Bytes $prompt] > [::agent::promptByteLimit] || [string first "\u0000" $prompt] >= 0} {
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
        set transcriptBookmarks [::agent::transcriptBookmarkPositions $transcriptBookmarks [expr {$bookmarkBase + $discarded}] [::agent::transcriptLineCount $transcript]]
    }
}

exit $status
