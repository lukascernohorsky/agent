# SPDX-License-Identifier: Apache-2.0
# Usage: tclsh terminal.tcl AGENT PROVIDER URL MODEL
if {$argv eq {--help}} {
    puts "Usage: tclsh terminal.tcl ?--session? AGENT PROVIDER URL MODEL"
    exit 0
}
set tui [expr {[lindex $argv 0] eq "--tui"}]
if {$tui} {set argv [lrange $argv 1 end]}
set tuiKeysRequested 0
set sessionEnabled 0
while {[lindex $argv 0] in {--keys --session}} {
    set flag [lindex $argv 0]
    if {$flag eq "--keys" && $tui && !$tuiKeysRequested} {
        set tuiKeysRequested 1
    } elseif {$flag eq "--session" && !$sessionEnabled} {
        set sessionEnabled 1
    } else {puts stderr "Invalid or duplicate frontend option";exit 2}
    set argv [lrange $argv 1 end]
}
if {$tui && $argv eq {--help}} {
    puts {Usage: tclsh terminal.tcl --tui [--keys] [--session] AGENT PROVIDER URL MODEL}
    exit 0
}
if {[llength $argv] != 4} {
    puts stderr [expr {$tui ? "Usage: tclsh terminal.tcl --tui AGENT PROVIDER URL MODEL" : "Usage: tclsh terminal.tcl AGENT PROVIDER URL MODEL"}]
    exit 2
}
source -encoding utf-8 [file join [file dirname [info script]] text.tcl]
source -encoding utf-8 [file join [file dirname [info script]] session.tcl]
if {$tui} {
    source -encoding utf-8 [file join [file dirname [info script]] tui.tcl]
    if {![::agent::tui::available]} {
        puts stderr "TUI requires an attached ANSI terminal; use the ordinary CLI for redirected streams"
        exit 2
    }
}
set tuiNotice {}; set tuiNoticeOnly 0; set tuiLastOutput {}; set tuiPreviewOutput {}; set tuiPreviewFile {}
set tuiPreviewMode follow; set tuiPreviewSaved follow; set tuiPreviewPin 0; set tuiPreviewOffset 0; set tuiPreviewColumn 0
set tuiFileQuery {}; set tuiFileHit {}
set tuiWorkspaceRoot {}; set tuiWorkspaceSnapshot {}
set tuiWorkspaceQuery {}; set tuiWorkspaceHit {}
set tuiCompact 0; set tuiKeyChannel {}; set tuiKeySnapshot {}; set tuiKeyState {}; set tuiKeyQueue {}
# Keep the existing line frontend's exact stream behavior. TUI only
# retains bounded rendered notices; full transcript and draft data are
# still maintained by their original code.
proc terminalEmit {args} {
    if {!$::tui} {tailcall puts {*}$args}
    set newline 1
    if {[lindex $args 0] eq "-nonewline"} {set newline 0; set args [lrange $args 1 end]}
    if {[llength $args]==2 && [lindex $args 0] in {stdout stderr}} {set args [lrange $args 1 end]}
    if {[llength $args]!=1} {error "Unsupported terminal output form"}
    append ::tuiNotice [lindex $args 0]
    if {$newline} {append ::tuiNotice \n}
    if {[string length $::tuiNotice]>65536} {
        set first [::agent::composerSafeBoundary $::tuiNotice [expr {[string length $::tuiNotice]-65536}] 1]
        set ::tuiNotice [string range $::tuiNotice $first end]
    }
}
::agent::configureUtf8TerminalStreams
lassign $argv exe provider url model
if {$sessionEnabled && (![::agent::session::modelValid $model] || ![::agent::session::supported $exe])} {
    puts stderr "Native session mode unavailable; use matching Agent executable and model"
    exit 2
}
set sessionState [::agent::session::empty]
set sessionArchiveView {}
set tuiArchivePage {}
proc toggleTuiPreview {} {
    global tuiPreviewMode tuiPreviewSaved
    if {$tuiPreviewMode eq "off"} {
        set tuiPreviewMode $tuiPreviewSaved
    } else {
        set tuiPreviewSaved $tuiPreviewMode
        set tuiPreviewMode off
    }
}
proc hideTuiPreview {} {
    global tuiPreviewMode tuiPreviewSaved
    if {$tuiPreviewMode ne "off"} {set tuiPreviewSaved $tuiPreviewMode}
    set tuiPreviewMode off
}
proc selectTuiPreview {mode} {
    global tuiPreviewMode tuiPreviewSaved tuiPreviewOffset tuiPreviewColumn
    set tuiPreviewMode $mode; set tuiPreviewSaved $mode
    set tuiPreviewOffset 0; set tuiPreviewColumn 0
    set ::tuiFileQuery {}; set ::tuiFileHit {}
}
proc currentTuiPreview {{offset {}}} {
    global transcript bookmarkBase discarded transcriptPageAnchor draft
    global tuiPreviewMode tuiPreviewPin tuiPreviewOffset tuiPreviewOutput tuiPreviewFile tuiLastOutput
    if {$offset eq {}} {set offset $tuiPreviewOffset}
    if {$tuiPreviewMode eq "workspace" && $::tuiWorkspaceSnapshot ne {}} {
        return [list [dict get $::tuiWorkspaceSnapshot title] \
            [::agent::tui::pageRows [dict get $::tuiWorkspaceSnapshot text] $offset "Empty workspace view"]]
    }
    if {$tuiPreviewMode eq "archive" && $::tuiArchivePage ne {}} {
        return [list [dict get $::tuiArchivePage title] \
            [::agent::tui::pageRows [dict get $::tuiArchivePage text] $offset "Empty message"]]
    }
    return [::agent::tui::preview $tuiPreviewMode $tuiPreviewPin $offset \
        $transcript $bookmarkBase $discarded $transcriptPageAnchor $draft $tuiPreviewOutput \
        $tuiPreviewFile $tuiLastOutput]
}
# The raw-key and canonical command paths share viewport movement.
# Hidden previews retain their pin and offsets; scrolling never selects
# a different source or changes a partially edited prompt.
proc scrollTuiPreview {direction} {
    global tuiPreviewMode tuiPreviewOffset tuiPreviewColumn
    if {$tuiPreviewMode eq "off"} {return}
    switch -- $direction {
        next - prev {
            set tuiPreviewOffset [::agent::tui::previewStep $tuiPreviewOffset [expr {$direction eq "next" ? 5 : -5}] [currentTuiPreview 0]]
            set tuiPreviewColumn [::agent::tui::previewColumnStep $tuiPreviewColumn 0 [currentTuiPreview]]
        }
        left - right {
            set tuiPreviewColumn [::agent::tui::previewColumnStep $tuiPreviewColumn [expr {$direction eq "right" ? 20 : -20}] [currentTuiPreview]]
        }
    }
}
proc selectedTuiFile {} {
    global tuiPreviewMode tuiPreviewSaved tuiPreviewFile
    return [expr {$tuiPreviewFile ne {} &&
        ($tuiPreviewMode eq "file" || ($tuiPreviewMode eq "off" && $tuiPreviewSaved eq "file"))}]
}
proc resetTerminalArchiveView {} {
    set ::sessionArchiveView {}
    set ::tuiArchivePage {}
    if {$::tuiPreviewMode eq "archive"} {selectTuiPreview follow}
    if {$::tuiPreviewSaved eq "archive"} {set ::tuiPreviewSaved follow}
}
proc selectedTerminalArchive {} {
    return [expr {$::sessionArchiveView eq {} ? $::sessionState : $::sessionArchiveView}]
}
proc showTerminalArchiveHistory {} {
    set state [selectedTerminalArchive]
    if {![dict get $state turns]} {terminalEmit "No archived turns available";return}
    set identity [::agent::session::archiveIdentity $state]
    set heading "Archive: [dict get $identity provider] / [dict get $identity model]"
    set summary "$heading | [dict get $identity turns] turns, [dict get $identity bytes] bytes (read-only)"
    terminalEmit $summary
    set rows [list "[dict get $identity turns] turns, [dict get $identity bytes] bytes"]
    foreach row [::agent::session::archiveTurnSizes $state] {
        lassign $row turn user assistant
        set line "Turn $turn: user $user bytes, assistant $assistant bytes"
        lappend rows $line
        if {!$::tui} {terminalEmit $line}
    }
    # The TUI notice is a single visible line. Put the complete turn
    # index into its scrollable, pinned read-only dock instead.
    if {$::tui} {
        set ::tuiArchivePage [dict create title $heading text [join $rows \n]]
        selectTuiPreview archive
    }
}
proc showTerminalArchiveTurn {args} {
    if {[llength $args] ni {2 3}} {terminalEmit "Usage: /session-turn N user|assistant ?PAGE?";return}
    lassign $args turn role page
    if {$page eq {}} {set page 1}
    if {![regexp {^[1-9][0-9]{0,4}$} $page] ||
        [catch {::agent::session::archiveMessageView [selectedTerminalArchive] $turn $role} view] ||
        $page>[llength [dict get $view pages]]} {
        terminalEmit "Choose an existing session turn, role and page";return
    }
    set pages [dict get $view pages]
    set kind [expr {[dict get $view kind] eq "escaped" ? ", escaped bytes" : ""}]
    set title "Turn $turn $role | page $page/[llength $pages], [dict get $view bytes] bytes$kind"
    set text [lindex $pages [expr {$page-1}]]
    terminalEmit $title
    if {$::tui} {
        set ::tuiArchivePage [dict create title $title text $text]
        selectTuiPreview archive
    } else {
        terminalEmit -nonewline [::agent::withFinalNewline $text]
    }
}
proc renderTerminalTui {promptLabel {editOnly 0}} {
    global transcript bookmarkBase discarded transcriptPageAnchor draft
    global tuiPreviewColumn tuiNotice
    global completed failed rejected status tuiCompact tuiKeyChannel tuiKeyState tuiRows tuiCols
    if {!$editOnly} {lassign [::agent::tui::dimensions] tuiRows tuiCols}
    set renderedPrompt $promptLabel
    if {$tuiKeyChannel ne {}} {
        set renderedPrompt [::agent::tui::keys::inputView $promptLabel $tuiKeyState $tuiCols]
    }
    if {$editOnly} {
        puts -nonewline "\033\[$tuiRows;1H\033\[K$renderedPrompt"
    } else {
        set preview [currentTuiPreview]
        if {$::sessionEnabled} {
            set summary "[::agent::session::summary $::sessionState] | Failed $failed | Draft [::agent::utf8Bytes $draft] B | Exit $status"
        } else {
            set summary "Completed $completed | Failed $failed | Rejected $rejected | Tokens n/a | Draft [::agent::utf8Bytes $draft] bytes | Exit $status"
        }
        puts -nonewline [::agent::tui::render $tuiRows $tuiCols $transcript $tuiNotice $preview $summary \
            $renderedPrompt $tuiCompact [expr {$tuiKeyChannel ne {}}] $tuiPreviewColumn]
    }
    flush stdout
}
proc safeText {s} {
    regsub -all {[\x00-\x08\x0b-\x1f\x7f-\x9f]} $s {?}
}
proc showTranscriptPage {result} {
    lassign $result anchor total rows expired
    if {$total == 0} {
        terminalEmit "No retained transcript"
        return $anchor
    }
    if {$expired} {terminalEmit "Earlier page discarded; showing oldest retained lines"}
    terminalEmit "Lines [lindex $rows 0 0]-[lindex $rows end 0] of $total"
    foreach row $rows {
        lassign $row number line
        terminalEmit "$number: $line"
    }
    return $anchor
}
terminalEmit "Agent terminal \u2014 /help for local commands, /quit to exit"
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
if {$tuiKeysRequested} {
    source -encoding utf-8 [file join [file dirname [info script]] tui-keys.tcl]
    set tuiKeyState [::agent::tui::keys::state]
    lassign [::agent::tui::keys::openChannel $exe] tuiKeyChannel tuiKeySnapshot
    if {$tuiKeyChannel eq {}} {terminalEmit "Immediate key input unavailable; use /preview and /compact"}
}
try {
while {1} {
    set promptLabel [expr {$draftCapture eq "idle" ? "> " : "draft> "}]
    if {$tui} {
        if {$tuiNotice ne {} && !$tuiNoticeOnly} {
            set tuiLastOutput $tuiNotice
            if {$tuiPreviewMode eq "follow-output" || ($tuiPreviewMode eq "off" && $tuiPreviewSaved eq "follow-output")} {
                set tuiPreviewOffset 0; set tuiPreviewColumn 0
            }
        }
        renderTerminalTui $promptLabel
        set tuiNotice {}; set tuiNoticeOnly 0
    } else {
        terminalEmit -nonewline $promptLabel
        flush stdout
    }
    set inputEnded 0; set inputInvalid {}
    if {$tuiKeyChannel ne {}} {
        while {1} {
            lassign [::agent::tui::keys::readEvent $tuiKeyChannel tuiKeyState tuiKeyQueue] event value
            switch -- $event {
                edit {renderTerminalTui $promptLabel 1}
                f5 {toggleTuiPreview; renderTerminalTui $promptLabel}
                f6 {set tuiCompact [expr {!$tuiCompact}]; renderTerminalTui $promptLabel}
                preview-prev - preview-next - preview-left - preview-right {
                    scrollTuiPreview [string range $event 8 end]
                    renderTerminalTui $promptLabel
                }
                redraw {renderTerminalTui $promptLabel}
                line {set prompt $value; break}
                invalid {set inputInvalid $value; break}
                eof {set inputEnded 1; break}
                channel-end - channel-error {
                    terminalEmit "Terminal key input ended unexpectedly"
                    if {!$status} {set status 1}
                    set inputEnded 1; break
                }
            }
        }
    } elseif {[gets stdin prompt]<0} {
        set inputEnded 1
    }
    if {$inputEnded} {
        if {$draftCapture ne "idle"} {terminalEmit "Unfinished draft capture discarded"} elseif {$draft ne ""} {terminalEmit "Unsent draft discarded"}
        break
    }
    if {$inputInvalid ne {}} {
        if {$draftCapture eq "collecting"} {
            set draft {}; set draftCapture invalid
            terminalEmit "Invalid or oversized draft capture; use /draft-end or /draft-abort"
        } elseif {$draftCapture eq "idle"} {
            terminalEmit $inputInvalid
            incr rejected; set status 2
        }
        continue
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
            terminalEmit "Draft capture discarded"
        } elseif {$prompt eq "/draft-end"} {
            if {$draftCapture eq "invalid"} {
                terminalEmit "Draft capture rejected; no draft staged"
            } elseif {$draft eq ""} {
                terminalEmit "No draft staged"
            } else {
                set draftOriginal $draft
                terminalEmit "Draft staged: $draftBytes UTF-8 bytes"
            }
            set draftCapture idle
        } elseif {$draftCapture eq "collecting"} {
            lassign [::agent::terminalDraftLinePlan $draftBytes $draftLines $prompt] state next content
            if {$state ne "ready"} {
                set draft {}
                set draftCapture invalid
                terminalEmit "Invalid or oversized draft capture; use /draft-end or /draft-abort"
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
        if {$draft ne ""} {terminalEmit "Unsent draft discarded"}
        break
    }
    if {$prompt eq ""} continue
    if {[regexp {^/workspace(?:[ \t-]|$)} $prompt]} {
        set tuiNoticeOnly 1
        set usage "Usage: /workspace root PATH|list ?REL_DIR?|preview REL_FILE|find LITERAL|find-next|goto ROW|clear"
        if {!$tui} {
            terminalEmit "Use --tui for workspace views or native agent --workspace"
        } elseif {![regexp {^/workspace[ \t]+(.*)$} $prompt -> args] ||
            [catch {llength $args} count] || $count<1 || $count>2} {
            terminalEmit $usage
        } else {
            lassign $args action relative
            if {($action in {find goto} && $count==2) || ($action eq "find-next" && $count==1)} {
                if {$tuiPreviewMode ne "workspace" || $tuiWorkspaceSnapshot eq {}} {
                    terminalEmit "Select a visible workspace preview first"
                } else {
                    set text [dict get $tuiWorkspaceSnapshot text]
                    if {$action eq "goto"} {
                        if {[catch {::agent::workspaceGoto $text $relative} location]} {
                            terminalEmit $location
                        } else {
                            set tuiPreviewOffset [dict get $location row]
                            set tuiPreviewColumn 0
                            terminalEmit "Workspace row [expr {$tuiPreviewOffset+1}]"
                        }
                    } elseif {$action eq "find-next" && $tuiWorkspaceHit eq {}} {
                        terminalEmit "Search workspace first: /workspace find LITERAL"
                    } else {
                        set query $relative; set start 0
                        if {$action eq "find-next"} {
                            set query $tuiWorkspaceQuery
                            set start [expr {[dict get $tuiWorkspaceHit index]+[string length $query]}]
                        }
                        if {[catch {::agent::workspaceFind $text $query $start} location]} {
                            terminalEmit $location
                        } elseif {$location eq {}} {
                            terminalEmit "No further match in workspace snapshot"
                        } else {
                            set tuiWorkspaceQuery $query; set tuiWorkspaceHit $location
                            set tuiPreviewOffset [dict get $location row]
                            set tuiPreviewColumn [dict get $location column]
                            terminalEmit "Workspace match at row [expr {$tuiPreviewOffset+1}]"
                        }
                    }
                }
            } elseif {$action eq "clear" && $count==1} {
                set tuiWorkspaceRoot {}; set tuiWorkspaceSnapshot {}
                set tuiWorkspaceQuery {}; set tuiWorkspaceHit {}
                if {$tuiPreviewMode eq "workspace"} {
                    selectTuiPreview follow
                } elseif {$tuiPreviewMode eq "off" && $tuiPreviewSaved eq "workspace"} {
                    set tuiPreviewSaved follow
                    set tuiPreviewOffset 0; set tuiPreviewColumn 0
                }
                terminalEmit "Workspace selection cleared"
            } elseif {$action eq "root" && $count==2} {
                if {[catch {::agent::workspaceSnapshot $exe list $relative} snapshot]} {
                    terminalEmit $snapshot
                } else {
                    set tuiWorkspaceRoot $relative; set tuiWorkspaceSnapshot $snapshot
                    set tuiWorkspaceQuery {}; set tuiWorkspaceHit {}
                    selectTuiPreview workspace
                    terminalEmit "Workspace root selected (read-only)"
                }
            } elseif {$action in {list preview} && ($action eq "list" || $count==2)} {
                if {$tuiWorkspaceRoot eq {}} {
                    terminalEmit "Select a workspace root first"
                } elseif {[catch {::agent::workspaceSnapshot $exe $action $tuiWorkspaceRoot $relative} snapshot]} {
                    terminalEmit $snapshot
                } else {
                    set tuiWorkspaceSnapshot $snapshot
                    set tuiWorkspaceQuery {}; set tuiWorkspaceHit {}
                    selectTuiPreview workspace
                    terminalEmit "Workspace view pinned (read-only)"
                }
            } else {terminalEmit $usage}
        }
        continue
    }
    if {$tui && [string match /preview-* $prompt]} {
        set tuiNoticeOnly 1
        terminalEmit "Unknown preview command; use /preview"
        continue
    }
    if {$tui && [regexp {^/preview(?:[ \t]|$)} $prompt]} {
        set tuiNoticeOnly 1
        set arg [string trim [string range $prompt 8 end]]
        switch -- $arg {
            {} {toggleTuiPreview}
            off {hideTuiPreview}
            follow - draft - follow-output {selectTuiPreview $arg}
            output {set tuiPreviewOutput $tuiLastOutput; selectTuiPreview output}
            info {
                if {[selectedTuiFile]} {terminalEmit [::agent::tui::fileInfo $tuiPreviewFile]} else {terminalEmit "Preview mode: $tuiPreviewMode"}
            }
            refresh {
                if {![selectedTuiFile]} {
                    terminalEmit "Select a file first: /preview file PATH"
                } elseif {[catch {::agent::tui::fileSnapshot [dict get $tuiPreviewFile path]} snapshot]} {
                    terminalEmit "File preview refresh refused: [safeText $snapshot]; previous snapshot retained"
                } else {
                    set tuiPreviewFile $snapshot
                    set tuiFileQuery {}; set tuiFileHit {}
                    set tuiPreviewOffset [::agent::tui::previewStep $tuiPreviewOffset 0 [::agent::tui::filePage $snapshot 0]]
                    set tuiPreviewColumn [::agent::tui::previewColumnStep $tuiPreviewColumn 0 [::agent::tui::filePage $snapshot $tuiPreviewOffset]]
                    terminalEmit [::agent::tui::fileInfo $snapshot]
                }
            }
            find-next {
                if {$tuiPreviewMode ne "file" || $tuiFileHit eq {}} {
                    terminalEmit "Search a visible file preview first: /preview find LITERAL"
                } else {
                    set hit [::agent::tui::fileFind $tuiPreviewFile $tuiFileQuery $tuiFileHit]
                    if {$hit eq {}} {
                        terminalEmit "No further match in file snapshot"
                    } else {
                        set tuiFileHit $hit
                        lassign $hit tuiPreviewOffset tuiPreviewColumn
                        terminalEmit "File match at line [expr {$tuiPreviewOffset+1}]"
                    }
                }
            }
            next - prev - left - right {scrollTuiPreview $arg}
            default {
                if {[regexp {^line ([0-9]+)$} $arg -> number] &&
                    ![catch {::agent::terminalTranscriptLine [::agent::transcriptLineCount $transcript] $number} line]} {
                    set tuiPreviewPin [expr {$bookmarkBase+$discarded+$line}]
                    selectTuiPreview line
                } elseif {[regexp {^goto(?:[ \t]|$)} $arg]} {
                    if {$tuiPreviewMode ne "file"} {
                        terminalEmit "Select a visible file preview first: /preview file PATH"
                    } elseif {[catch {::agent::tui::fileGoto $tuiPreviewFile [string trim [string range $arg 4 end]]} row]} {
                        terminalEmit $row
                    } else {
                        set tuiPreviewOffset $row; set tuiPreviewColumn 0
                        terminalEmit "File line [expr {$row+1}]"
                    }
                } elseif {[regexp {^find(?:[ \t]|$)} $arg]} {
                    if {$tuiPreviewMode ne "file"} {
                        terminalEmit "Select a visible file preview first: /preview file PATH"
                    } elseif {[catch {::agent::tui::fileArgument [string trim [string range $arg 4 end]]} query]} {
                        terminalEmit "Usage: /preview find LITERAL (one literal Tcl list element)"
                    } elseif {[catch {::agent::tui::fileFind $tuiPreviewFile $query} hit]} {
                        terminalEmit $hit
                    } elseif {$hit eq {}} {
                        terminalEmit "No match in file snapshot"
                    } else {
                        set tuiFileQuery $query; set tuiFileHit $hit
                        lassign $hit tuiPreviewOffset tuiPreviewColumn
                        terminalEmit "File match at line [expr {$tuiPreviewOffset+1}]"
                    }
                } elseif {[regexp {^file(?:[ \t]|$)} $arg]} {
                    if {[catch {::agent::tui::fileArgument [string trim [string range $arg 4 end]]} path]} {
                        terminalEmit $path
                    } elseif {[catch {::agent::tui::fileSnapshot $path} snapshot]} {
                        terminalEmit "File preview refused: [safeText $snapshot]; previous preview retained"
                    } else {
                        set tuiPreviewFile $snapshot
                        selectTuiPreview file
                        terminalEmit [::agent::tui::fileInfo $snapshot]
                    }
                } else {terminalEmit "Usage: /preview ?follow|draft|output|follow-output|line N|file PATH|refresh|info|goto LINE|find LITERAL|find-next|next|prev|left|right|off?"}
            }
        }
        continue
    }
    if {$tui && ([regexp {^/compact(?:[ \t]|$)} $prompt] || [string match /compact-* $prompt])} {
        set tuiNoticeOnly 1
        set arg [string trim [string range $prompt 8 end]]
        switch -- $arg {
            {} {set tuiCompact [expr {!$tuiCompact}]}
            on {set tuiCompact 1}
            off {set tuiCompact 0}
            default {terminalEmit "Usage: /compact ?on|off?"}
        }
        continue
    }
    if {$prompt eq "/help"} {
        if {$tui} {terminalEmit "Workspace: /workspace root PATH|list ?REL_DIR?|preview REL_FILE|find LITERAL|find-next|goto ROW|clear (literal Tcl list elements)"}
        if {$tui} {terminalEmit "TUI preview: /preview (toggle), /preview follow|draft|output|follow-output|line N|file PATH|refresh|info|goto LINE|find LITERAL|find-next|next|prev|left|right|off; /compact ?on|off?"}
        terminalEmit "Local commands: /help, /status, /quit, /transcript, /transcript-info, /transcript-clear, /transcript-find LITERAL, /transcript-find-context LITERAL, /transcript-save PATH"
        terminalEmit "Read a numbered transcript page (up to 40 lines): /transcript-page ?LINE?, /transcript-prev, /transcript-next, /transcript-tail"
        terminalEmit "View or export exact retained rows: /transcript-show-lines FIRST LAST, /transcript-save-lines FIRST LAST PATH"
        terminalEmit "Stage exact retained rows for review (never sends): /transcript-stage-lines FIRST LAST"
        terminalEmit "Transcript bookmarks: /transcript-bookmark ?LINE?, /transcript-bookmarks, /transcript-bookmark-go ID, /transcript-unbookmark ID, /transcript-bookmarks-clear"
        terminalEmit "Local multiline draft: /draft-begin, /draft-end, /draft-abort, /draft-show, /draft-info, /draft-send, /draft-discard"
        terminalEmit "Draft files: /draft-load PATH, /draft-save PATH (new file only). Draft commands never send except /draft-send."
        terminalEmit "Insert an exact UTF-8 file locally: /draft-insert-file BEFORE PATH (literal Tcl list elements)"
        terminalEmit "Draft editing: /draft-find LITERAL, /draft-replace-all QUERY REPLACEMENT (two Tcl list elements, never evaluated)."
        terminalEmit "Draft line editing: /draft-replace-line LINE TEXT, /draft-insert-line LINE TEXT, /draft-delete-line LINE, /draft-append-line TEXT (literal Tcl list elements)."
        terminalEmit "Draft range editing: /draft-delete-lines FIRST LAST, /draft-move-lines FIRST LAST BEFORE, /draft-copy-lines FIRST LAST BEFORE (original row numbers; one past the last row = EOF)."
        terminalEmit "Read-only range extraction: /draft-show-lines FIRST LAST, /draft-save-lines FIRST LAST PATH (new file only; literal Tcl list elements)."
        terminalEmit "Replace within original rows: /draft-replace-in-lines FIRST LAST QUERY REPLACEMENT (case-sensitive, one line per match)."
        terminalEmit "Draft history: /draft-undo, /draft-redo (up to 32 changes / 4 MiB per direction, never sends)."
        terminalEmit "Draft line endings: /draft-eol lf|crlf (one undo step, never sends)."
        terminalEmit "Draft review: /draft-changes (compare against initial stage, no requests)."
        terminalEmit "Restore staged original: /draft-restore (one local undo step, never sends)."
        terminalEmit "Row ordering: /draft-order-lines FIRST LAST ascending|descending|reverse (literal, case-sensitive)."
        terminalEmit "Filter selected rows: /draft-filter-lines FIRST LAST keep|drop|unique|nonblank TEXT."
        terminalEmit "Preview without editing: /draft-filter-preview FIRST LAST keep|drop|unique|nonblank TEXT."
        terminalEmit "Join/split selected rows: /draft-reshape-lines FIRST LAST join|split-lf|split-crlf DELIMITER."
        terminalEmit "Add/remove literal row prefix or suffix: /draft-affix-lines FIRST LAST add-prefix|remove-prefix|add-suffix|remove-suffix TEXT."
        terminalEmit "Convert leading tab stops: /draft-tab-lines FIRST LAST spaces|tabs WIDTH (1..16)."
        terminalEmit "Trim trailing spaces and tabs: /draft-trim-lines FIRST LAST."
        terminalEmit "Row indentation: /draft-indent-lines FIRST LAST WIDTH, /draft-unindent-lines FIRST LAST WIDTH (1..16 exact spaces)."
        if {$sessionEnabled} {
            terminalEmit "Native session mode: /session-new, /session-info, /session-save PATH, /session-resume PATH, /session-model MODEL (empty session only)."
            terminalEmit "Read-only history: /session-history, /session-turn N user|assistant ?PAGE?, /session-preview PATH, /session-current."
            terminalEmit "Each explicit prompt sends retained complete turns; transcript clear only changes the display."
        } else {
            terminalEmit "Each ordinary prompt starts an independent request; this frontend does not keep conversation history."
            terminalEmit "The local transcript retains only successful displayed exchanges for this session; it is never automatically sent with a request."
        }
        continue
    }
    if {$prompt eq "/status"} {
        terminalEmit "[::agent::sessionCounts $completed $failed $rejected]; exit status so far: $status"
        if {$sessionEnabled} {terminalEmit [::agent::session::summary $sessionState]} elseif {$tui} {terminalEmit "Token usage unavailable (independent one-shot frontend requests)"}
        continue
    }
    if {[string match /session-* $prompt]} {
        if {!$sessionEnabled} {terminalEmit "Native session commands require --session";continue}
        if {$tui} {set tuiNoticeOnly 1}
        if {![regexp {^/session-(new|info|save|resume|model|history|turn|preview|current)(?:[ \t]+(.*))?$} $prompt -> action arg]} {
            terminalEmit "Usage: /session-new|info|save PATH|resume PATH|model MODEL|history|turn N ROLE ?PAGE?|preview PATH|current";continue
        }
        if {$action in {new info history current} && $arg ne {}} {
            terminalEmit "Usage: /session-$action";continue
        }
        if {$action in {save resume model preview}} {
            # One Tcl list element permits literal spaces and punctuation;
            # never evaluate or execute it.
            if {[catch {llength $arg} n] || $n!=1 || [lindex $arg 0] eq {}} {
                terminalEmit "Usage: /session-$action VALUE (one literal list element)";continue
            }
            set arg [lindex $arg 0]
        }
        switch -- $action {
            new {
                set sessionState [::agent::session::empty]
                resetTerminalArchiveView
                incr bookmarkBase [expr {$discarded+[::agent::transcriptLineCount $transcript]}]
                set transcript {};set discarded 0;set transcriptPageAnchor 0;set transcriptBookmarks {}
                set tuiLastOutput {};set tuiPreviewOutput {}
                terminalEmit "New session; draft retained"
            }
            info {terminalEmit "Model: [safeText $model]";terminalEmit [::agent::session::summary $sessionState]}
            history {showTerminalArchiveHistory}
            turn {
                if {[catch {llength $arg} n] || $n ni {2 3}} {
                    terminalEmit "Usage: /session-turn N user|assistant ?PAGE?"
                } else {showTerminalArchiveTurn {*}$arg}
            }
            preview {
                if {[catch {::agent::session::readArchive $exe $provider $model $arg} state]} {
                    terminalEmit "Archive preview refused (invalid or provider/model differs)";continue
                }
                resetTerminalArchiveView
                set sessionArchiveView $state
                showTerminalArchiveHistory
            }
            current {
                resetTerminalArchiveView
                terminalEmit "Viewing current session history"
            }
            save {
                if {[catch {::agent::session::saveArchive $sessionState $arg}]} {
                    terminalEmit "Session save refused or failed (new file only)"
                } else {terminalEmit "Session archive saved (private conversation)"}
            }
            resume {
                if {[dict get $sessionState turns]} {terminalEmit "Resume requires an empty session";continue}
                if {[catch {
                    set next [::agent::session::readArchive $exe $provider $model $arg]
                    set rows [::agent::session::archiveTranscriptRows $next]
                }]} {
                    terminalEmit "Resume refused (invalid archive or provider/model differs)";continue
                }
                set sessionState $next
                resetTerminalArchiveView
                incr bookmarkBase [expr {$discarded+[::agent::transcriptLineCount $transcript]}]
                set transcript {};set discarded 0;set transcriptPageAnchor 0;set transcriptBookmarks {}
                set tuiLastOutput {};set tuiPreviewOutput {}
                foreach row $rows {append transcript [lindex $row 1]}
                lassign [::agent::trimTerminalTranscript $transcript 2000 4194304] transcript discarded
                if {!$tui && $transcript ne {}} {terminalEmit -nonewline $transcript}
                terminalEmit "Session resumed locally: [dict get $next turns] turns; included in next explicit Send"
            }
            model {
                if {[dict get $sessionState turns] || ![::agent::session::modelValid $arg]} {
                    terminalEmit "Model selection requires an empty session and nonempty model ID";continue
                }
                set model $arg
                set sessionState [::agent::session::empty]
                resetTerminalArchiveView
                terminalEmit "Model selected locally: [safeText $model]"
            }
        }
        continue
    }
    if {$prompt eq "/transcript"} {
        if {$transcript eq ""} {
            terminalEmit "No retained transcript"
        } else {
            terminalEmit -nonewline $transcript
        }
        continue
    }
    if {$prompt eq "/transcript-info"} {
        terminalEmit [::agent::transcriptSummary $transcript]
        terminalEmit "Older lines discarded: $discarded"
        continue
    }
    if {$prompt eq "/transcript-clear"} {
        incr bookmarkBase [expr {$discarded + [::agent::transcriptLineCount $transcript]}]
        set transcript {}
        set discarded 0
        set transcriptPageAnchor 0
        set transcriptBookmarks {}
        terminalEmit "Transcript cleared"
        if {$sessionEnabled} {terminalEmit "Native context retained; /session-new resets it"}
        continue
    }
    if {[regexp {^/transcript-(bookmark|bookmarks|bookmark-go|unbookmark|bookmarks-clear)([ \t]|$)} $prompt -> action]} {
        set arg [string trim [string range $prompt [string length "/transcript-$action"] end] " \t"]
        set total [::agent::transcriptLineCount $transcript]
        set bookmarkDiscarded [expr {$bookmarkBase + $discarded}]
        if {$action in {bookmarks bookmarks-clear} && $arg ne ""} {
            terminalEmit "Usage: /transcript-$action"
            continue
        }
        switch -- $action {
            bookmark {
                if {[catch {::agent::terminalBookmarkLine $total $discarded $transcriptPageAnchor $arg} line]} {
                    terminalEmit $line
                    continue
                }
                lassign [::agent::transcriptBookmarkEdit $transcriptBookmarks $bookmarkDiscarded $total $line add] transcriptBookmarks outcome
                set id [expr {$bookmarkDiscarded + $line}]
                switch -- $outcome {
                    added {terminalEmit "Bookmark $id added at retained line $line"}
                    exists {terminalEmit "Bookmark $id already exists at retained line $line"}
                    full {terminalEmit "Transcript bookmark limit is 32"}
                    default {terminalEmit "No retained transcript"}
                }
            }
            bookmarks {
                set transcriptBookmarks [::agent::transcriptBookmarkPositions $transcriptBookmarks $bookmarkDiscarded $total]
                if {$transcriptBookmarks eq {}} {terminalEmit "No transcript bookmarks"}
                foreach id $transcriptBookmarks {
                    terminalEmit "Bookmark $id: retained line [expr {$id - $bookmarkDiscarded}]"
                }
            }
            bookmarks-clear {
                set transcriptBookmarks {}
                terminalEmit "Transcript bookmarks cleared"
            }
            bookmark-go - unbookmark {
                if {[catch {::agent::terminalBookmarkId $arg} id]} {
                    terminalEmit $id
                    continue
                }
                set line [::agent::transcriptBookmarkLine $transcriptBookmarks $bookmarkDiscarded $total $id]
                if {!$line} {
                    terminalEmit "No retained bookmark with ID $id"
                    continue
                }
                if {$action eq "bookmark-go"} {
                    set transcriptPageAnchor [showTranscriptPage [::agent::terminalTranscriptPage $transcript $discarded $transcriptPageAnchor jump $line]]
                } else {
                    lassign [::agent::transcriptBookmarkEdit $transcriptBookmarks $bookmarkDiscarded $total $line remove] transcriptBookmarks outcome
                    terminalEmit "Bookmark $id removed"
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
            terminalEmit "Usage: /transcript-$action"
            continue
        }
        if {[catch {
            ::agent::terminalTranscriptPage $transcript $discarded $transcriptPageAnchor $action $arg
        } result]} {
            terminalEmit $result
            continue
        }
        set transcriptPageAnchor [showTranscriptPage $result]
        continue
    }
    if {[regexp {^/transcript-find-context([ \t]|$)} $prompt]} {
        set query [string range $prompt [string length "/transcript-find-context "] end]
        if {$query eq ""} {
            terminalEmit "Usage: /transcript-find-context LITERAL"
        } else {
            lassign [::agent::terminalTranscriptContext $transcript $query] groups count more
            if {!$count} {terminalEmit "No transcript matches"}
            set separator 0
            foreach group $groups {
                if {$separator} {terminalEmit "--"}
                set separator 1
                foreach row $group {
                    lassign $row number selected line
                    set mark [expr {$selected ? "*" : " "}]
                    terminalEmit "$number: $mark $line"
                }
            }
            if {$more} {terminalEmit "Only first 100 matching lines marked; context can contain later occurrences"}
        }
        continue
    }
    if {$prompt eq "/transcript-find" || [string first "/transcript-find " $prompt] == 0} {
        set query [string range $prompt [string length "/transcript-find "] end]
        if {$query eq ""} {
            terminalEmit "Usage: /transcript-find LITERAL"
        } else {
            lassign [::agent::terminalTranscriptFind $transcript $query 100] rows more
            if {$rows eq {}} {terminalEmit "No transcript matches"}
            foreach row $rows {
                lassign $row number line
                terminalEmit "$number: $line"
            }
            if {$more} {terminalEmit "Only first 100 matching lines shown"}
        }
        continue
    }
    if {[regexp {^/transcript-stage-lines([ \t]|$)} $prompt]} {
        set args [string trimleft [string range $prompt [string length "/transcript-stage-lines"] end] " \t"]
        if {![regexp {^([0-9]+)[ \t]+([0-9]+)$} $args -> first last]} {
            terminalEmit "Usage: /transcript-stage-lines FIRST LAST"
        } elseif {[catch {::agent::transcriptRangeText $transcript $first $last} selected]} {
            terminalEmit $selected
        } else {
            lassign [::agent::transcriptDraftPlan $selected $draft] state staged
            switch -- $state {
                ready {
                    set draft $staged
                    set draftOriginal $draft
                    set draftUndo {}
                    set draftRedo {}
                    terminalEmit "Transcript excerpt staged; /draft-show to review, /draft-send explicitly sends"
                }
                occupied {terminalEmit "Draft already staged; send or discard it first"}
                default {terminalEmit "Cannot stage empty, invalid or oversized transcript excerpt"}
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
            terminalEmit "Usage: $usage"
        } elseif {[catch {::agent::transcriptRangeText $transcript $first $last} selected]} {
            terminalEmit $selected
        } elseif {$action eq "save-lines"} {
            if {[catch {::agent::writeNewTranscript $path $selected}]} {
                terminalEmit stderr "Unable to save transcript to a new file"
            } else {
                terminalEmit "Transcript range saved"
            }
        } else {
            set number [::agent::terminalTranscriptLine [::agent::transcriptLineCount $transcript] $first]
            set lines [split $selected "\n"]
            if {[string index $selected end] eq "\n"} {set lines [lrange $lines 0 end-1]}
            foreach row $lines {
                terminalEmit "$number: $row"
                incr number
            }
        }
        continue
    }
    if {$prompt eq "/transcript-save" || [string first "/transcript-save " $prompt] == 0} {
        set path [string range $prompt [string length "/transcript-save "] end]
        if {$path eq ""} {
            terminalEmit "Usage: /transcript-save PATH"
        } elseif {$transcript eq ""} {
            terminalEmit "No retained transcript"
        } elseif {[catch {::agent::writeNewTranscript $path $transcript}]} {
            terminalEmit stderr "Unable to save transcript to a new file"
        } else {
            terminalEmit "Transcript saved"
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
            if {$arg eq ""} {terminalEmit "Usage: /draft-$action PATH"; continue}
        } elseif {$action eq "insert-file"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 2} {
                terminalEmit "Usage: /draft-insert-file BEFORE PATH"
                continue
            }
        } elseif {$action eq "find"} {
            if {$arg eq ""} {terminalEmit "Usage: /draft-find LITERAL"; continue}
        } elseif {$action eq "eol"} {
            if {$arg ni {lf crlf}} {terminalEmit "Usage: /draft-eol lf|crlf"; continue}
        } elseif {$action eq "order-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 3} {
                terminalEmit "Usage: /draft-order-lines FIRST LAST ascending|descending|reverse"
                continue
            }
        } elseif {$action in {filter-lines filter-preview}} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                terminalEmit "Usage: /draft-$action FIRST LAST keep|drop|unique|nonblank TEXT"
                continue
            }
        } elseif {$action eq "reshape-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                terminalEmit "Usage: /draft-reshape-lines FIRST LAST join|split-lf|split-crlf DELIMITER"
                continue
            }
        } elseif {$action eq "affix-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                terminalEmit "Usage: /draft-affix-lines FIRST LAST add-prefix|remove-prefix|add-suffix|remove-suffix TEXT"
                continue
            }
        } elseif {$action eq "tab-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                terminalEmit "Usage: /draft-tab-lines FIRST LAST spaces|tabs WIDTH"
                continue
            }
        } elseif {$action eq "trim-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 2} {
                terminalEmit "Usage: /draft-trim-lines FIRST LAST"
                continue
            }
        } elseif {$action in {indent-lines unindent-lines}} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 3} {
                terminalEmit "Usage: /draft-$action FIRST LAST WIDTH"
                continue
            }
        } elseif {$action eq "replace-in-lines"} {
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != 4} {
                terminalEmit "Usage: /draft-replace-in-lines FIRST LAST QUERY REPLACEMENT"
                continue
            }
        } elseif {$action in {show-lines save-lines}} {
            set expected [expr {$action eq "show-lines" ? 2 : 3}]
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != $expected} {
                terminalEmit "Usage: /draft-$action FIRST LAST[expr {$action eq "save-lines" ? " PATH" : ""}]"
                continue
            }
        } elseif {$action in {delete-lines move-lines copy-lines}} {
            set expected [expr {$action eq "delete-lines" ? 2 : 3}]
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != $expected} {
                if {$action eq "delete-lines"} {
                    terminalEmit "Usage: /draft-delete-lines FIRST LAST"
                } else {
                    terminalEmit "Usage: /draft-$action FIRST LAST BEFORE"
                }
                continue
            }
        } elseif {$action in {replace-all replace-line insert-line delete-line append-line}} {
            set expected [expr {$action in {delete-line append-line} ? 1 : 2}]
            if {[string length $arg] > 32768 || [catch {llength $arg} argCount] || $argCount != $expected} {
                if {$action eq "replace-all"} {
                    terminalEmit "Usage: /draft-replace-all QUERY REPLACEMENT"
                } elseif {$action eq "delete-line"} {
                    terminalEmit "Usage: /draft-delete-line LINE"
                } elseif {$action eq "append-line"} {
                    terminalEmit "Usage: /draft-append-line TEXT"
                } else {
                    terminalEmit "Usage: /draft-$action LINE TEXT"
                }
                continue
            }
        } elseif {$separator ne ""} {
            terminalEmit "Usage: /draft-$action"
            continue
        }
        switch -- $action {
            begin {
                if {$draft ne ""} {
                    terminalEmit "Draft already staged; send or discard it first"
                } else {
                    set draftOriginal {}
                    set draftUndo {}
                    set draftRedo {}
                    set draftCapture collecting
                    set draftBytes 0
                    set draftLines 0
                    terminalEmit "Enter literal lines; /draft-end stages, /draft-abort discards. Escape either delimiter with an extra slash."
                }
            }
            end - abort {
                terminalEmit "No active draft capture"
            }
            show {
                if {$draft eq ""} {terminalEmit "No staged draft"} else {terminalEmit -nonewline [::agent::withFinalNewline [safeText $draft]]}
            }
            info {
                if {$draft eq ""} {terminalEmit "No staged draft"} else {terminalEmit [::agent::terminalDraftSummary $draft]}
            }
            changes {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign [::agent::draftComparison $draftOriginal $draft] state oldRange newRange report
                    if {$state eq "ready"} {terminalEmit $report} else {terminalEmit "Cannot review invalid or oversized draft"}
                }
            }
            restore {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } elseif {$draftOriginal eq ""} {
                    terminalEmit "No original staged snapshot"
                } else {
                    lassign [::agent::draftRestorePlan $draftOriginal $draft] state next
                    switch -- $state {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Original draft restored; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Cannot restore invalid original draft; draft retained"}
                    }
                }
            }
            discard {
                set draft {}
                set draftOriginal {}
                set draftUndo {}
                set draftRedo {}
                terminalEmit "Staged draft discarded"
            }
            load {
                if {$draft ne ""} {
                    terminalEmit "Draft already staged; send or discard it first"
                } elseif {[catch {::agent::readDraftFile $arg} loaded]} {
                    terminalEmit "Unable to load valid UTF-8 draft within byte limit"
                } elseif {$loaded eq ""} {
                    terminalEmit "Draft file is empty"
                } else {
                    set draft $loaded
                    set draftOriginal $draft
                    set draftUndo {}
                    set draftRedo {}
                    terminalEmit "Draft staged: [::agent::utf8Bytes $draft] UTF-8 bytes"
                }
            }
            insert-file {
                lassign $arg before path
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } elseif {[catch {::agent::draftFileInsertionOffset $draft $before}]} {
                    terminalEmit "Draft insertion row invalid; draft retained"
                } elseif {[catch {::agent::readDraftFile $path} content]} {
                    terminalEmit "Unable to insert valid UTF-8 text file within byte limit; draft retained"
                } else {
                    lassign [::agent::draftFileInsertAtRow $draft $before $content] result next
                    if {$result eq "ready"} {
                        set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                        set draftRedo {}
                        set draft $next
                        terminalEmit "Text file inserted into staged draft; review before /draft-send"
                    } else {
                        terminalEmit "Draft file insertion refused ($result); draft retained"
                    }
                }
            }
            save {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } elseif {[catch {::agent::writeNewDraftFile $arg $draft}]} {
                    terminalEmit "Unable to save draft to a new file"
                } else {
                    terminalEmit "Draft copy saved"
                }
            }
            find {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } elseif {[string first "\u0000" $arg] >= 0 ||
                    [::agent::draftFindState $arg $draft] ne "ready"} {
                    terminalEmit "Invalid or oversized draft query"
                } else {
                    lassign [::agent::terminalTranscriptFind $draft $arg 100] rows more
                    if {$rows eq {}} {terminalEmit "No draft matches"}
                    foreach row $rows {
                        lassign $row number line
                        terminalEmit "$number: [safeText $line]"
                    }
                    if {$more} {terminalEmit "Only first 100 matching lines shown"}
                }
            }
            replace-all {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg query replacement
                    lassign [::agent::terminalDraftReplaceAll $draft $query $replacement] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Replaced $count literal matches; draft staged"
                        }
                        missing - unchanged {terminalEmit "No draft changes"}
                        empty-result {terminalEmit "Replacement would empty draft; use /draft-discard"}
                        default {terminalEmit "Draft replacement refused ($result); draft retained"}
                    }
                }
            }
            replace-line {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg number replacement
                    lassign [::agent::terminalDraftReplaceLine $draft $number $replacement] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Replaced line $number; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        missing {terminalEmit "Draft line not found"}
                        empty-result {terminalEmit "Replacement would empty draft; use /draft-discard"}
                        default {terminalEmit "Draft line replacement refused ($result); draft retained"}
                    }
                }
            }
            insert-line - delete-line - append-line {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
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
                            terminalEmit "Draft line edit staged"
                        }
                        missing {terminalEmit "Draft line not found"}
                        empty-result {terminalEmit "Edit would empty draft; use /draft-discard"}
                        default {terminalEmit "Draft line edit refused ($result); draft retained"}
                    }
                }
            }
            order-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last mode
                    lassign [::agent::draftRangeOrder $draft $first $last $mode] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Ordered $count draft rows; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft row ordering refused ($result); draft retained"}
                    }
                }
            }
            filter-lines - filter-preview {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last mode query
                    lassign [::agent::draftRangeFilter $draft $first $last $mode $query] result count next
                    switch -- $result {
                        ready {
                            if {$action eq "filter-preview"} {
                                terminalEmit "Would remove $count draft rows; no changes made"
                            } else {
                                set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                                set draftRedo {}
                                set draft $next
                                terminalEmit "Removed $count draft rows; draft staged"
                            }
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft filter refused ($result); draft retained"}
                    }
                }
            }
            reshape-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last mode delimiter
                    lassign [::agent::draftRangeReshape $draft $first $last $mode $delimiter] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Changed $count draft row boundaries; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft reshape refused ($result); draft retained"}
                    }
                }
            }
            affix-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last mode affix
                    lassign [::agent::draftRangeAffix $draft $first $last $mode $affix] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Changed affix on $count draft rows; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft affix refused ($result); draft retained"}
                    }
                }
            }
            tab-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last mode width
                    lassign [::agent::draftRangeTabs $draft $first $last $mode $width] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Converted indentation on $count draft rows; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft tab conversion refused ($result); draft retained"}
                    }
                }
            }
            trim-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last
                    lassign [::agent::draftRangeTrim $draft $first $last] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Trimmed $count draft rows; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft row trim refused ($result); draft retained"}
                    }
                }
            }
            indent-lines - unindent-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last width
                    set mode [expr {$action eq "indent-lines" ? "indent" : "unindent"}]
                    lassign [::agent::draftRangeIndent $draft $first $last $mode $width] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "[string totitle $mode]ed $count draft rows; draft staged"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft row indentation refused ($result); draft retained"}
                    }
                }
            }
            replace-in-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last query replacement
                    lassign [::agent::draftRangeReplace $draft $first $last $query $replacement] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Replaced $count literal matches in selected rows; draft staged"
                        }
                        missing - unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft range replacement refused ($result); draft retained"}
                    }
                }
            }
            show-lines - save-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last path
                    lassign [::agent::draftRangeExtract $draft $first $last] result count content
                    if {$result ne "ready"} {
                        terminalEmit "Draft range extraction refused ($result); draft retained"
                    } elseif {$action eq "show-lines"} {
                        terminalEmit "Draft rows $first-$last: [::agent::utf8Bytes $content] UTF-8 bytes"
                        terminalEmit -nonewline [::agent::withFinalNewline [safeText $content]]
                    } elseif {[catch {::agent::writeNewDraftFile $path $content}]} {
                        terminalEmit "Unable to save draft range to a new file"
                    } else {
                        terminalEmit "Draft range saved ($count rows)"
                    }
                }
            }
            delete-lines - move-lines - copy-lines {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign $arg first last before
                    set operation [string range $action 0 end-6]
                    lassign [::agent::terminalDraftRangeEdit $draft $operation $first $last $before] result count next
                    switch -- $result {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Draft range edit staged ($count lines)"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        missing {terminalEmit "Draft line not found"}
                        empty-result {terminalEmit "Edit would empty draft; use /draft-discard"}
                        default {terminalEmit "Draft range edit refused ($result); draft retained"}
                    }
                }
            }
            eol {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } else {
                    lassign [::agent::draftEolPlan $draft $arg] state next
                    switch -- $state {
                        ready {
                            set draftUndo [::agent::draftHistoryPush $draftUndo $draft]
                            set draftRedo {}
                            set draft $next
                            terminalEmit "Draft line endings converted to [string toupper $arg]"
                        }
                        unchanged {terminalEmit "No draft changes"}
                        default {terminalEmit "Draft line ending conversion refused ($state); draft retained"}
                    }
                }
            }
            undo {
                lassign [::agent::draftHistoryStep $draftUndo $draftRedo $draft] state draftUndo draftRedo draft
                if {$state eq "ready"} {
                    terminalEmit "Draft replacement undone"
                } else {
                    terminalEmit "No draft replacement to undo"
                }
            }
            redo {
                lassign [::agent::draftHistoryStep $draftRedo $draftUndo $draft] state draftRedo draftUndo draft
                if {$state eq "ready"} {
                    terminalEmit "Draft replacement redone"
                } else {
                    terminalEmit "No draft replacement to redo"
                }
            }
            send {
                if {$draft eq ""} {
                    terminalEmit "No staged draft"
                } elseif {![::agent::terminalDraftSendable $draft]} {
                    terminalEmit "Staged draft is not valid UTF-8; draft retained"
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
        terminalEmit "Unknown local draft command; use /help"
        continue
    }
    if {[::agent::utf8Bytes $prompt] > [::agent::promptByteLimit] || [string first "\u0000" $prompt] >= 0} {
        terminalEmit stderr "Invalid or oversized prompt"
        incr rejected
        set status 2
        continue
    }
    if {$sessionEnabled} {
        set requestFailed [catch {::agent::session::runTurn [list $exe $provider $url $model] $sessionState $prompt} next]
        if {!$requestFailed} {set sessionState $next;set reply [dict get $next reply]}
    } else {
        set requestFailed [catch {::agent::execUtf8 [list $exe $provider $url $model] $prompt} reply]
    }
    if {$requestFailed} {
        incr failed
        terminalEmit stderr "Request failed"
        if {$sendStaged} {terminalEmit "Staged draft retained"}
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
        terminalEmit -nonewline $displayReply
        append transcript "You: [safeText $prompt]\nAgent: $displayReply"
        lassign [::agent::trimTerminalTranscript $transcript 2000 4194304] transcript removed
        incr discarded $removed
        set transcriptBookmarks [::agent::transcriptBookmarkPositions $transcriptBookmarks [expr {$bookmarkBase + $discarded}] [::agent::transcriptLineCount $transcript]]
    }
}
} finally {
    if {$tuiKeyChannel ne {}} {
        # Closing the monitoring pipe wakes the native helper, which
        # restores the exact terminal settings before it exits.
        if {[::agent::tui::keys::closeChannel $tuiKeyChannel $tuiKeySnapshot]} {if {!$status} {set status 1}}
        set tuiKeyChannel {}
    }
}

if {$tui} {
    # No alternate screen is installed; native key input has been closed.
    puts {}
    if {$tuiNotice ne {}} {puts [safeText $tuiNotice]}
}
exit $status
