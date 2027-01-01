# SPDX-License-Identifier: Apache-2.0
# Optional POSIX UTF-8 key input. Native Agent owns/restores terminal
# settings; this file is only the bounded local line editor and decoder.
namespace eval ::agent::tui::keys {}
# Capture the native stty spelling as a parent-side safety net. If the
# helper itself is uncatchably killed, the still-running parent can
# restore the terminal; an unavailable utility simply keeps line mode.
proc ::agent::tui::keys::restore {snapshot} {
    if {$snapshot eq {}} {return 1}
    return [expr {![catch {exec -- stty $snapshot <@ stdin}]}]
}
proc ::agent::tui::keys::openChannel {exe} {
    if {$::tcl_platform(platform) eq "windows" || [fconfigure stdin -encoding] ne "utf-8"} {return {}}
    if {[catch {exec -- stty -g <@ stdin} snapshot] || $snapshot eq {} ||
        [string length $snapshot]>4096 || [string index $snapshot 0] eq "-"} {return {}}
    set channel {}
    try {
        set channel [open [list | $exe --tui-input <@stdin 2>@stderr] r]
        fconfigure $channel -encoding ascii -translation lf
        if {[gets $channel hello]<0 || $hello ne "AGENT_TUI_INPUT 1"} {
            catch {close $channel}
            if {![restore $snapshot]} {error "Unable to restore terminal settings"}
            return {}
        }
        return [list $channel $snapshot]
    } on error {message options} {
        if {$channel ne {}} {catch {close $channel}}
        if {![restore $snapshot]} {error "Unable to restore terminal settings"}
        return {}
    }
}
proc ::agent::tui::keys::closeChannel {channel snapshot} {
    set failed [catch {close $channel}]
    if {![restore $snapshot]} {error "Unable to restore terminal settings"}
    return $failed
}
proc ::agent::tui::keys::state {} {
    return [dict create line {} cursor 0 bytes 0 utf8 {} escape {} invalid {}]
}
proc ::agent::tui::keys::insertText {stateName value} {
    upvar 1 $stateName state
    if {[dict get $state invalid] ne {}} {return}
    set added [::agent::utf8Bytes $value]
    # The original send limit is unchanged. Retain a small excess so
    # ordinary over-limit input can be corrected; never silently truncate.
    if {[dict get $state bytes]+$added>[::agent::promptByteLimit]+4096} {
        dict set state invalid "Input exceeds editable byte limit; clear with Ctrl-U"
        return
    }
    set line [dict get $state line]; set cursor [dict get $state cursor]
    if {$cursor==[string length $line]} {append line $value} else {
        set line "[string range $line 0 [expr {$cursor-1}]]$value[string range $line $cursor end]"
    }
    dict set state line $line
    dict incr state cursor [string length $value]
    dict incr state bytes $added
}
proc ::agent::tui::keys::remove {stateName first last} {
    upvar 1 $stateName state
    if {$last<=$first} {return}
    set line [dict get $state line]
    set removed [string range $line $first [expr {$last-1}]]
    dict set state line [string replace $line $first [expr {$last-1}]]
    dict incr state bytes [expr {-[::agent::utf8Bytes $removed]}]
    dict set state cursor $first
}
proc ::agent::tui::keys::navigate {stateName key} {
    upvar 1 $stateName state
    set line [dict get $state line]; set cursor [dict get $state cursor]
    set n [string length $line]
    switch -- $key {
        left {dict set state cursor [::agent::composerSafeBoundary $line [expr {$cursor-1}] -1]}
        right {dict set state cursor [::agent::composerSafeBoundary $line [expr {$cursor+1}] 1]}
        home {dict set state cursor 0}
        end {dict set state cursor $n}
        backspace {remove state [::agent::composerSafeBoundary $line [expr {$cursor-1}] -1] $cursor}
        delete {remove state $cursor [::agent::composerSafeBoundary $line [expr {$cursor+1}] 1]}
        kill {remove state $cursor $n}
        word {
            set before [string range $line 0 [expr {$cursor-1}]]
            if {[regexp -indices {\S+\s*$} $before range]} {
                remove state [lindex $range 0] $cursor
            } else {remove state 0 $cursor}
        }
        clear {set state [state]}
    }
}
# Decode a maximal text run. A partial UTF-8 character may straddle
# records; only a valid round-trip enters the logical line. A malformed
# sequence is visibly rejected, not substituted or sent.
proc ::agent::tui::keys::textRun {stateName run} {
    upvar 1 $stateName state
    set bytes [concat [dict get $state utf8] $run]
    dict set state utf8 {}
    for {set suffix 0} {$suffix<=3 && $suffix<=[llength $bytes]} {incr suffix} {
        set count [expr {[llength $bytes]-$suffix}]
        set encoded [binary format c* [lrange $bytes 0 [expr {$count-1}]]]
        if {[catch {::agent::decodeDraftFile $encoded} decoded]} {continue}
        if {$suffix} {
            set pending [lrange $bytes $count end]
            set head [lindex $pending 0]
            set expected [expr {$head>=194 && $head<=223 ? 2 : $head>=224 && $head<=239 ? 3 : $head>=240 && $head<=244 ? 4 : 0}]
            if {!$expected || $suffix>=$expected} {continue}
            set valid 1
            foreach b [lrange $pending 1 end] {if {$b<128 || $b>191} {set valid 0}}
            if {!$valid} {continue}
            dict set state utf8 $pending
        }
        insertText state $decoded
        return
    }
    dict set state invalid "Invalid UTF-8 input; clear with Ctrl-U"
}
proc ::agent::tui::keys::finish {stateName} {
    upvar 1 $stateName state
    set invalid [dict get $state invalid]
    if {[dict get $state utf8] ne {}} {set invalid "Incomplete UTF-8 input"}
    set line [dict get $state line]
    set state [state]
    if {$invalid ne {}} {return [list invalid $invalid]}
    return [list line $line]
}
# Consume one logical event from a queue of unsigned bytes. Escape
# sequences never become a hidden provider command.
proc ::agent::tui::keys::step {stateName queueName} {
    upvar 1 $stateName state $queueName queue
    if {$queue eq {}} {return {}}
    set b [lindex $queue 0]; set queue [lrange $queue 1 end]
    set escape [dict get $state escape]
    if {$escape ne {}} {
        if {$b<32 || $b==127} {
            # A control key cancels an incomplete escape sequence;
            # Enter/Ctrl-U must not become trapped waiting for a suffix.
            dict set state escape {}
            set queue [linsert $queue 0 $b]
            return {}
        }
        lappend escape $b
        set seq [binary format c* $escape]
        set known [dict create "\033\[15~" f5 "\033\[17~" f6 "\033\[5~" preview-prev "\033\[6~" preview-next "\033\[1;2D" preview-left "\033\[1;2C" preview-right "\033\[D" left "\033\[C" right "\033\[H" home "\033\[F" end "\033OH" home "\033OF" end "\033\[1~" home "\033\[4~" end "\033\[7~" home "\033\[8~" end "\033\[3~" delete]
        if {[dict exists $known $seq]} {
            dict set state escape {}
            set key [dict get $known $seq]
            if {$key in {f5 f6 preview-prev preview-next preview-left preview-right}} {return [list $key]}
            navigate state $key
            return {edit}
        }
        set prefix 0
        foreach candidate [dict keys $known] {
            if {[string first $seq $candidate]==0} {set prefix 1; break}
        }
        if {$prefix || ([llength $escape]<=16 && [lindex $escape 1] in {79 91} &&
            ([llength $escape]==2 || $b<64 || $b>126))} {
            dict set state escape $escape
            return {}
        }
        dict set state escape {}
        if {[llength $escape]==2 && [lindex $escape 1] ni {79 91}} {
            # A lone Escape is not a command; retain the next key.
            set queue [linsert $queue 0 $b]
        }
        return {edit}
    }
    if {$b>=32 && $b!=127 || $b==9} {
        set run [list $b]; set n 0
        foreach next $queue {
            if {($next<32 && $next!=9) || $next==127} {break}
            lappend run $next; incr n
        }
        set queue [lrange $queue $n end]
        textRun state $run
        return {edit}
    }
    if {[dict get $state utf8] ne {}} {
        dict set state utf8 {}
        dict set state invalid "Incomplete UTF-8 input"
    }
    switch -- $b {
        27 {dict set state escape {27}; return {}}
        10 - 13 {return [finish state]}
        4 {
            if {[dict get $state line] eq {} && [dict get $state invalid] eq {}} {return {eof}}
            if {[dict get $state cursor]<[string length [dict get $state line]]} {
                navigate state delete; return {edit}
            }
            return [finish state]
        }
        1 {navigate state home}
        5 {navigate state end}
        8 - 127 {navigate state backspace}
        11 {navigate state kill}
        21 {navigate state clear}
        23 {navigate state word}
        12 {return {redraw}}
        0 {dict set state invalid "NUL input is not allowed"}
        default {return {}}
    }
    return {edit}
}
proc ::agent::tui::keys::readEvent {channel stateName queueName} {
    upvar 1 $stateName state $queueName queue
    while {1} {
        if {$queue eq {}} {
            if {[gets $channel record]<0} {return {channel-end}}
            if {[string length $record]>4098 || ![regexp {^D ([0-9a-f]+)$} $record -> hex] ||
                [string length $hex]%2 || [string length $hex]<2} {
                return {channel-error}
            }
            binary scan [binary decode hex $hex] cu* queue
        }
        set event [step state queue]
        if {$event ne {}} {return $event}
    }
}
# The caret marker is part of the presentation, never the input. This
# remains correct for terminals whose Unicode glyph widths differ.
proc ::agent::tui::keys::inputView {label state cols} {
    set line [dict get $state line]; set cursor [dict get $state cursor]
    set width [expr {max(1,$cols-[string length $label]-2)}]
    set start [::agent::composerSafeBoundary $line [expr {max(0,$cursor-$width/3)}] -1]
    set stop [::agent::composerSafeBoundary $line [expr {min([string length $line],$cursor+$width)}] -1]
    set before [string range $line $start [expr {$cursor-1}]]
    set after [string range $line $cursor [expr {$stop-1}]]
    set text "$label[expr {$start>0 ? "<" : ""}]$before|$after"
    if {[dict get $state invalid] ne {}} {set text "$label[dict get $state invalid]"}
    return [::agent::tui::fit $text [expr {max(0,$cols-1)}]]
}
