# SPDX-License-Identifier: Apache-2.0
# Measure external UTF-8 bytes, not the interpreter's internal representation.
namespace eval ::agent {}
proc ::agent::utf8Bytes {text} {
    string length [encoding convertto utf-8 $text]
}
# Prompt and reply are UTF-8 protocol data, not the host's ANSI code page.
# Anonymous tempfile channels are deleted by Tcl when their last handle
# closes; passing <@ uses the already-open handle, not a second path lookup.
proc ::agent::utf8InputChannel {text} {
    set fd [file tempfile]
    try {
        fconfigure $fd -translation binary
        puts -nonewline $fd [encoding convertto utf-8 $text]
        flush $fd
        seek $fd 0
    } on error {message options} {
        catch {close $fd}
        return -options $options $message
    }
    return $fd
}
proc ::agent::openUtf8Pipe {command input} {
    set fd [::agent::utf8InputChannel $input]
    try {
        return [open [list | {*}$command <@ $fd] r]
    } finally {close $fd}
}
proc ::agent::execUtf8 {command input {mergeError 0}} {
    set in {}
    set out {}
    try {
        set in [::agent::utf8InputChannel $input]
        set out [file tempfile]
        fconfigure $out -translation binary
        set redirects [expr {$mergeError ? [list 2>@1] : {}}]
        set rc [catch {exec -keepnewline -- {*}$command <@ $in >@ $out {*}$redirects} message options]
        seek $out 0
        # Match Tcl exec's ordinary newline translation but decode the
        # native agent's UTF-8 rather than the platform system encoding.
        fconfigure $out -encoding utf-8 -translation auto -eofchar {}
        set reply [read $out]
        if {$rc} {
            if {$mergeError && $reply ne "" && [lindex [dict get $options -errorcode] 0] eq "CHILDSTATUS"} {
                return -options $options $reply
            }
            return -options $options $message
        }
        return $reply
    } finally {
        try {
            if {$in ne ""} {close $in}
        } finally {
            if {$out ne ""} {close $out}
        }
    }
}
# Native console channels keep their platform encoding (Windows consoles
# are Tcl unicode channels; Unix tty channels expose -mode). Redirected
# terminal streams have a documented UTF-8 wire format.
proc ::agent::configureUtf8TerminalStreams {} {
    foreach fd {stdin stdout stderr} {
        if {$fd ni [chan names]} {continue}
        if {$::tcl_platform(platform) eq "windows"} {
            if {[fconfigure $fd -encoding] eq "unicode"} {continue}
        } elseif {![catch {fconfigure $fd -mode}]} {continue}
        fconfigure $fd -encoding utf-8 -eofchar {}
    }
}
# Display bounds are not request limits. Keep each native composer page
# small even when the exact editable draft is much larger.
proc ::agent::composerInlineFits {text} {
    expr {[string length $text] <= 4096 && [::agent::utf8Bytes $text] <= 4096}
}
# Tcl 8.6 may count a supplementary character as two surrogate units.
# Page boundaries must not split a valid surrogate pair.
proc ::agent::composerSafeBoundary {text index direction} {
    set n [string length $text]
    set index [expr {max(0,min($n,$index))}]
    if {$index > 0 && $index < $n} {
        scan [string index $text $index] %c next
        scan [string index $text [expr {$index-1}]] %c previous
        if {$previous >= 0xd800 && $previous <= 0xdbff &&
            $next >= 0xdc00 && $next <= 0xdfff} {
            incr index $direction
        }
    }
    return $index
}
# Return a half-open page range in the same character units as Tcl/Tk.
# 1024 units fit in at most 4096 UTF-8 bytes.
proc ::agent::composerPageSpan {text start} {
    set n [string length $text]
    if {[::agent::composerInlineFits $text]} {return [list 0 $n]}
    set start [::agent::composerSafeBoundary $text [expr {max(0,min($n-1,$start))}] -1]
    set stop [::agent::composerSafeBoundary $text [expr {min($n,$start+1024)}] -1]
    return [list $start $stop]
}
# GUI compact reading layout and the optional transcript-tool preference
# are separate; an explicitly opened search remains usable in compact mode.
proc ::agent::readingLayoutPlan {compact searchRequested showTools} {
    return [dict create reading [expr {!$compact}] \
        search [expr {!$compact || $searchRequested}] \
        tools [expr {!!$showTools}] compactStatus [expr {!!$compact}]]
}
# Make an explicitly pinned read-only context snapshot. Each page stays
# within the native display bound, without changing the original bytes.
# Construct once, not once per navigation, and never split a surrogate pair.
proc ::agent::contextPreviewPages {text} {
    if {$text eq {}} {return [list empty {}]}
    if {[::agent::utf8Bytes $text] > 1048576} {return [list over {}]}
    if {[::agent::composerInlineFits $text]} {return [list ready [list $text]]}
    set pages {}
    set n [string length $text]
    for {set start 0} {$start < $n} {set start $stop} {
        set stop [::agent::composerSafeBoundary $text [expr {min($n,$start+1024)}] -1]
        lappend pages [string range $text $start [expr {$stop-1}]]
    }
    return [list ready $pages]
}
# A successful empty reply is still a known response snapshot. A failed
# or oversized candidate cannot replace the last complete response.
proc ::agent::completedResponsePreview {text} {
    lassign [::agent::contextPreviewPages $text] status pages
    if {$status eq "over"} {return {}}
    if {$status eq "empty"} {set pages [list {}]}
    return [dict create pages $pages bytes [::agent::utf8Bytes $text]]
}
proc ::agent::composerCursorPage {text cursor {first {}} {last {}}} {
    set cursor [::agent::composerSafeBoundary $text $cursor -1]
    set right $cursor
    if {$last ne ""} {set right [expr {max($right,$last)}]}
    set start [expr {max(0,$right-1024)}]
    if {$first ne ""} {set start [expr {min($start,$first)}]}
    # Move a potential split forward here so a caret at the right edge
    # remains inside the requested page.
    return [::agent::composerPageSpan $text [::agent::composerSafeBoundary $text $start 1]]
}
proc ::agent::composerReplacePage {text start length replacement} {
    set n [string length $text]
    if {$start < 0 || $length < 0 || $start+$length > $n ||
        [::agent::composerSafeBoundary $text $start -1] != $start ||
        [::agent::composerSafeBoundary $text [expr {$start+$length}] -1] != $start+$length} {
        error "Invalid composer page range"
    }
    return "[string range $text 0 [expr {$start-1}]]$replacement[string range $text [expr {$start+$length}] end]"
}
proc ::agent::promptByteLimit {} {return 1048576}
# Terminal history stores immutable exact snapshots, newest last. Count and
# UTF-8 byte budgets bound each direction independently without truncating
# text or keeping an unreachable gap in the sequence. The original stage
# remains a separate snapshot for /draft-restore.
# Display policy only. The GUI uses this to keep very long logical lines
# bounded without changing the editable text, its byte budget or history.
proc ::agent::draftNativeLayoutPolicy {windowSystem tkVersion} {
    set tk91 [regexp {^9\.1(?:[.ab]|$)} $tkVersion]
    set windows [expr {$windowSystem eq "win32"}]
    return [list [expr {$windows || ($tk91 && $windowSystem in {x11 aqua})}] \
                 [expr {$windows || ($tk91 && $windowSystem eq "aqua")}]]
}
proc ::agent::draftHistoryLimit {} {return 32}
proc ::agent::draftHistoryByteLimit {} {return 4194304}
proc ::agent::draftHistoryPush {history text} {
    lappend history [list [::agent::utf8Bytes $text] $text]
    set bytes 0
    set kept 0
    for {set i [expr {[llength $history] - 1}]} {$i >= 0} {incr i -1} {
        incr bytes [lindex [lindex $history $i] 0]
        if {$bytes > [::agent::draftHistoryByteLimit] ||
            $kept == [::agent::draftHistoryLimit]} {break}
        incr kept
    }
    if {!$kept} {return {}}
    return [lrange $history end-[expr {$kept - 1}] end]
}
proc ::agent::draftHistoryStep {source destination current} {
    if {![llength $source]} {return [list unchanged $source $destination $current]}
    return [list ready [lrange $source 0 end-1] \
        [::agent::draftHistoryPush $destination $current] [lindex [lindex $source end] 1]]
}
# An expanded editor is a local snapshot, never a request. Explicit
# Apply is permitted only against the exact captured prompt revision.
# Bound local search to the same draft budget used by Apply and require
# a small literal query, regardless of the native widget's index units.
proc ::agent::draftFindState {query draft} {
    if {$query eq ""} {return empty}
    if {[::agent::utf8Bytes $query] > 4096} {return query}
    if {[::agent::utf8Bytes $draft] > [::agent::promptByteLimit]} {return draft}
    return ready
}
# Replace is explicit and local. Preflight every omitted/inserted byte,
# including the original match spelling, before changing any widget.
proc ::agent::draftReplaceLimit {} {return 1024}
proc ::agent::draftReplacePlan {query replacement draft matches} {
    set state [::agent::draftFindState $query $draft]
    if {$state ne "ready"} {return [list $state 0]}
    set replacementBytes [::agent::utf8Bytes $replacement]
    if {$replacementBytes > 4096} {return [list replacement 0]}
    set count [llength $matches]
    if {!$count} {return [list missing 0]}
    if {$count > [::agent::draftReplaceLimit]} {return [list count 0]}
    set bytes [::agent::utf8Bytes $draft]
    set changed 0
    foreach match $matches {
        if {![string equal -nocase $query $match]} {return [list stale 0]}
        incr bytes [expr {$replacementBytes - [::agent::utf8Bytes $match]}]
        if {$match ne $replacement} {incr changed}
    }
    if {$bytes < 0} {return [list stale 0]}
    if {$bytes > [::agent::promptByteLimit]} {return [list over 0]}
    if {!$changed} {return [list unchanged 0]}
    return [list ready $count]
}
# Tk logical lines are one-based; accept decimal spellings (including
# leading zeroes) without interpreting them as Tcl numeric literals.
# The editor's byte budget implies at most 1,048,577 logical lines.
proc ::agent::draftLineTarget {spelling total} {
    if {[string length $spelling] > 7 || ![regexp {^[0-9]+$} $spelling]} {return {}}
    set line [string trimleft $spelling 0]
    if {$line eq "" || $line > $total} {return {}}
    return "$line.0"
}
proc ::agent::draftEditPlan {captured current text currentSnapshot} {
    if {$captured != $current} {return [list stale {}]}
    if {[::agent::utf8Bytes $text] > [::agent::promptByteLimit]} {return [list over {}]}
    if {$text eq [lindex $currentSnapshot 0]} {return [list unchanged $currentSnapshot]}
    return [list apply [list $text end {} {}]]
}

# Parked drafts are independent snapshots. Never recreate a slot which
# disappeared or overwrite one whose revision changed (including ABA).
# Emptying that slot is an explicit Discard action, not an edit.
proc ::agent::parkedDraftEditPlan {captured current text snapshot} {
    if {$snapshot eq {} || $captured != $current} {return [list stale {}]}
    if {$text eq ""} {return [list empty {}]}
    return [::agent::draftEditPlan $captured $current $text $snapshot]
}
# File interchange is explicit user-selected UTF-8 only; preserve line
# endings and BOM as literal text. Tcl 8.6's conversion is permissive,
# so additionally reject illegal scalar prefixes and require exact bytes.
proc ::agent::decodeDraftFile {bytes} {
    if {[string length $bytes] > [::agent::promptByteLimit]} {
        error "Draft file exceeds prompt byte limit"
    }
    if {[string first "\x00" $bytes] >= 0 ||
        [regexp {[\xc0\xc1\xf5-\xff]|\xe0[\x80-\x9f]|\xed[\xa0-\xbf]|\xf0[\x80-\x8f]|\xf4[\x90-\xbf]} $bytes] ||
        [catch {encoding convertfrom utf-8 $bytes} text] ||
        [encoding convertto utf-8 $text] ne $bytes} {
        error "Draft file is not valid NUL-free UTF-8"
    }
    return $text
}
# File preview is explicit, read-only and independently bounded. Use a
# normalized path (never a Tcl pipeline), refuse non-regular files and
# detect ordinary replacement/growth during the snapshot. No automatic
# refresh or provider interaction occurs.
# Read only the fixed native workspace frontend. Encode user paths as
# hex so Tcl cannot treat them as process pipeline/redirection syntax.
# No Tcl filesystem fallback, even when the native helper is unavailable.
proc ::agent::workspaceSnapshot {exe operation root {relative {}}} {
    if {$::tcl_platform(platform) eq "windows"} {error "Native workspace unavailable on Windows"}
    if {$operation ni {list preview} || $root eq {} || ($operation eq "preview" && $relative eq {})} {
        error "Select a workspace root and relative path"
    }
    set resolved [auto_execok $exe]
    if {[llength $resolved]!=1} {error "Native workspace helper unavailable"}
    set executable [file normalize [lindex $resolved 0]]
    set command [list $executable --workspace-wire $operation]
    foreach path [expr {$relative eq {} ? [list $root] : [list $root $relative]}] {
        if {[string first "\u0000" $path]>=0 || [::agent::utf8Bytes $path]>4096} {
            error "Invalid workspace path"
        }
        lappend command [binary encode hex [encoding convertto utf-8 $path]]
    }
    if {[catch {open [list | {*}$command 2>@1] r} channel]} {
        error "Native workspace helper unavailable"
    }
    set limit 1048576
    set text {}; set readFailed 0
    try {
        fconfigure $channel -encoding utf-8 -translation lf -eofchar {}
        if {[catch {read $channel [expr {$limit+1}]} text]} {set readFailed 1}
    } finally {
        set failed [catch {close $channel} message options]
    }
    if {$readFailed || [::agent::utf8Bytes $text]>$limit} {error "Workspace display exceeds 1 MiB or could not be read"}
    set limited 0
    if {$failed} {
        if {![dict exists $options -errorcode]} {error "Workspace operation failed"}
        set ec [dict get $options -errorcode]
        if {$operation eq "list" && [lindex $ec 0] eq "CHILDSTATUS" && [lindex $ec 2]==3} {
            set limited 1
        } else {
            # Only known constant native diagnostics may reach the UI.
            # Do not expose partial contents, arbitrary child output or paths.
            set detail [string trimright $text "\n"]
            if {$detail in {
                {Workspace: select an absolute directory without symbolic links}
                {Workspace: use a nonempty relative path}
                {Workspace: invalid or unavailable workspace path}
                {Workspace: select a regular file of at most 1 MiB}
                {Workspace: file exceeds 1 MiB}
                {Workspace: file exceeds 20000 logical rows}
                {Workspace: file is not NUL-free UTF-8 text}
                {Workspace: file changed during preview}
                {Workspace: cannot enumerate directory}
                {Workspace: directory enumeration failed}
            }} {
                error "Workspace operation refused: [string range $detail 11 end]"
            }
            error "Workspace operation refused; check root, relative path, file type and limits"
        }
    }
    set title [expr {$operation eq "list" ? "Workspace listing (read-only)" : "Workspace file (escaped, read-only)"}]
    return [dict create root $root relative $relative operation $operation title $title text $text limited $limited]
}
# Navigation searches the retained escaped display only, never the disk.
# Coordinates are zero-based Tcl character/row/column positions, including
# surrogate units on 8.6. A match always starts at a complete character.
proc ::agent::workspaceLocation {text index} {
    set prefix [string range $text 0 [expr {$index-1}]]
    return [dict create index $index row [regexp -all -- "\n" $prefix] \
        column [expr {$index-[string last "\n" $prefix]-1}]]
}
proc ::agent::workspaceFind {text query {start 0}} {
    if {$query eq {} || [::agent::utf8Bytes $query]>4096 ||
        [regexp {[\x00\r\n]} $query]} {
        error "Use a nonempty one-line literal of at most 4096 UTF-8 bytes"
    }
    set index [string first $query $text $start]
    if {$index<0} {return {}}
    return [workspaceLocation $text $index]
}
proc ::agent::workspaceGoto {text value} {
    set count [::agent::transcriptLineCount $text]
    if {![regexp {^[0-9]{1,5}$} $value] ||
        [scan $value %d line]!=1 || $line<1 || $line>$count} {
        error "Use a workspace row from 1 to $count"
    }
    set index 0
    for {set row 1} {$row<$line} {incr row} {
        set index [expr {[string first "\n" $text $index]+1}]
    }
    return [dict create index $index row [expr {$line-1}] column 0]
}
proc ::agent::workspacePageAt {pages index} {
    set page 0
    foreach text $pages {
        set length [string length $text]
        if {$index<$length} {return [list $page $index]}
        incr index -$length
        incr page
    }
    error "Workspace position is not retained"
}
proc ::agent::contextFileSnapshot {path} {
    if {$path eq {} || [string first "\u0000" $path]>=0} {error "Select a regular UTF-8 file"}
    set path [file normalize $path]
    set limit 1048576
    if {[catch {file stat $path before}] || $before(type) ne "file"} {
        error "Select a regular UTF-8 file"
    }
    if {$before(size)>$limit} {error "Preview file exceeds 1 MiB"}
    set channel {}
    try {
        # Nonblocking open prevents an ordinary POSIX file replacement
        # with a pipe from trapping a preview request in open/read.
        if {$::tcl_platform(platform) eq "windows"} {
            set channel [open $path rb]
        } else {
            set channel [open $path {RDONLY NONBLOCK}]
            fconfigure $channel -blocking 0 -translation binary
        }
        set bytes [read $channel [expr {$limit+1}]]
        if {[chan blocked $channel] && [string length $bytes]!=$before(size)} {
            error "Preview file changed during read"
        }
    } on error {message options} {
        error "Unable to read preview file"
    } finally {
        if {$channel ne {}} {close $channel}
    }
    if {[string length $bytes]>$limit} {error "Preview file exceeds 1 MiB"}
    if {[catch {file stat $path after}] || $after(type) ne "file" ||
        [string length $bytes]!=$before(size)} {
        error "Preview file changed during read"
    }
    foreach field {dev ino size mtime ctime} {
        if {[info exists before($field)] && [info exists after($field)] &&
            $before($field) ne $after($field)} {error "Preview file changed during read"}
    }
    if {[catch {::agent::decodeDraftFile $bytes} text]} {error "Preview file is not valid NUL-free UTF-8 text"}
    set count [::agent::transcriptLineCount $text]
    if {$count>20000} {error "Preview file exceeds 20000 lines"}
    return [dict create path $path text $text bytes [string length $bytes] count $count]
}
proc ::agent::readDraftFile {path} {
    if {$path eq ""} {error "Empty draft path"}
    set path [file normalize $path]
    if {![file isfile $path]} {error "Select a regular text file"}
    set fd [open $path rb]
    try {
        # Read exactly one extra byte to detect growth or oversized files
        # without loading the complete file into memory.
        set bytes [read $fd [expr {[::agent::promptByteLimit]+1}]]
    } finally {close $fd}
    return [::agent::decodeDraftFile $bytes]
}
proc ::agent::draftInsertPlan {draft replaced content} {
    if {$content eq ""} {return empty}
    set bytes [expr {[::agent::utf8Bytes $draft]-[::agent::utf8Bytes $replaced]+[::agent::utf8Bytes $content]}]
    if {$bytes < 0 || $bytes > [::agent::promptByteLimit]} {return over}
    return ready
}
# Literal insertion at an original row boundary, or the boundary just
# after the last real row (EOF). Preserve a leading BOM as file metadata.
# Resolve the boundary before opening the explicitly selected input file.
proc ::agent::draftFileInsertionOffset {draft before} {
    if {![regexp {^[1-9][0-9]{0,6}$} $before]} {error "Use a decimal draft row"}
    if {$draft eq ""} {error "No staged draft"}
    if {[catch {::agent::draftFileBytes $draft}]} {error "Invalid staged draft"}
    set row 1
    set start [expr {[string index $draft 0] eq "\ufeff"}]
    set length [string length $draft]
    while {$row < $before && $start < $length} {
        set nl [string first "\n" $draft $start]
        set start [expr {$nl < 0 ? $length : $nl+1}]
        incr row
    }
    if {$row != $before} {error "Draft row not found"}
    return $start
}
proc ::agent::draftFileInsertAtRow {draft before content} {
    if {[catch {::agent::draftFileInsertionOffset $draft $before} start]} {
        return [list position $draft]
    }
    if {[catch {::agent::draftFileBytes $content}]} {return [list invalid $draft]}
    set state [::agent::draftInsertPlan $draft {} $content]
    if {$state ne "ready"} {return [list $state $draft]}
    # No newline is synthesized: an un-terminated input is inserted as
    # literal characters at the boundary, just like the expanded editor.
    set next "[string range $draft 0 [expr {$start-1}]]${content}[string range $draft $start end]"
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid $draft]}
    return [list ready $next]
}
# New file only. Exclusive creation protects existing text even when the
# chooser or caller returns an existing path; binary output is exact.
proc ::agent::draftFileBytes {text} {
    # Every valid character occupies at least one UTF-8 byte; reject
    # manifestly excessive temporary drafts before creating another copy.
    if {[string length $text] > [::agent::promptByteLimit]} {
        error "Draft file exceeds prompt byte limit"
    }
    set bytes [encoding convertto utf-8 $text]
    if {[::agent::decodeDraftFile $bytes] ne $text} {error "Draft cannot be encoded exactly"}
    return $bytes
}
proc ::agent::writeNewDraftFile {path text} {
    if {$path eq ""} {error "Empty draft path"}
    set bytes [::agent::draftFileBytes $text]
    set fd [open [file normalize $path] {WRONLY CREAT EXCL} 0600]
    try {
        fconfigure $fd -translation binary
        puts -nonewline $fd $bytes
    } finally {close $fd}
}
# A terminal capture is literal except the two explicit delimiters.
# Prefix either delimiter with an extra slash to include it as text.
# Count external bytes incrementally, avoiding repeated whole-draft scans.
proc ::agent::terminalDraftLinePlan {bytes lines line} {
    if {[regexp {^//+draft-(end|abort)$} $line]} {
        set line [string range $line 1 end]
    }
    if {[string first "\u0000" $line] >= 0 ||
        [string length $line] > [::agent::promptByteLimit]} {
        return [list invalid $bytes {}]
    }
    set next [expr {$bytes + ($lines > 0) + [::agent::utf8Bytes $line]}]
    if {$next > [::agent::promptByteLimit]} {return [list invalid $bytes {}]}
    return [list ready $next $line]
}
# Local, literal, case-sensitive replacement. First locate bounded,
# non-overlapping original ranges, then preflight the exact byte budget.
# Do not alter the staged draft unless the entire replacement succeeds.
proc ::agent::terminalDraftReplaceAll {draft query replacement} {
    if {[string first "\u0000" $query] >= 0 ||
        [string first "\u0000" $replacement] >= 0} {
        return [list invalid 0 $draft]
    }
    set state [::agent::draftFindState $query $draft]
    if {$state ne "ready"} {return [list $state 0 $draft]}
    if {[::agent::utf8Bytes $replacement] > 4096} {
        return [list replacement 0 $draft]
    }
    set indices {}
    set start 0
    set width [string length $query]
    while {[set at [string first $query $draft $start]] >= 0} {
        lappend indices $at
        if {[llength $indices] > [::agent::draftReplaceLimit]} {
            return [list count 0 $draft]
        }
        set start [expr {$at + $width}]
    }
    lassign [::agent::draftReplacePlan $query $replacement $draft \
        [lrepeat [llength $indices] $query]] state count
    if {$state ne "ready"} {return [list $state 0 $draft]}
    set next {}
    set start 0
    foreach at $indices {
        append next [string range $draft $start [expr {$at - 1}]] $replacement
        set start [expr {$at + $width}]
    }
    append next [string range $draft $start end]
    if {$next eq ""} {return [list empty-result 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {
        return [list invalid 0 $draft]
    }
    return [list ready $count $next]
}
# Replace one existing LF-delimited logical line, retaining its exact
# terminator (LF or CRLF), the file's leading BOM, and all other bytes.
# The displayed numbering excludes the phantom line after a terminal LF.
proc ::agent::terminalDraftReplaceLine {draft number replacement} {
    if {![regexp {^[1-9][0-9]{0,6}$} $number]} {
        return [list line 0 $draft]
    }
    if {[string first "\u0000" $replacement] >= 0 ||
        [string first "\r" $replacement] >= 0 ||
        [string first "\n" $replacement] >= 0 ||
        [string first "\u0000" $draft] >= 0} {
        return [list invalid 0 $draft]
    }
    if {[::agent::utf8Bytes $replacement] > 4096} {
        return [list replacement 0 $draft]
    }
    if {$draft eq ""} {return [list missing 0 $draft]}
    if {[::agent::utf8Bytes $draft] > [::agent::promptByteLimit]} {
        return [list over 0 $draft]
    }
    set start 0
    for {set line 1} {$line < $number} {incr line} {
        set nl [string first "\n" $draft $start]
        if {$nl < 0} {return [list missing 0 $draft]}
        set start [expr {$nl + 1}]
    }
    if {$start == [string length $draft]} {
        return [list missing 0 $draft]
    }
    set nl [string first "\n" $draft $start]
    set end [expr {$nl < 0 ? [string length $draft] : $nl}]
    if {$nl >= 0 && $end > $start &&
        [string index $draft [expr {$end - 1}]] eq "\r"} {incr end -1}
    if {$start == 0 && [string index $draft 0] eq "\ufeff"} {incr start}
    if {[string range $draft $start [expr {$end - 1}]] eq $replacement} {
        return [list unchanged 0 $draft]
    }
    set next "[string range $draft 0 [expr {$start - 1}]]${replacement}[string range $draft $end end]"
    if {$next eq ""} {return [list empty-result 0 $draft]}
    if {[::agent::utf8Bytes $next] > [::agent::promptByteLimit]} {
        return [list over 0 $draft]
    }
    if {[catch {::agent::draftFileBytes $next}]} {
        return [list invalid 0 $draft]
    }
    return [list ready 1 $next]
}
# Edit one logical line without normalizing the surrounding text.
# Insert before an existing line; append follows the last available
# separator style and preserves whether the draft was LF-terminated.
proc ::agent::terminalDraftEditLine {draft action number text} {
    if {$action ni {insert delete append}} {return [list invalid 0 $draft]}
    if {$action ne "append" && ![regexp {^[1-9][0-9]{0,6}$} $number]} {
        return [list line 0 $draft]
    }
    if {[string first "\u0000" $draft] >= 0 ||
        [string first "\u0000" $text] >= 0 ||
        [string first "\r" $text] >= 0 || [string first "\n" $text] >= 0} {
        return [list invalid 0 $draft]
    }
    if {[::agent::utf8Bytes $text] > 4096} {
        return [list replacement 0 $draft]
    }
    if {$draft eq "" || $draft eq "\ufeff"} {return [list missing 0 $draft]}
    if {[::agent::utf8Bytes $draft] > [::agent::promptByteLimit]} {
        return [list over 0 $draft]
    }
    if {$action eq "append"} {
        if {$text eq ""} {return [list invalid 0 $draft]}
        set last [string last "\n" $draft]
        set sep "\n"
        if {$last > 0 && [string index $draft [expr {$last-1}]] eq "\r"} {
            set sep "\r\n"
        }
        if {[string index $draft end] eq "\n"} {
            set next "${draft}${text}${sep}"
        } else {
            set next "${draft}${sep}${text}"
        }
    } else {
        set start 0
        set previous -1
        for {set line 1} {$line < $number} {incr line} {
            set previous [string first "\n" $draft $start]
            if {$previous < 0} {return [list missing 0 $draft]}
            set start [expr {$previous+1}]
        }
        set length [string length $draft]
        if {$start == $length} {return [list missing 0 $draft]}
        set nl [string first "\n" $draft $start]
        set after [expr {$nl < 0 ? $length : $nl+1}]
        # A leading BOM is file metadata, not content of the first row.
        if {$start == 0 && [string index $draft 0] eq "\ufeff"} {incr start}
        set prefix [string range $draft 0 [expr {$start-1}]]
        if {$action eq "delete"} {
            set next "${prefix}[string range $draft $after end]"
        } else {
            set last [expr {$nl < 0 ? $previous : $nl}]
            set sep "\n"
            if {$last > 0 && [string index $draft [expr {$last-1}]] eq "\r"} {
                set sep "\r\n"
            }
            set next "${prefix}${text}${sep}[string range $draft $start end]"
        }
    }
    if {$next eq "" || $next eq "\ufeff"} {
        return [list empty-result 0 $draft]
    }
    if {[::agent::utf8Bytes $next] > [::agent::promptByteLimit]} {
        return [list over 0 $draft]
    }
    if {[catch {::agent::draftFileBytes $next}]} {
        return [list invalid 0 $draft]
    }
    return [list ready 1 $next]
}
# Move, copy or delete an inclusive original row range. Movement rotates
# adjacent spans; copying inserts at an original row boundary. The leading
# BOM is metadata, and EOF has no phantom data row.
proc ::agent::terminalDraftRangeEdit {draft action first last {before {}}} {
    if {$action ni {delete move copy}} {return [list invalid 0 $draft]}
    foreach n [list $first $last] {
        if {![regexp {^[1-9][0-9]{0,6}$} $n]} {return [list line 0 $draft]}
    }
    if {$first > $last || ($action in {move copy} &&
        ![regexp {^[1-9][0-9]{0,6}$} $before])} {return [list line 0 $draft]}
    if {[string first "\u0000" $draft] >= 0} {return [list invalid 0 $draft]}
    if {$draft eq "" || $draft eq "\ufeff"} {return [list missing 0 $draft]}
    if {[::agent::utf8Bytes $draft] > [::agent::promptByteLimit]} {return [list over 0 $draft]}
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set length [string length $draft]
    set after [expr {$last+1}]
    set wanted [expr {$action in {move copy} ? max($after,$before) : $after}]
    set start $bom
    set row 1
    while {1} {
        if {$row == $first && $start < $length} {set left $start}
        if {$row == $after} {set right $start}
        if {$action in {move copy} && $row == $before} {set dest $start}
        if {$row == $wanted || $start == $length} break
        set nl [string first "\n" $draft $start]
        set start [expr {$nl < 0 ? $length : $nl+1}]
        incr row
    }
    if {![info exists left] || ![info exists right] ||
        ($action in {move copy} && ![info exists dest])} {return [list missing 0 $draft]}
    if {$action eq "delete"} {
        set next "[string range $draft 0 [expr {$left-1}]][string range $draft $right end]"
    } elseif {$action eq "copy"} {
        # The source range is read from the original draft, even when the
        # destination is inside it. Retain its own separators.
        set block [string range $draft $left [expr {$right-1}]]
        set terminated [expr {[string index $block end] eq "\n"}]
        set sep "\n"
        set nl [string last "\n" $draft [expr {$right-1}]]
        if {$nl > 0 && [string index $draft [expr {$nl-1}]] eq "\r"} {
            set sep "\r\n"
        }
        if {$dest == $length && [string index $draft end] ne "\n"} {
            # EOF was unterminated: the inserted copy must not change
            # that property. Relocate a copied trailing separator (if
            # present), otherwise synthesize one using the source style.
            if {$terminated} {
                set block [string range $block 0 end-[string length $sep]]
            }
            if {$block eq "" || [string index $block end] eq "\n" ||
                ($sep eq "\n" && [string index $draft end] eq "\r")} {
                return [list ambiguous 0 $draft]
            }
            set block "$sep$block"
        } elseif {!$terminated} {
            if {$sep eq "\n" && [string index $block end] eq "\r"} {
                return [list ambiguous 0 $draft]
            }
            append block $sep
        }
        if {[::agent::utf8Bytes $draft]+[::agent::utf8Bytes $block] >
            [::agent::promptByteLimit]} {return [list over 0 $draft]}
        set next "[string range $draft 0 [expr {$dest-1}]]$block[string range $draft $dest end]"
    } else {
        if {$before >= $first && $before <= $after} {return [list unchanged 0 $draft]}
        # Rotate two adjacent ranges. When final row is unterminated,
        # relocate the earlier range's final separator to the new boundary.
        lassign [expr {$before < $first ? [list $dest $left $right] :
            [list $left $right $dest]}] lo mid hi
        set a [string range $draft $lo [expr {$mid-1}]]
        set b [string range $draft $mid [expr {$hi-1}]]
        if {$hi == $length && [string index $draft end] ne "\n"} {
            set sep "\n"
            if {[string range $a end-1 end] eq "\r\n"} {set sep "\r\n"}
            set a [string range $a 0 end-[string length $sep]]
            # Refuse unrepresentable final empty row or ambiguous bare CR.
            if {$a eq "" || [string index $a end] eq "\n" ||
                ($sep eq "\n" && [string index $b end] eq "\r")} {return [list ambiguous 0 $draft]}
            append b $sep
        }
        set next "[string range $draft 0 [expr {$lo-1}]]$b$a[string range $draft $hi end]"
    }
    if {$next eq "" || $next eq "\ufeff"} {return [list empty-result 0 $draft]}
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {$next eq $draft} {return [list unchanged 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready [expr {$last-$first+1}] $next]
}
# Read an inclusive range of existing draft rows, including their exact
# separators and the original leading BOM only when row 1 is selected.
# Like editing, an LF-terminated draft has no trailing phantom row.
# Read-only bounds shared by extraction and replacement. Offsets exclude
# the implicit Tk newline but include each real source row terminator.
proc ::agent::draftRangeBounds {draft first last} {
    foreach n [list $first $last] {
        if {![regexp {^[1-9][0-9]{0,6}$} $n]} {return [list line 0 0 0]}
    }
    if {$first > $last} {return [list line 0 0 0]}
    if {$draft eq "" || $draft eq "\ufeff"} {return [list missing 0 0 0]}
    if {[::agent::utf8Bytes $draft] > [::agent::promptByteLimit]} {return [list over 0 0 0]}
    if {[catch {::agent::draftFileBytes $draft}]} {return [list invalid 0 0 0]}
    set length [string length $draft]
    set start 0
    for {set row 1} {$start < $length && $row <= $last} {incr row} {
        if {$row == $first} {set left $start}
        set nl [string first "\n" $draft $start]
        set start [expr {$nl < 0 ? $length : $nl+1}]
        if {$row == $last} {
            return [list ready [expr {$last-$first+1}] $left $start]
        }
    }
    return [list missing 0 0 0]
}
# Exact original bytes, BOM only when the original first row is selected.
proc ::agent::draftRangeExtract {draft first last} {
    lassign [::agent::draftRangeBounds $draft $first $last] result count left right
    if {$result ne "ready"} {return [list $result 0 {}]}
    return [list ready $count [string range $draft $left [expr {$right-1}]]]
}
# Case-sensitive literal replacement within each original selected row.
# Retain BOM, every original row separator, and all bytes outside the
# range. Refuse ambiguous new CRLF/empty unterminated EOF boundaries.
proc ::agent::draftRangeReplace {draft first last query replacement} {
    foreach value [list $query $replacement] {
        if {[regexp {[\r\n\x00]} $value]} {return [list invalid 0 $draft]}
        if {[catch {::agent::draftFileBytes $value}]} {return [list invalid 0 $draft]}
    }
    if {$query eq ""} {return [list empty 0 $draft]}
    if {[::agent::utf8Bytes $query] > 4096} {return [list query 0 $draft]}
    if {[::agent::utf8Bytes $replacement] > 4096} {return [list replacement 0 $draft]}
    lassign [::agent::draftRangeBounds $draft $first $last] result rows left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    set bytes [::agent::utf8Bytes $draft]
    set delta [expr {[::agent::utf8Bytes $replacement]-[::agent::utf8Bytes $query]}]
    set width [string length $query]
    set count 0
    set updated {}
    set start $left
    set length [string length $draft]
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $length : $nl}]
        set sep {}
        if {$nl >= 0} {
            set sep "\n"
            if {$end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
                incr end -1
                set sep "\r\n"
            }
        }
        if {$start == 0 && $bom} {append updated "\ufeff"; incr start}
        set line [string range $draft $start [expr {$end-1}]]
        set offset 0
        set next {}
        while {[set at [string first $query $line $offset]] >= 0} {
            incr count
            if {$count > [::agent::draftReplaceLimit]} {return [list count 0 $draft]}
            incr bytes $delta
            if {$bytes > [::agent::promptByteLimit]} {return [list over 0 $draft]}
            append next [string range $line $offset [expr {$at-1}]] $replacement
            set offset [expr {$at+$width}]
        }
        append next [string range $line $offset end]
        if {($sep eq "" && $next eq "") ||
            ($sep eq "\n" && [string index $next end] eq "\r")} {
            return [list ambiguous 0 $draft]
        }
        append updated $next $sep
        set start [expr {$nl < 0 ? $length : $nl+1}]
    }
    if {$count == 0} {return [list missing 0 $draft]}
    set next "[string range $draft 0 [expr {$left-1}]]$updated[string range $draft $right end]"
    if {$next eq $draft} {return [list unchanged 0 $draft]}
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Add or remove exactly WIDTH leading ASCII spaces per selected logical
# row. Preserve all original separators and the original leading BOM.
# Unindent is deliberately exact: tabs and shorter prefixes are unchanged.
proc ::agent::draftRangeIndent {draft first last mode width} {
    if {$mode ni {indent unindent}} {return [list mode 0 $draft]}
    if {![regexp {^(?:[1-9]|1[0-6])$} $width]} {return [list width 0 $draft]}
    lassign [::agent::draftRangeBounds $draft $first $last] result rows left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    if {$rows > 16384} {return [list count 0 $draft]}
    set prefix [string repeat " " $width]
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set start $left
    set updated {}
    if {$start == 0 && $bom} {append updated "\ufeff"; incr start}
    set bytes [::agent::utf8Bytes $draft]
    set count 0
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $right : $nl}]
        set sep {}
        if {$nl >= 0} {
            set sep "\n"
            if {$end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
                incr end -1
                set sep "\r\n"
            }
        }
        set row [string range $draft $start [expr {$end-1}]]
        set next $row
        if {$mode eq "indent"} {
            set next $prefix$row
            incr bytes $width
        } elseif {[string range $row 0 [expr {$width-1}]] eq $prefix} {
            set next [string range $row $width end]
            incr bytes -$width
        }
        if {$bytes > [::agent::promptByteLimit]} {return [list over 0 $draft]}
        if {($sep eq "" && $next eq "") || ($sep eq "\n" && [string index $next end] eq "\r")} {
            return [list ambiguous 0 $draft]
        }
        if {$next ne $row} {incr count}
        append updated $next $sep
        set start [expr {$nl < 0 ? $right : $nl+1}]
    }
    if {!$count} {return [list unchanged 0 $draft]}
    set next "[string range $draft 0 [expr {$left-1}]]$updated[string range $draft $right end]"
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Trim only trailing ASCII spaces and tabs from selected logical rows.
# Retain BOM, exact separators, outside rows, and the original EOF shape.
proc ::agent::draftRangeTrim {draft first last} {
    lassign [::agent::draftRangeBounds $draft $first $last] result rows left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    if {$rows > 16384} {return [list count 0 $draft]}
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set start $left
    set updated {}
    if {$start == 0 && $bom} {append updated "\ufeff"; incr start}
    set count 0
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $right : $nl}]
        set sep {}
        if {$nl >= 0} {
            set sep "\n"
            if {$end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
                incr end -1
                set sep "\r\n"
            }
        }
        set row [string range $draft $start [expr {$end-1}]]
        set next [string trimright $row " \t"]
        if {($sep eq "" && $next eq "") || ($sep eq "\n" && [string index $next end] eq "\r")} {
            return [list ambiguous 0 $draft]
        }
        if {$next ne $row} {incr count}
        append updated $next $sep
        set start [expr {$nl < 0 ? $right : $nl+1}]
    }
    if {!$count} {return [list unchanged 0 $draft]}
    set next "[string range $draft 0 [expr {$left-1}]]$updated[string range $draft $right end]"
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Convert leading ASCII indentation to a canonical tab-stop representation.
# A tab advances to the next WIDTH-column boundary; content after the
# leading space/tab prefix is never modified, even if it contains tabs.
proc ::agent::draftRangeTabs {draft first last mode width} {
    if {$mode ni {spaces tabs}} {return [list mode 0 $draft]}
    if {![regexp {^(?:[1-9]|1[0-6])$} $width]} {return [list width 0 $draft]}
    lassign [::agent::draftRangeBounds $draft $first $last] result rows left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    if {$rows > 16384} {return [list count 0 $draft]}
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set start $left
    set updated {}
    if {$start == 0 && $bom} {append updated "\ufeff"; incr start}
    set bytes [::agent::utf8Bytes $draft]
    set count 0
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $right : $nl}]
        set sep {}
        if {$nl >= 0} {
            set sep "\n"
            if {$end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
                incr end -1
                set sep "\r\n"
            }
        }
        set row [string range $draft $start [expr {$end-1}]]
        regexp {^[ \t]*} $row prefix
        set length [string length $prefix]
        set column 0
        foreach ch [split $prefix {}] {
            if {$ch eq "\t"} {
                incr column [expr {$width-$column%$width}]
            } else {
                incr column
            }
        }
        set size [expr {$mode eq "spaces" ? $column : $column/$width+$column%$width}]
        incr bytes [expr {$size-$length}]
        if {$bytes > [::agent::promptByteLimit]} {return [list over 0 $draft]}
        if {$mode eq "spaces"} {
            set replacement [string repeat " " $column]
        } else {
            set replacement "[string repeat "\t" [expr {$column/$width}]][string repeat " " [expr {$column%$width}]]"
        }
        if {$replacement ne $prefix} {incr count}
        append updated $replacement [string range $row $length end] $sep
        set start [expr {$nl < 0 ? $right : $nl+1}]
    }
    if {!$count} {return [list unchanged 0 $draft]}
    set next "[string range $draft 0 [expr {$left-1}]]$updated[string range $draft $right end]"
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Add or remove one literal prefix/suffix per selected logical row.
# No regexp matching, newline insertion, or modification of delimiters.
proc ::agent::draftRangeAffix {draft first last mode affix} {
    if {$mode ni {add-prefix remove-prefix add-suffix remove-suffix}} {return [list mode 0 $draft]}
    if {$affix eq ""} {return [list empty 0 $draft]}
    if {[regexp {[\r\n\x00]} $affix]} {return [list invalid 0 $draft]}
    if {[string length $affix] > 4096 || [::agent::utf8Bytes $affix] > 4096} {
        return [list affix 0 $draft]
    }
    if {[catch {::agent::draftFileBytes $affix}]} {return [list invalid 0 $draft]}
    lassign [::agent::draftRangeBounds $draft $first $last] result rows left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    if {$rows > 16384} {return [list count 0 $draft]}
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set start $left
    set updated {}
    if {$start == 0 && $bom} {append updated "\ufeff"; incr start}
    set bytes [::agent::utf8Bytes $draft]
    set width [string length $affix]
    set size [::agent::utf8Bytes $affix]
    set count 0
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $right : $nl}]
        set sep {}
        if {$nl >= 0} {
            set sep "\n"
            if {$end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
                incr end -1
                set sep "\r\n"
            }
        }
        set row [string range $draft $start [expr {$end-1}]]
        set next $row
        switch -- $mode {
            add-prefix {set next $affix$row; incr bytes $size}
            add-suffix {set next $row$affix; incr bytes $size}
            remove-prefix {
                if {[string range $row 0 [expr {$width-1}]] eq $affix} {
                    set next [string range $row $width end]; incr bytes -$size
                }
            }
            remove-suffix {
                if {[string length $row] >= $width &&
                    [string range $row end-[expr {$width-1}] end] eq $affix} {
                    set next [string range $row 0 end-$width]; incr bytes -$size
                }
            }
        }
        if {$bytes > [::agent::promptByteLimit]} {return [list over 0 $draft]}
        if {($sep eq "" && $next eq "") || ($sep eq "\n" && [string index $next end] eq "\r")} {
            return [list ambiguous 0 $draft]
        }
        if {$next ne $row} {incr count}
        append updated $next $sep
        set start [expr {$nl < 0 ? $right : $nl+1}]
    }
    if {!$count} {return [list unchanged 0 $draft]}
    set next "[string range $draft 0 [expr {$left-1}]]$updated[string range $draft $right end]"
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Join selected logical rows using a literal delimiter, or split their
# contents at non-overlapping literal delimiters using explicitly chosen
# line endings. Join retains the last selected row's exact terminator;
# split retains every original row's terminator and inserts only the
# chosen new separator. Ambiguous new boundaries are refused atomically.
proc ::agent::draftRangeReshape {draft first last mode delimiter} {
    if {$mode ni {join split-lf split-crlf}} {return [list mode 0 $draft]}
    if {$mode ne "join" && $delimiter eq ""} {return [list empty 0 $draft]}
    if {[regexp {[\r\n\x00]} $delimiter]} {return [list invalid 0 $draft]}
    if {[string length $delimiter] > 4096 || [::agent::utf8Bytes $delimiter] > 4096} {
        return [list delimiter 0 $draft]
    }
    if {[catch {::agent::draftFileBytes $delimiter}]} {return [list invalid 0 $draft]}
    lassign [::agent::draftRangeBounds $draft $first $last] result rows left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    if {$rows > 16384} {return [list count 0 $draft]}
    if {$mode eq "join" && $rows == 1} {return [list unchanged 0 $draft]}
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set start $left
    set updated {}
    if {$start == 0 && $bom} {append updated "\ufeff"; incr start}
    set bytes [::agent::utf8Bytes $draft]
    set width [string length $delimiter]
    set size [::agent::utf8Bytes $delimiter]
    set inserted [expr {$mode eq "split-crlf" ? "\r\n" : "\n"}]
    set count 0
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $right : $nl}]
        set sep {}
        if {$nl >= 0} {
            set sep "\n"
            if {$end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
                incr end -1
                set sep "\r\n"
            }
        }
        set row [string range $draft $start [expr {$end-1}]]
        set nextStart [expr {$nl < 0 ? $right : $nl+1}]
        if {$mode eq "join"} {
            append updated $row
            if {$nextStart < $right} {
                incr bytes [expr {$size-[string length $sep]}]
                if {$bytes > [::agent::promptByteLimit]} {return [list over 0 $draft]}
                append updated $delimiter
                incr count
            } else {
                if {$sep eq "\n" && [string index $updated end] eq "\r"} {
                    return [list ambiguous 0 $draft]
                }
                append updated $sep
            }
        } else {
            set offset 0
            while {[set at [string first $delimiter $row $offset]] >= 0} {
                incr count
                if {$rows+$count > 16384} {return [list count 0 $draft]}
                incr bytes [expr {[string length $inserted]-$size}]
                if {$bytes > [::agent::promptByteLimit]} {return [list over 0 $draft]}
                set part [string range $row $offset [expr {$at-1}]]
                if {$inserted eq "\n" && [string index $part end] eq "\r"} {
                    return [list ambiguous 0 $draft]
                }
                append updated $part $inserted
                set offset [expr {$at+$width}]
            }
            set part [string range $row $offset end]
            if {($sep eq "" && $part eq "") || ($sep eq "\n" && [string index $part end] eq "\r")} {
                return [list ambiguous 0 $draft]
            }
            append updated $part $sep
        }
        set start $nextStart
    }
    if {!$count} {return [list unchanged 0 $draft]}
    set next "[string range $draft 0 [expr {$left-1}]]$updated[string range $draft $right end]"
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Remove selected rows using literal matching, stable first-occurrence
# deduplication, or ASCII blank-row filtering. Keep each surviving row's
# exact original bytes, including its own terminator. Deleting the last
# unterminated row intentionally leaves the preceding retained boundary.
proc ::agent::draftRangeFilter {draft first last mode query} {
    if {$mode ni {keep drop unique nonblank}} {return [list mode 0 $draft]}
    if {$mode in {keep drop}} {
        if {$query eq ""} {return [list empty 0 $draft]}
        if {[regexp {[\r\n\x00]} $query]} {return [list invalid 0 $draft]}
        if {[string length $query] > 4096 || [::agent::utf8Bytes $query] > 4096} {
            return [list query 0 $draft]
        }
        if {[catch {::agent::draftFileBytes $query}]} {return [list invalid 0 $draft]}
    } elseif {$query ne ""} {
        # No silent disregard of a stale literal in a no-query mode.
        return [list query-unused 0 $draft]
    }
    lassign [::agent::draftRangeBounds $draft $first $last] result rows left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    if {$rows > 16384} {return [list count 0 $draft]}
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set start $left
    set retained {}
    if {$start == 0 && $bom} {append retained "\ufeff"; incr start}
    set count 0
    set seen {}
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $right : $nl}]
        if {$nl >= 0 && $end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
            incr end -1
        }
        set nextStart [expr {$nl < 0 ? $right : $nl+1}]
        set row [string range $draft $start [expr {$end-1}]]
        switch -- $mode {
            keep {set remove [expr {[string first $query $row] < 0}]}
            drop {set remove [expr {[string first $query $row] >= 0}]}
            unique {
                set remove [dict exists $seen $row]
                if {!$remove} {dict set seen $row 1}
            }
            nonblank {set remove [expr {[string trim $row " \t"] eq ""}]}
        }
        if {$remove} {
            incr count
        } else {
            append retained [string range $draft $start [expr {$nextStart-1}]]
        }
        set start $nextStart
    }
    if {!$count} {return [list unchanged 0 $draft]}
    set next "[string range $draft 0 [expr {$left-1}]]$retained[string range $draft $right end]"
    if {$next eq "" || $next eq "\ufeff"} {return [list empty-result 0 $draft]}
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Reorder row *contents*, keeping the original separators at their
# positions. Unlike moving a block, this keeps each slot's LF/CRLF/EOF
# boundary. BOM is metadata, never a sortable character.
proc ::agent::draftRangeOrder {draft first last mode} {
    if {$mode ni {ascending descending reverse}} {return [list mode 0 $draft]}
    lassign [::agent::draftRangeBounds $draft $first $last] result count left right
    if {$result ne "ready"} {return [list $result 0 $draft]}
    # Bound list allocation independently of the byte budget to keep the
    # GUI responsive for drafts containing huge numbers of empty rows.
    if {$count > 16384} {return [list count 0 $draft]}
    if {$count == 1} {return [list unchanged 0 $draft]}
    set bom [expr {[string index $draft 0] eq "\ufeff"}]
    set start $left
    if {$start == 0 && $bom} {incr start}
    set rows {}
    set seps {}
    while {$start < $right} {
        set nl [string first "\n" $draft $start]
        set end [expr {$nl < 0 ? $right : $nl}]
        set sep {}
        if {$nl >= 0} {
            set sep "\n"
            if {$end > $start && [string index $draft [expr {$end-1}]] eq "\r"} {
                incr end -1
                set sep "\r\n"
            }
        }
        lappend rows [string range $draft $start [expr {$end-1}]]
        lappend seps $sep
        set start [expr {$nl < 0 ? $right : $nl+1}]
    }
    if {[llength $rows] != $count} {return [list invalid 0 $draft]}
    switch -- $mode {
        ascending {set ordered [lsort -ascii -increasing $rows]}
        descending {set ordered [lsort -ascii -decreasing $rows]}
        reverse {set ordered [lreverse $rows]}
    }
    if {$ordered eq $rows} {return [list unchanged 0 $draft]}
    set updated {}
    if {$left == 0 && $bom} {append updated "\ufeff"}
    foreach row $ordered sep $seps {
        if {($sep eq "" && $row eq "") ||
            ($sep eq "\n" && [string index $row end] eq "\r")} {
            return [list ambiguous 0 $draft]
        }
        append updated $row $sep
    }
    set next "[string range $draft 0 [expr {$left-1}]]$updated[string range $draft $right end]"
    if {!$bom && [string index $next 0] eq "\ufeff"} {return [list ambiguous 0 $draft]}
    if {$next eq $draft} {return [list unchanged 0 $draft]}
    if {[catch {::agent::draftFileBytes $next}]} {return [list invalid 0 $draft]}
    return [list ready $count $next]
}
# Compare exact original logical rows, including their LF/CRLF or EOF
# boundaries. Report the single enclosing changed region, not a minimal
# edit script; disjoint edits intentionally include intermediate rows.
# No raw draft contents appear in the report.
proc ::agent::draftComparison {before after} {
    if {[catch {::agent::draftFileBytes $before} oldBytes] ||
        [catch {::agent::draftFileBytes $after} newBytes]} {
        return [list invalid {} {} {}]
    }
    foreach {side value} [list old $before new $after] {
        set ${side}Bom [expr {[string index $value 0] eq "\ufeff"}]
        if {[set ${side}Bom]} {set value [string range $value 1 end]}
        set ${side}Term [expr {[string index $value end] eq "\n"}]
        set ${side}Rows [split $value "\n"]
        if {[set ${side}Term]} {set ${side}Rows [lrange [set ${side}Rows] 0 end-1]}
        set ${side}Count [llength [set ${side}Rows]]
    }
    set prefix 0
    set common [expr {min($oldCount,$newCount)}]
    while {$prefix < $common &&
        [lindex $oldRows $prefix] eq [lindex $newRows $prefix] &&
        ($prefix < $oldCount-1 || $oldTerm) == ($prefix < $newCount-1 || $newTerm)} {
        incr prefix
    }
    set suffix 0
    while {$suffix < $common-$prefix} {
        set oi [expr {$oldCount-$suffix-1}]
        set ni [expr {$newCount-$suffix-1}]
        if {[lindex $oldRows $oi] ne [lindex $newRows $ni] ||
            ($oi < $oldCount-1 || $oldTerm) != ($ni < $newCount-1 || $newTerm)} {break}
        incr suffix
    }
    set oldRange {}
    set newRange {}
    foreach side {old new} {
        set last [expr {[set ${side}Count]-$suffix}]
        if {$last > $prefix} {set ${side}Range [list [expr {$prefix+1}] $last]}
    }
    set report "Before: $oldCount rows, [string length $oldBytes] UTF-8 bytes; BOM [expr {$oldBom ? {yes} : {no}}]\nAfter: $newCount rows, [string length $newBytes] UTF-8 bytes; BOM [expr {$newBom ? {yes} : {no}}]"
    if {$before eq $after} {
        append report "\nNo changes"
    } elseif {$oldRange eq {} && $newRange eq {}} {
        append report "\nOnly leading BOM changed"
    } else {
        append report "\nChanged region: before [expr {$oldRange eq {} ? {none} : [join $oldRange -]}]; after [expr {$newRange eq {} ? {none} : [join $newRange -]}]"
        append report "\nUnchanged leading rows: $prefix; trailing rows: $suffix"
    }
    return [list ready $oldRange $newRange $report]
}
# Restore an exact original snapshot as one ordinary local edit. The
# current expanded buffer may itself be oversized or invalid (manual
# typing); only the replacement snapshot must pass the byte/UTF-8 check.
# An empty original is valid for an expanded current composer.
proc ::agent::draftRestorePlan {original current} {
    if {[catch {::agent::draftFileBytes $original}]} {return [list invalid $current]}
    if {$original eq $current} {return [list unchanged $current]}
    return [list ready $original]
}
# Convert recognized LF/CRLF separators, never a literal bare CR.
proc ::agent::draftEolPlan {draft mode} {
    if {$mode ni {lf crlf}} {return [list mode $draft]}
    if {[string length $draft] > [::agent::promptByteLimit] ||
        [::agent::utf8Bytes $draft] > [::agent::promptByteLimit]} {return [list over $draft]}
    if {[catch {::agent::draftFileBytes $draft}]} {return [list invalid $draft]}
    set next [string map [list "\r\n" "\n"] $draft]
    if {[string first "\r" $next] >= 0} {return [list ambiguous $draft]}
    if {$mode eq "crlf"} {set next [string map [list "\n" "\r\n"] $next]}
    if {[::agent::utf8Bytes $next] > [::agent::promptByteLimit]} {return [list over $draft]}
    if {$next eq $draft} {return [list unchanged $draft]}
    return [list ready $next]
}
proc ::agent::terminalDraftSummary {text} {
    set lines [expr {$text eq "" ? 0 : 1 + [regexp -all {\n} $text]}]
    return "Lines: $lines; UTF-8 bytes: [::agent::utf8Bytes $text]"
}
# The child wire is explicitly UTF-8; validate without consulting the
# host's console encoding or ANSI code page.
proc ::agent::terminalDraftSendable {text} {
    expr {$text ne "" && ![catch {::agent::draftFileBytes $text}]}
}
# This is local input size, not a model's token estimate. The parked
# draft is independent and does not consume the current prompt's limit.
proc ::agent::composerByteBudget {current parked} {
    set limit [::agent::promptByteLimit]
    set bytes [::agent::utf8Bytes $current]
    set remaining [expr {$limit - $bytes}]
    if {$remaining < 0} {
        set detail "[expr {-$remaining}] over"
    } else {
        set detail "$remaining left"
    }
    set result "Prompt: $bytes/$limit UTF-8 bytes ($detail)"
    if {$parked ne {}} {
        append result "; parked: [::agent::utf8Bytes [lindex $parked 0]] bytes"
    }
    return $result
}
# Preserve model formatting while ensuring the next prompt starts on a new line.
proc ::agent::withFinalNewline {text} {
    if {[string index $text end] ne "\n"} {append text "\n"}
    return $text
}
# Frontends report cumulative local counts, independent of the transcript.
proc ::agent::sessionCounts {completed failed rejected} {
    return "Session: $completed completed, $failed failed, $rejected rejected"
}
# A user-selected transcript export preserves text, without Tk's implicit
# trailing newline or platform-dependent newline conversion.
proc ::agent::writeTranscript {path text} {
    set channel [open [file normalize $path] w]
    try {
        fconfigure $channel -encoding utf-8 -translation lf
        puts -nonewline $channel $text
    } finally {
        close $channel
    }
}
# Count the retained text itself, not display wrapping or model tokens.
# A final newline terminates the last logical line rather than adding one.
proc ::agent::transcriptLineCount {text} {
    set lines [regexp -all {\n} $text]
    if {$text ne "" && [string index $text end] ne "\n"} {incr lines}
    return $lines
}
proc ::agent::transcriptSummary {text} {
    return "Lines: [::agent::transcriptLineCount $text]; UTF-8 bytes: [::agent::utf8Bytes $text]"
}
proc ::agent::transcriptRetentionNotice {discarded} {
    if {!$discarded} {return ""}
    return "Older lines discarded: $discarded"
}
# Explicit display sections are line metadata, never parsed response text.
proc ::agent::transcriptOutlineRetained {sections discarded retained} {
    if {!$retained} {return {}}
    set keep {}
    set last [expr {$discarded+$retained}]
    foreach section $sections {
        lassign $section role start end
        if {$end > $discarded && $start <= $last} {lappend keep $section}
    }
    return $keep
}
proc ::agent::transcriptOutlineRows {sections epoch discarded retained filter {limit 100}} {
    if {$filter ni {All Prompt Response}} {error "Unknown outline filter"}
    set rows {}; set total 0
    foreach section [lreverse [::agent::transcriptOutlineRetained $sections $discarded $retained]] {
        lassign $section role start end
        if {$filter ne "All" && $role ne $filter} continue
        incr total
        if {[llength $rows] >= $limit} continue
        lappend rows [list $epoch $role $start $end [expr {max(1,$start-$discarded)}] \
            [expr {min($retained,$end-$discarded)}] [expr {$start <= $discarded}]]
    }
    return [list [lreverse $rows] $total]
}
proc ::agent::transcriptOutlineTarget {row sections epoch discarded retained} {
    lassign $row oldEpoch role start end
    if {$oldEpoch != $epoch || [list $role $start $end] ni [::agent::transcriptOutlineRetained $sections $discarded $retained]} {
        error "Outline entry no longer retained; refresh"
    }
    return [list [expr {max(1,$start-$discarded)}] [expr {$start <= $discarded}]]
}
# Bookmarks are session-local logical line positions. Discarded lines never
# alias a later line, and only positions still in the retained text survive.
proc ::agent::transcriptBookmarkPositions {marks discarded retained} {
    set keep {}
    foreach mark $marks {
        if {$mark > $discarded && $mark <= $discarded + $retained} {lappend keep $mark}
    }
    return [lsort -integer -unique $keep]
}
proc ::agent::transcriptBookmarkEdit {marks discarded retained line action {limit 32}} {
    set marks [::agent::transcriptBookmarkPositions $marks $discarded $retained]
    if {$line < 1 || $line > $retained} {return [list $marks empty]}
    set anchor [expr {$discarded + $line}]
    set at [lsearch -exact $marks $anchor]
    switch -- $action {
        add {
            if {$at >= 0} {return [list $marks exists]}
            if {[llength $marks] >= $limit} {return [list $marks full]}
            return [list [lsort -integer [linsert $marks end $anchor]] added]
        }
        remove {
            if {$at < 0} {return [list $marks missing]}
            return [list [lreplace $marks $at $at] removed]
        }
        default {error "Unknown bookmark action"}
    }
}
proc ::agent::transcriptBookmarkLine {marks discarded retained anchor} {
    if {$anchor ni [::agent::transcriptBookmarkPositions $marks $discarded $retained]} {return 0}
    return [expr {$anchor - $discarded}]
}
# A directional search resumes from its retained match only for the same
# query, otherwise starts at the appropriate end of the visible text.
proc ::agent::transcriptSearchPlan {direction query previous ranges {matchCase 0}} {
    if {$direction eq "previous"} {
        set start end-1c
        set option -backwards
        set boundary 0
    } else {
        set start 1.0
        set option -forwards
        set boundary 1
    }
    if {$query eq $previous && [llength $ranges] == 2} {
        set start [lindex $ranges $boundary]
    }
    set options [list $option -exact]
    if {!$matchCase} {lappend options -nocase}
    return [list $options $start]
}
# Remove whole oldest logical lines until the retained UTF-8 bytes fit.
# Do not convert a byte cutoff to a Tk character index: that would split
# multibyte characters or produce inconsistent positions across Tcl versions.
proc ::agent::transcriptLinesToTrim {text limit} {
    set bytes [::agent::utf8Bytes $text]
    if {$bytes <= $limit} {return 0}
    set lines [split $text "\n"]
    set last [expr {[llength $lines] - 1}]
    set count 0
    foreach line $lines {
        incr bytes -[::agent::utf8Bytes $line]
        if {$count < $last} {incr bytes -1}
        incr count
        if {$bytes <= $limit} {break}
    }
    return $count
}
# Bound a local terminal transcript on complete logical lines. This is
# unrelated to model history and never splits a UTF-8 character.
proc ::agent::trimTerminalTranscript {text maxLines maxBytes} {
    set drop [expr {max(0,[::agent::transcriptLineCount $text]-$maxLines)}]
    set text [join [lrange [split $text "\n"] $drop end] "\n"]
    set extra [::agent::transcriptLinesToTrim $text $maxBytes]
    set text [join [lrange [split $text "\n"] $extra end] "\n"]
    return [list $text [expr {$drop+$extra}]]
}
proc ::agent::terminalTranscriptFind {text query limit} {
    set rows {}
    if {$query eq "" || $text eq ""} {return [list $rows 0]}
    set lines [split $text "\n"]
    if {[string index $text end] eq "\n"} {set lines [lrange $lines 0 end-1]}
    set number 0
    foreach line $lines {
        incr number
        if {[string first $query $line] < 0} continue
        if {[llength $rows] == $limit} {return [list $rows 1]}
        lappend rows [list $number $line]
    }
    return [list $rows 0]
}
# Context uses ordinary literal matching and retained line numbers. Merge
# adjacent ranges so no line repeats. Only the first 100 selected matches
# are marked; a neighboring line may itself contain a later occurrence.
proc ::agent::terminalTranscriptContext {text query} {
    lassign [::agent::terminalTranscriptFind $text $query 100] matches more
    if {$matches eq {}} {return [list {} 0 0]}
    set total [::agent::transcriptLineCount $text]
    set lines [split $text "\n"]
    set selected {}
    set ranges {}
    foreach match $matches {
        set n [lindex $match 0]
        dict set selected $n 1
        set first [expr {max(1,$n-1)}]
        set last [expr {min($total,$n+1)}]
        if {[llength $ranges] && $first <= [lindex $ranges end 1] + 1} {
            lset ranges end 1 $last
        } else {
            lappend ranges [list $first $last]
        }
    }
    set groups {}
    foreach range $ranges {
        lassign $range first last
        set rows {}
        for {set n $first} {$n <= $last} {incr n} {
            lappend rows [list $n [dict exists $selected $n] [lindex $lines [expr {$n-1}]]]
        }
        lappend groups $rows
    }
    return [list $groups [llength $matches] $more]
}
# Pages use the same visible line numbers as terminalTranscriptFind. Keep
# the cursor as a session-relative logical line internally so new appends
# and removal of earlier lines do not silently move a retained page.
# The terminal uses retained line numbering for creation and stable
# decimal identities for subsequent navigation/removal.
proc ::agent::terminalTranscriptLine {total line} {
    if {![regexp {^[0-9]{1,4}$} $line] ||
        [scan $line %d first] != 1 || $first < 1 || $first > $total} {
        error "Use a retained line number from 1 to $total"
    }
    return $first
}
# Whole logical rows, including their original terminating LF when present.
# The terminal and GUI use the same validated decimal retained coordinates.
proc ::agent::transcriptRangeText {text first last} {
    set total [::agent::transcriptLineCount $text]
    set first [::agent::terminalTranscriptLine $total $first]
    set last [::agent::terminalTranscriptLine $total $last]
    if {$first > $last} {error "First retained line must not follow last retained line"}
    set selected [join [lrange [split $text "\n"] [expr {$first-1}] [expr {$last-1}]] "\n"]
    if {$last < $total || [string index $text end] eq "\n"} {append selected "\n"}
    return $selected
}
# An excerpt becomes a draft only after explicit user selection. Preserve
# the exact retained data, never evaluate it, and never replace a draft.
proc ::agent::transcriptDraftPlan {selected current} {
    if {$current ne ""} {return [list occupied {}]}
    if {$selected eq ""} {return [list empty {}]}
    if {[string first "\u0000" $selected] >= 0} {return [list invalid {}]}
    if {[::agent::utf8Bytes $selected] > [::agent::promptByteLimit]} {
        return [list over {}]
    }
    return [list ready $selected]
}
proc ::agent::transcriptSnapshotRange {first last snapshot current captured visible} {
    set original [::agent::transcriptRangeText $captured $first $last]
    set first [::agent::transcriptSnapshotLine $first $snapshot $current]
    set last [::agent::transcriptSnapshotLine $last $snapshot $current]
    if {[::agent::transcriptRangeText $visible $first $last] ne $original} {
        error "Selected transcript text changed; refresh the line list"
    }
    return [list $first $last]
}
proc ::agent::terminalBookmarkLine {total discarded pageAnchor arg} {
    if {!$total} {error "No retained transcript"}
    if {$arg ne ""} {return [::agent::terminalTranscriptLine $total $arg]}
    if {!$pageAnchor} {return 1}
    if {$pageAnchor <= $discarded || $pageAnchor > $discarded + $total} {
        error "Earlier page discarded; choose a retained line"
    }
    return [expr {$pageAnchor - $discarded}]
}
proc ::agent::terminalBookmarkId {spelling} {
    if {![regexp {^[0-9]{1,64}$} $spelling]} {error "Use a decimal bookmark ID"}
    set id [string trimleft $spelling 0]
    if {$id eq ""} {error "Use a decimal bookmark ID"}
    return $id
}
proc ::agent::terminalTranscriptPage {text discarded anchor action {line ""} {size 40}} {
    set total [::agent::transcriptLineCount $text]
    if {!$total} {return [list 0 0 {} 0]}
    if {$action eq "jump"} {
        # A retained transcript has at most 2,000 lines. Limit the decimal
        # spelling before conversion, avoid Tcl's octal interpretation,
        # and reject everything outside the current snapshot.
        set first [::agent::terminalTranscriptLine $total $line]
    }
    set expired 0
    if {$action eq "tail"} {
        set first [expr {max(1,$total-$size+1)}]
    } elseif {$action ne "jump"} {
        if {$anchor == 0} {
            set first 1
        } elseif {$anchor <= $discarded} {
            set first 1
            set expired 1
        } else {
            set first [expr {$anchor-$discarded}]
            if {$action eq "prev"} {
                set first [expr {max(1,$first-$size)}]
            } elseif {$action eq "next" && $first+$size <= $total} {
                incr first $size
            }
        }
    }
    set last [expr {min($total,$first+$size-1)}]
    set rows {}
    set number [expr {$first-1}]
    foreach value [lrange [split $text "\n"] [expr {$first-1}] [expr {$last-1}]] {
        lappend rows [list [incr number] $value]
    }
    return [list [expr {$discarded+$first}] $total $rows $expired]
}
# No implicit overwrite or command pipeline: use an absolute file path
# and an exclusive create. This is only called by explicit local commands.
proc ::agent::writeNewTranscript {path text} {
    if {$path eq ""} {error "Empty transcript path"}
    set channel [open [file normalize $path] {WRONLY CREAT EXCL}]
    try {
        fconfigure $channel -encoding utf-8 -translation lf
        puts -nonewline $channel $text
    } finally {
        close $channel
    }
}
# Tk positive sizes are points, negative sizes are pixels. Keep the units
# of the original font; adjust only the magnitude and preserve exact reset.
proc ::agent::transcriptFontSize {current baseline action} {
    if {$action eq "reset"} {return $baseline}
    set base [expr {abs($baseline)}]
    set size [expr {abs($current)}]
    switch -- $action {
        smaller {incr size -1}
        larger {incr size}
        default {error "Unknown transcript font action"}
    }
    # Keep an unusual platform default within the supported range as well.
    set size [expr {max(min(8,$base), min(max(36,$base),$size))}]
    return [expr {$baseline < 0 ? -$size : $size}]
}
# A selection is a local snapshot of visible transcript text, not model
# history. Entry-based literal search accepts a nonempty single line only.
proc ::agent::transcriptSelectionSummary {text} {
    if {$text eq ""} {return "No transcript selection"}
    return "Selection - [::agent::transcriptSummary $text]"
}
proc ::agent::transcriptSelectionQuery {text} {
    if {[string first "\n" $text] >= 0 || [string first "\r" $text] >= 0} {
        return ""
    }
    return $text
}
# Tk search -count and text index arithmetic may count supplementary
# characters differently on Tcl/Tk 8.6. Verify actual text at candidate
# endpoints, reducing the range by measured Tcl string length when needed.
proc ::agent::transcriptMatchEnd {widget start count query matchCase} {
    set target [string length $query]
    if {!$target} {return ""}
    set low 1
    set high [expr {max($count,$target)}]
    while {$low <= $high} {
        set step [expr {($low+$high)/2}]
        set end [$widget index "$start + $step chars"]
        set text [$widget get $start $end]
        if {$matchCase ? [string equal $text $query] : [string equal -nocase $text $query]} {
            return $end
        }
        set length [string length $text]
        if {$length < $target} {
            set low [expr {$step+1}]
        } elseif {$length > $target} {
            set high [expr {$step-1}]
        } else {
            return ""
        }
    }
    return ""
}

# Enumerate a bounded, non-overlapping literal snapshot using the widget's
# native search and the existing Unicode-safe endpoint verification. Never
# wrap or count the implicit final newline. Look for one additional match
# to distinguish "exactly limit" from a truncated snapshot.
proc ::agent::transcriptMatchRanges {widget query matchCase limit} {
    if {$query eq ""} {return [list {} 0]}
    if {![string is integer -strict $limit] || $limit < 1} {
        error "Invalid transcript mark limit"
    }
    set options {-forwards -exact}
    if {!$matchCase} {lappend options -nocase}
    set ranges {}
    set start 1.0
    set stop [$widget index end-1c]
    while {[$widget compare $start < $stop]} {
        set match [$widget search {*}$options -count count -- $query $start $stop]
        if {$match eq ""} break
        set end [::agent::transcriptMatchEnd $widget $match $count $query $matchCase]
        if {$end eq "" || ![$widget compare $match >= $start] || ![$widget compare $end > $match]} {
            error "Could not verify transcript match range"
        }
        if {[$widget compare $end > $stop]} break
        if {[llength $ranges] / 2 == $limit} {return [list $ranges 1]}
        lappend ranges $match $end
        set start $end
    }
    return [list $ranges 0]
}

# A modeless GUI chooser uses the numbering captured when it opened.
# Append/retention can rebase an intact logical line, but clear creates
# a new epoch so a stale line cannot silently name unrelated text.
proc ::agent::transcriptSnapshotLine {line snapshot current} {
    lassign $snapshot epoch discarded total
    lassign $current currentEpoch currentDiscarded currentTotal
    if {$epoch != $currentEpoch} {error "Transcript was cleared; refresh the line list"}
    if {!$total} {error "No retained transcript; refresh the line list"}
    set relative [::agent::terminalTranscriptLine $total $line]
    set anchor [expr {$discarded + $relative}]
    if {$anchor <= $currentDiscarded || $anchor > $currentDiscarded + $currentTotal} {
        error "Selected line is no longer retained; refresh the line list"
    }
    return [expr {$anchor - $currentDiscarded}]
}

# Read-only session draft view with the same byte limit as the composer.
proc ::agent::draftPreview {scope current parked} {
    switch -- $scope {
        current {set title "Current draft"; set text $current}
        parked {set title "Parked draft"; set text [lindex $parked 0]}
        default {error "Unknown draft preview scope"}
    }
    if {$text eq {}} {return [list empty $title {} 0]}
    set bytes [::agent::utf8Bytes $text]
    if {$bytes > [::agent::promptByteLimit]} {return [list over $title {} $bytes]}
    return [list ready $title $text $bytes]
}

# Explicit, session-only colors for reading surfaces. System restores the
# actual widget defaults captured by the GUI, rather than a hardcoded theme.
proc ::agent::readingPalette {mode} {
    switch -- $mode {
        System {return {}}
        Light {set colors {#ffffff #202124 #184e9e #ffffff #465b7c #ffe08a #1f1f1f #d8eaff #132235}}
        Dark {set colors {#1d2027 #e8ebf3 #274875 #ffffff #354055 #ffdc72 #171717 #284b62 #f5faff}}
        Contrast {set colors {#000000 #ffffff #ffff00 #000000 #ffffff #00ffff #000000 #183f36 #ffffff}}
        default {error "Unknown reading palette"}
    }
    lassign $colors bg fg selBg selFg inactive searchBg searchFg allBg allFg
    return [dict create widget [list -background $bg -foreground $fg \
        -selectbackground $selBg -selectforeground $selFg -inactiveselectbackground $inactive] \
        current [list -background $searchBg -foreground $searchFg] \
        all [list -background $allBg -foreground $allFg]]
}
