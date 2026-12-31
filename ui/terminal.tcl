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
source -encoding utf-8 [file join [file dirname [info script]] text.tcl]
::agent::configureUtf8TerminalStreams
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
puts "Agent terminal \u2014 /help for local commands, /quit to exit"
set status 0
set completed 0
set failed 0
set rejected 0
set transcript {}
set discarded 0
set transcriptPageAnchor 0
set transcriptBookmarks {}
set bookmarkBase 0
set draft {}
set draftOriginal {}
set draftUndo {}
set draftRedo {}
set draftCapture idle
set draftBytes 0
set draftLines 0
while {1} {
    if {$draftCapture eq "idle"} {
        puts -nonewline "> "
    } else {
        puts -nonewline "draft> "
    }
    flush stdout
    if {[gets stdin prompt] < 0} {
        if {$draftCapture ne "idle"} {puts "Unfinished draft capture discarded"} elseif {$draft ne ""} {puts "Unsent draft discarded"}
        break
    }
    if {$draftCapture ne "idle"} {
        # Even after a rejected line, consume capture input until an
        # explicit delimiter; never reinterpret remaining lines as sends.
        if {$prompt eq "/draft-abort"} {
            set draft {}
            set draftOriginal {}
            set draftUndo {}
            set draftRedo {}
            set draftCapture idle
            puts "Draft capture discarded"
        } elseif {$prompt eq "/draft-end"} {
            if {$draftCapture eq "invalid"} {
                puts "Draft capture rejected; no draft staged"
            } elseif {$draft eq ""} {
                puts "No draft staged"
            } else {
                set draftOriginal $draft
                puts "Draft staged: $draftBytes UTF-8 bytes"
            }
            set draftCapture idle
        } elseif {$draftCapture eq "collecting"} {
            lassign [::agent::terminalDraftLinePlan $draftBytes $draftLines $prompt] state next content
            if {$state ne "ready"} {
                set draft {}
                set draftCapture invalid
                puts "Invalid or oversized draft capture; use /draft-end or /draft-abort"
            } else {
                if {$draftLines > 0} {append draft "\n"}
                append draft $content
                incr draftLines
                set draftBytes $next
            }
        }
        continue
    }
    if {$prompt eq "/quit"} {
        if {$draft ne ""} {puts "Unsent draft discarded"}
        break
    }
    if {$prompt eq ""} continue
    if {$prompt eq "/help"} {
        puts "Local commands: /help, /status, /quit, /transcript, /transcript-info, /transcript-clear, /transcript-find LITERAL, /transcript-find-context LITERAL, /transcript-save PATH"
        puts "Read a numbered transcript page (up to 40 lines): /transcript-page ?LINE?, /transcript-prev, /transcript-next, /transcript-tail"
        puts "View or export exact retained rows: /transcript-show-lines FIRST LAST, /transcript-save-lines FIRST LAST PATH"
        puts "Stage exact retained rows for review (never sends): /transcript-stage-lines FIRST LAST"
        puts "Transcript bookmarks: /transcript-bookmark ?LINE?, /transcript-bookmarks, /transcript-bookmark-go ID, /transcript-unbookmark ID, /transcript-bookmarks-clear"
        puts "Local multiline draft: /draft-begin, /draft-end, /draft-abort, /draft-show, /draft-info, /draft-send, /draft-discard"
        puts "Draft files: /draft-load PATH, /draft-save PATH (new file only). Draft commands never send except /draft-send."
        puts "Insert an exact UTF-8 file locally: /draft-insert-file BEFORE PATH (literal Tcl list elements)"
        puts "Draft editing: /draft-find LITERAL, /draft-replace-all QUERY REPLACEMENT (two Tcl list elements, never evaluated)."
        puts "Draft line editing: /draft-replace-line LINE TEXT, /draft-insert-line LINE TEXT, /draft-delete-line LINE, /draft-append-line TEXT (literal Tcl list elements)."
        puts "Draft range editing: /draft-delete-lines FIRST LAST, /draft-move-lines FIRST LAST BEFORE, /draft-copy-lines FIRST LAST BEFORE (original row numbers; one past the last row = EOF)."
        puts "Read-only range extraction: /draft-show-lines FIRST LAST, /draft-save-lines FIRST LAST PATH (new file only; literal Tcl list elements)."
        puts "Replace within original rows: /draft-replace-in-lines FIRST LAST QUERY REPLACEMENT (case-sensitive, one line per match)."
        puts "Draft history: /draft-undo, /draft-redo (up to 32 changes / 4 MiB per direction, never sends)."
        puts "Draft line endings: /draft-eol lf|crlf (one undo step, never sends)."
        puts "Draft review: /draft-changes (compare against initial stage, no requests)."
        puts "Restore staged original: /draft-restore (one local undo step, never sends)."
        puts "Row ordering: /draft-order-lines FIRST LAST ascending|descending|reverse (literal, case-sensitive)."
        puts "Filter selected rows: /draft-filter-lines FIRST LAST keep|drop|unique|nonblank TEXT."
        puts "Preview without editing: /draft-filter-preview FIRST LAST keep|drop|unique|nonblank TEXT."
        puts "Join/split selected rows: /draft-reshape-lines FIRST LAST join|split-lf|split-crlf DELIMITER."
        puts "Add/remove literal row prefix or suffix: /draft-affix-lines FIRST LAST add-prefix|remove-prefix|add-suffix|remove-suffix TEXT."
        puts "Convert leading tab stops: /draft-tab-lines FIRST LAST spaces|tabs WIDTH (1..16)."
        puts "Trim trailing spaces and tabs: /draft-trim-lines FIRST LAST."
        puts "Row indentation: /draft-indent-lines FIRST LAST WIDTH, /draft-unindent-lines FIRST LAST WIDTH (1..16 exact spaces)."
        puts "Each ordinary prompt starts an independent request; this frontend does not keep conversation history."
        puts "The local transcript retains only successful displayed exchanges for this session; it is never automatically sent with a request."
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
    if {[regexp {^/transcript-stage-lines([ \t]|$)} $prompt]} {
        set args [string trimleft [string range $prompt [string length "/transcript-stage-lines"] end] " \t"]
        if {![regexp {^([0-9]+)[ \t]+([0-9]+)$} $args -> first last]} {
            puts "Usage: /transcript-stage-lines FIRST LAST"
        } elseif {[catch {::agent::transcriptRangeText $transcript $first $last} selected]} {
            puts $selected
        } else {
            lassign [::agent::transcriptDraftPlan $selected $draft] state staged
            switch -- $state {
                ready {
                    set draft $staged
                    set draftOriginal $draft
                    set draftUndo {}
                    set draftRedo {}
                    puts "Transcript excerpt staged; /draft-show to review, /draft-send explicitly sends"
                }
                occupied {puts "Draft already staged; send or discard it first"}
                default {puts "Cannot stage empty, invalid or oversized transcript excerpt"}
            }
        }
        continue
    }
    if {[regexp {^/transcript-(show-lines|save-lines)([ \t]|$)} $prompt -> action]} {
        set args [string trimleft [string range $prompt [string length "/transcript-$action"] end] " \t"]
        set path ""
        if {![regexp {^([0-9]+)[ \t]+([0-9]+)(?:[ \t]+(.*))?$} $args -> first last path] ||
            ($action eq "save-lines" && $path eq "") ||
            ($action eq "show-lines" && $path ne "")} {
            set usage "/transcript-$action FIRST LAST"
            if {$action eq "save-lines"} {append usage " PATH"}
            puts "Usage: $usage"
        } elseif {[catch {::agent::transcriptRangeText $transcript $first $last} selected]} {
            puts $selected
        } elseif {$action eq "save-lines"} {
            if {[catch {::agent::writeNewTranscript $path $selected}]} {
                puts stderr "Unable to save transcript to a new file"
            } else {
                puts "Transcript range saved"
            }
        } else {
            set number [::agent::terminalTranscriptLine [::agent::transcriptLineCount $transcript] $first]
            set lines [split $selected "\n"]
            if {[string index $selected end] eq "\n"} {set lines [lrange $lines 0 end-1]}
            foreach row $lines {
                puts "$number: $row"
                incr number
            }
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
    # Resolve local draft commands only after the existing commands. A
    # staged draft may itself be "/help" or another command-looking text:
    # send it as ordinary request data, without interpreting it again.
    set sendStaged 0
    if {[regexp {^/draft-(begin|end|abort|show|info|send|discard|load|save|insert-file|find|replace-all|replace-line|insert-line|delete-line|append-line|delete-lines|move-lines|copy-lines|replace-in-lines|order-lines|indent-lines|unindent-lines|trim-lines|tab-lines|affix-lines|reshape-lines|filter-lines|filter-preview|show-lines|save-lines|changes|restore|eol|undo|redo)([ \t]|$)} $prompt -> action separator]} {
        set arg [string range $prompt [string length "/draft-$action$separator"] end]
        if {$action in {load save}} {
            if {$arg eq ""} {puts "Usage: /draft-$action PATH"; continue}
        } elseif {$action eq "insert-file"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 2} {
                puts "Usage: /draft-insert-file BEFORE PATH"
                continue
            }
        } elseif {$action eq "find"} {
            if {$arg eq ""} {puts "Usage: /draft-find LITERAL"; continue}
        } elseif {$action eq "eol"} {
            if {$arg ni {lf crlf}} {puts "Usage: /draft-eol lf|crlf"; continue}
        } elseif {$action eq "order-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 3} {
                puts "Usage: /draft-order-lines FIRST LAST ascending|descending|reverse"
                continue
            }
        } elseif {$action in {filter-lines filter-preview}} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                puts "Usage: /draft-$action FIRST LAST keep|drop|unique|nonblank TEXT"
                continue
            }
        } elseif {$action eq "reshape-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                puts "Usage: /draft-reshape-lines FIRST LAST join|split-lf|split-crlf DELIMITER"
                continue
            }
        } elseif {$action eq "affix-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                puts "Usage: /draft-affix-lines FIRST LAST add-prefix|remove-prefix|add-suffix|remove-suffix TEXT"
                continue
            }
        } elseif {$action eq "tab-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                puts "Usage: /draft-tab-lines FIRST LAST spaces|tabs WIDTH"
                continue
            }
        } elseif {$action eq "trim-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 2} {
                puts "Usage: /draft-trim-lines FIRST LAST"
                continue
            }
        } elseif {$action in {indent-lines unindent-lines}} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 3} {
                puts "Usage: /draft-$action FIRST LAST WIDTH"
                continue
            }
        } elseif {$action eq "replace-in-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                puts "Usage: /draft-replace-in-lines FIRST LAST QUERY REPLACEMENT"
                continue
            }
        } elseif {$action in {show-lines save-lines}} {
            set expected [expr {$action eq "show-lines" ? 2 : 3}]
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != $expected} {
                puts "Usage: /draft-$action FIRST LAST[expr {$action eq "save-lines" ? " PATH" : ""}]"
                continue
            }
        } elseif {$action in {delete-lines move-lines copy-lines}} {
            set expected [expr {$action eq "delete-lines" ? 2 : 3}]
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != $expected} {
                if {$action eq "delete-lines"} {
                    puts "Usage: /draft-delete-lines FIRST LAST"
                } else {
                    puts "Usage: /draft-$action FIRST LAST BEFORE"
                }
                continue
            }
        } elseif {$action in {replace-all replace-line insert-line delete-line append-line}} {
            set expected [expr {$action in {delete-line append-line} ? 1 : 2}]
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != $expected} {
                if {$action eq "replace-all"} {
                    puts "Usage: /draft-replace-all QUERY REPLACEMENT"
                } elseif {$action eq "delete-line"} {
                    puts "Usage: /draft-delete-line LINE"
                } elseif {$action eq "append-line"} {
                    puts "Usage: /draft-append-line TEXT"
                } else {
                    puts "Usage: /draft-$action LINE TEXT"
                }
                continue
            }
        } elseif {$separator ne ""} {
            puts "Usage: /draft-$action"
            continue
        }
        switch -- $action {
            begin {
                if {$draft ne ""} {
                    puts "Draft already staged; send or discard it first"
                } else {
                    set draftOriginal {}
                    set draftUndo {}
                    set draftRedo {}
                    set draftCapture collecting
                    set draftBytes 0
                    set draftLines 0
                    puts "Enter literal lines; /draft-end stages, /draft-abort discards. Escape either delimiter with an extra slash."
                }
            }
            end - abort {
                puts "No active draft capture"
            }
            show {
                if {$draft eq ""} {puts "No staged draft"} else {puts -nonewline [::agent::withFinalNewline [safeText $draft]]}
            }
            info {
                if {$draft eq ""} {puts "No staged draft"} else {puts [::agent::terminalDraftSummary $draft]}
            }
            changes {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign [::agent::draftComparison $draftOriginal $draft] state oldRange newRange report
                    if {$state eq "ready"} {puts $report} else {puts "Cannot review invalid or oversized draft"}
                }
            }
            restore {
                if {$draft eq ""} {
                    puts "No staged draft"
                } elseif {$draftOriginal eq ""} {
                    puts "No original staged snapshot"
                } else {
                    lassign [::agent::draftRestorePlan $draftOriginal $draft] state next
                    switch -- $state {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Original draft restored; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Cannot restore invalid original draft; draft retained"}
                    }
                }
            }
            discard {
                set draft {}
                set draftOriginal {}
                set draftUndo {}
                set draftRedo {}
                puts "Staged draft discarded"
            }
            load {
                if {$draft ne ""} {
                    puts "Draft already staged; send or discard it first"
                } elseif {[catch {::agent::readDraftFile $arg} loaded]} {
                    puts "Unable to load valid UTF-8 draft within byte limit"
                } elseif {$loaded eq ""} {
                    puts "Draft file is empty"
                } else {
                    set draft $loaded
                    set draftOriginal $draft
                    set draftUndo {}
                    set draftRedo {}
                    puts "Draft staged: [::agent::utf8Bytes $draft] UTF-8 bytes"
                }
            }
            insert-file {
                lassign $arg before path
                if {$draft eq ""} {
                    puts "No staged draft"
                } elseif {[catch {::agent::draftFileInsertionOffset $draft $before}]} {
                    puts "Draft insertion row invalid; draft retained"
                } elseif {[catch {::agent::readDraftFile $path} content]} {
                    puts "Unable to insert valid UTF-8 text file within byte limit; draft retained"
                } else {
                    lassign [::agent::draftFileInsertAtRow $draft $before $content] result next
                    if {$result eq "ready"} {
                        set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                        set draftRedo {}
                        set draft $next
                        puts "Text file inserted into staged draft; review before /draft-send"
                    } else {
                        puts "Draft file insertion refused ($result); draft retained"
                    }
                }
            }
            save {
                if {$draft eq ""} {
                    puts "No staged draft"
                } elseif {[catch {::agent::writeNewDraftFile $arg $draft}]} {
                    puts "Unable to save draft to a new file"
                } else {
                    puts "Draft copy saved"
                }
            }
            find {
                if {$draft eq ""} {
                    puts "No staged draft"
                } elseif {[string first "\u0000" $arg] >= 0 ||
                    [::agent::draftFindState $arg $draft] ne "ready"} {
                    puts "Invalid or oversized draft query"
                } else {
                    lassign [::agent::terminalTranscriptFind $draft $arg 100] rows more
                    if {$rows eq {}} {puts "No draft matches"}
                    foreach row $rows {
                        lassign $row number line
                        puts "$number: [safeText $line]"
                    }
                    if {$more} {puts "Only first 100 matching lines shown"}
                }
            }
            replace-all {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg query replacement
                    lassign [::agent::terminalDraftReplaceAll $draft $query $replacement] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Replaced $count literal matches; draft staged"
                        }
                        missing - unchanged {puts "No draft changes"}
                        empty-result {puts "Replacement would empty draft; use /draft-discard"}
                        default {puts "Draft replacement refused ($result); draft retained"}
                    }
                }
            }
            replace-line {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg number replacement
                    lassign [::agent::terminalDraftReplaceLine $draft $number $replacement] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Replaced line $number; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        missing {puts "Draft line not found"}
                        empty-result {puts "Replacement would empty draft; use /draft-discard"}
                        default {puts "Draft line replacement refused ($result); draft retained"}
                    }
                }
            }
            insert-line - delete-line - append-line {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    if {$action eq "append-line"} {
                        set number {}
                        set replacement [lindex $arg 0]
                    } else {
                        lassign $arg number replacement
                    }
                    set operation [string range $action 0 end-5]
                    lassign [::agent::terminalDraftEditLine $draft $operation $number $replacement] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Draft line edit staged"
                        }
                        missing {puts "Draft line not found"}
                        empty-result {puts "Edit would empty draft; use /draft-discard"}
                        default {puts "Draft line edit refused ($result); draft retained"}
                    }
                }
            }
            order-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last mode
                    lassign [::agent::draftRangeOrder $draft $first $last $mode] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Ordered $count draft rows; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft row ordering refused ($result); draft retained"}
                    }
                }
            }
            filter-lines - filter-preview {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last mode query
                    lassign [::agent::draftRangeFilter $draft $first $last $mode $query] result count next
                    switch -- $result {
                        ready {
                            if {$action eq "filter-preview"} {
                                puts "Would remove $count draft rows; no changes made"
                            } else {
                                set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                                set draftRedo {}
                                set draft $next
                                puts "Removed $count draft rows; draft staged"
                            }
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft filter refused ($result); draft retained"}
                    }
                }
            }
            reshape-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last mode delimiter
                    lassign [::agent::draftRangeReshape $draft $first $last $mode $delimiter] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Changed $count draft row boundaries; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft reshape refused ($result); draft retained"}
                    }
                }
            }
            affix-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last mode affix
                    lassign [::agent::draftRangeAffix $draft $first $last $mode $affix] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Changed affix on $count draft rows; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft affix refused ($result); draft retained"}
                    }
                }
            }
            tab-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last mode width
                    lassign [::agent::draftRangeTabs $draft $first $last $mode $width] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Converted indentation on $count draft rows; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft tab conversion refused ($result); draft retained"}
                    }
                }
            }
            trim-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last
                    lassign [::agent::draftRangeTrim $draft $first $last] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Trimmed $count draft rows; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft row trim refused ($result); draft retained"}
                    }
                }
            }
            indent-lines - unindent-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last width
                    set mode [expr {$action eq "indent-lines" ? "indent" : "unindent"}]
                    lassign [::agent::draftRangeIndent $draft $first $last $mode $width] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "[string totitle $mode]ed $count draft rows; draft staged"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft row indentation refused ($result); draft retained"}
                    }
                }
            }
            replace-in-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last query replacement
                    lassign [::agent::draftRangeReplace $draft $first $last $query $replacement] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Replaced $count literal matches in selected rows; draft staged"
                        }
                        missing - unchanged {puts "No draft changes"}
                        default {puts "Draft range replacement refused ($result); draft retained"}
                    }
                }
            }
            show-lines - save-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last path
                    lassign [::agent::draftRangeExtract $draft $first $last] result count content
                    if {$result ne "ready"} {
                        puts "Draft range extraction refused ($result); draft retained"
                    } elseif {$action eq "show-lines"} {
                        puts "Draft rows $first-$last: [::agent::utf8Bytes $content] UTF-8 bytes"
                        puts -nonewline [::agent::withFinalNewline [safeText $content]]
                    } elseif {[catch {::agent::writeNewDraftFile $path $content}]} {
                        puts "Unable to save draft range to a new file"
                    } else {
                        puts "Draft range saved ($count rows)"
                    }
                }
            }
            delete-lines - move-lines - copy-lines {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign $arg first last before
                    set operation [string range $action 0 end-6]
                    lassign [::agent::terminalDraftRangeEdit $draft $operation $first $last $before] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Draft range edit staged ($count lines)"
                        }
                        unchanged {puts "No draft changes"}
                        missing {puts "Draft line not found"}
                        empty-result {puts "Edit would empty draft; use /draft-discard"}
                        default {puts "Draft range edit refused ($result); draft retained"}
                    }
                }
            }
            eol {
                if {$draft eq ""} {
                    puts "No staged draft"
                } else {
                    lassign [::agent::draftEolPlan $draft $arg] state next
                    switch -- $state {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            puts "Draft line endings converted to [string toupper $arg]"
                        }
                        unchanged {puts "No draft changes"}
                        default {puts "Draft line ending conversion refused ($state); draft retained"}
                    }
                }
            }
            undo {
                lassign [::agent::draftHistoryStep $draftUndo $draftRedo $draft] state draftUndo draftRedo draft
                if {$state eq "ready"} {
                    puts "Draft replacement undone"
                } else {
                    puts "No draft replacement to undo"
                }
            }
            redo {
                lassign [::agent::draftHistoryStep $draftRedo $draftUndo $draft] state draftRedo draftUndo draft
                if {$state eq "ready"} {
                    puts "Draft replacement redone"
                } else {
                    puts "No draft replacement to redo"
                }
            }
            send {
                if {$draft eq ""} {
                    puts "No staged draft"
                } elseif {![::agent::terminalDraftSendable $draft]} {
                    puts "Staged draft is not valid UTF-8; draft retained"
                    incr rejected
                    set status 2
                } else {
                    set sendStaged 1
                    set prompt $draft
                }
            }
        }
        if {!$sendStaged} continue
    } elseif {[string match /draft-* $prompt]} {
        # The local draft namespace never implicitly dispatches a request.
        # Literal command-looking text can still be sent as staged data.
        puts "Unknown local draft command; use /help"
        continue
    }
    if {[::agent::utf8Bytes $prompt] > [::agent::promptByteLimit] || [string first "\u0000" $prompt] >= 0} {
        puts stderr "Invalid or oversized prompt"
        incr rejected
        set status 2
        continue
    }
    if {[catch {::agent::execUtf8 [list $exe $provider $url $model] $prompt} reply]} {
        incr failed
        puts stderr "Request failed"
        if {$sendStaged} {puts "Staged draft retained"}
        if {$status == 0} {set status 1}
    } else {
        incr completed
        if {$sendStaged} {
            set draft {}
            set draftOriginal {}
            set draftUndo {}
            set draftRedo {}
        }
        set displayReply [::agent::withFinalNewline [safeText $reply]]
        puts -nonewline $displayReply
        append transcript "You: [safeText $prompt]\nAgent: $displayReply"
        lassign [::agent::trimTerminalTranscript $transcript 2000 4194304] transcript removed
        incr discarded $removed
        set transcriptBookmarks [::agent::transcriptBookmarkPositions $transcriptBookmarks [expr {$bookmarkBase + $discarded}] [::agent::transcriptLineCount $transcript]]
    }
}

exit $status
