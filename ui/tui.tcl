# SPDX-License-Identifier: Apache-2.0
# Optional dependency-free ANSI terminal workspace. The transcript and
# draft remain owned by terminal.tcl; this module handles presentation.
namespace eval ::agent::tui {}
proc ::agent::tui::available {} {
    if {[info exists ::env(TERM)] && $::env(TERM) eq "dumb"} {return 0}
    if {$::tcl_platform(platform) eq "windows"} {
        # Only a native console attached to an advertised ANSI terminal.
        # Windows consoles without VT support must use the ordinary CLI.
        return [expr {[fconfigure stdin -encoding] eq "unicode" &&
            [fconfigure stdout -encoding] eq "unicode" &&
            ([info exists ::env(WT_SESSION)] || [info exists ::env(ANSICON)])}]
    }
    if {![info exists ::env(TERM)] || $::env(TERM) eq {}} {return 0}
    return [expr {![catch {fconfigure stdin -mode}] && ![catch {fconfigure stdout -mode}]}]
}
proc ::agent::tui::dimensions {} {
    set rows 24; set cols 80
    if {$::tcl_platform(platform) ne "windows" &&
        ![catch {exec -- stty size <@ stdin} size] &&
        [regexp {^([0-9]{1,4}) ([0-9]{1,4})$} $size -> r c] && $r>0 && $c>0} {
        scan $r %d rows; scan $c %d cols
    } else {
        foreach {key var} {LINES rows COLUMNS cols} {
            if {[info exists ::env($key)] && [regexp {^[0-9]{1,4}$} $::env($key)]} {
                scan $::env($key) %d value
                if {$value>0} {set $var $value}
            }
        }
    }
    return [list [expr {max(1,min(100,$rows))}] [expr {max(1,min(240,$cols))}]]
}
# Use conservative cell widths for non-ASCII rather than allowing a
# wide glyph to run into the neighboring pane. Preserve whole surrogate
# pairs on Tcl 8.6; display clipping never modifies the underlying data.
proc ::agent::tui::fit {text width} {
    if {$width<=0} {return {}}
    set out {}; set used 0; set n [string length $text]
    for {set i 0} {$i<$n} {incr i} {
        set ch [string index $text $i]
        scan $ch %c cp
        if {$cp<32 || ($cp>=127 && $cp<=159)} {set ch {?}; set cp 63}
        if {$cp>=0xd800 && $cp<=0xdbff && $i+1<$n} {
            scan [string index $text [expr {$i+1}]] %c low
            if {$low>=0xdc00 && $low<=0xdfff} {
                append ch [string index $text [incr i]]
            }
        }
        set cells [expr {$cp<127 ? 1 : 2}]
        if {$used+$cells>$width} {break}
        if {$i+1<$n && $used+$cells==$width} {append out >; return $out}
        append out $ch; incr used $cells
    }
    if {$i<$n && $used<$width} {append out >}
    return $out
}
proc ::agent::tui::cells {text row column width} {
    return "\033\[$row;${column}H[fit $text $width]"
}
proc ::agent::tui::lines {text} {
    if {$text eq {}} {return {}}
    set rows [split $text \n]
    if {[lindex $rows end] eq {}} {set rows [lrange $rows 0 end-1]}
    return $rows
}
proc ::agent::tui::tail {text count} {
    if {$count<=0} {return {}}
    return [lrange [lines $text] end-[expr {$count-1}] end]
}
# Preview follows the current transcript page or the staged draft, or is
# explicitly pinned to a retained logical line / last command output.
# A pinned line cannot silently become another line after retention.
proc ::agent::tui::pageRows {text offset emptyMessage} {
    set rows [lines $text]
    if {$rows eq {}} {return [list $emptyMessage]}
    return [lrange $rows [expr {min([llength $rows]-1,max(0,$offset))}] end]
}
proc ::agent::tui::preview {mode pin offset transcript base discarded anchor draft output} {
    set rows [lines $transcript]
    set total [llength $rows]
    switch -- $mode {
        off {return [list "Preview hidden" {}]}
        draft {return [list "Draft (read-only)" [pageRows $draft $offset "No staged draft"]]}
        output {return [list "Last output (bounded display)" [pageRows $output $offset "No local output"]]}
        line {
            if {$pin<=$base+$discarded || $pin>$base+$discarded+$total} {return [list "Pinned transcript" [list "Pinned line no longer retained"]]}
            set first [expr {$pin-$base-$discarded-1}]
        }
        follow {
            if {$draft ne {}} {return [list "Draft (follow)" [lrange [lines $draft] $offset end]]}
            set first [expr {$anchor>$discarded ? $anchor-$discarded-1 : max(0,$total-8)}]
        }
        default {error "Unknown preview mode"}
    }
    if {!$total} {return [list "Transcript (read-only)" [list "No retained transcript"]]}
    set first [expr {min($total-1,max(0,$first+$offset))}]
    set numbered {}; set number [expr {$first+1}]
    foreach row [lrange $rows $first end] {lappend numbered "$number: $row"; incr number}
    return [list "Transcript (read-only)" $numbered]
}
proc ::agent::tui::previewStep {offset delta initialPreview} {
    set last [expr {max(0,[llength [lindex $initialPreview 1]]-1)}]
    return [expr {max(0,min($last,min($last,$offset)+$delta))}]
}
proc ::agent::tui::render {rows cols transcript notice preview status prompt {compact 0} {keys 0}} {
    set out "\033\[2J\033\[H"
    # Never write the last column: many terminals auto-wrap there.
    set width [expr {max(0,$cols-1)}]
    if {$rows<8 || $cols<32} {
        append out [cells "Terminal too small; resize or /quit" 1 1 $width]
        append out [cells $prompt $rows 1 $width]
        return $out
    }
    set header [expr {$compact ? "Agent TUI compact" : "Agent TUI"}]
    append header [expr {$keys ? " | F5 preview  F6 compact  /quit" : " | /preview  /compact  /quit"}]
    append out [cells $header 1 1 $width]
    lassign $preview title content
    set enabled [expr {$title ne "Preview hidden"}]
    set wide [expr {$enabled && $cols>=100}]
    set firstRow [expr {$compact ? 2 : 3}]
    set body [expr {$rows-5+2*$compact}]
    set leftWidth $width; set leftRows $body; set previewRow 0
    if {$wide} {
        set leftWidth [expr {($width*2)/3-1}]
        set previewRow 2
        set previewCol [expr {$leftWidth+3}]
        set previewWidth [expr {$width-$previewCol+1}]
        set previewRows [expr {$body-$compact}]
    } elseif {$enabled} {
        set leftRows [expr {max(1,$body/2)}]
        set previewRow [expr {$firstRow+$leftRows}]
        set previewCol 1; set previewWidth $width
        set previewRows [expr {$body-$leftRows-1}]
    }
    if {!$compact} {append out [cells "Conversation" 2 1 $leftWidth]}
    set r $firstRow
    foreach line [tail $transcript $leftRows] {
        append out [cells $line $r 1 $leftWidth]; incr r
    }
    if {$previewRow && $previewRows>0} {
        append out [cells $title $previewRow $previewCol $previewWidth]
        set r [expr {$previewRow+1}]
        foreach line [lrange $content 0 [expr {$previewRows-1}]] {
            append out [cells $line $r $previewCol $previewWidth]; incr r
        }
    }
    if {!$compact} {
        set recent [lindex [lines $notice] end]
        append out [cells $recent [expr {$rows-2}] 1 $width]
    }
    append out [cells $status [expr {$rows-1}] 1 $width]
    append out [cells $prompt $rows 1 $width]
    return $out
}
