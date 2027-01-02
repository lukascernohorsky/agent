# SPDX-License-Identifier: Apache-2.0
# Optional native-backed conversation. The wire is binary; no parsing
# of human diagnostics, shell commands, or provider output as instructions.
# -translation binary selects byte I/O and disables newline/EOF conversion
# on both Tcl 8.6 and Tcl 9; the old -encoding binary alias is gone in Tcl 9.
namespace eval ::agent::session {
    variable frameLimit 2101248
    variable archiveLimit 1050641
}
proc ::agent::session::empty {} {
    return [dict create archive {} reply {} turns 0 bytes 0 known 0 input 0 output 0]
}
proc ::agent::session::modelValid {model} {
    expr {$model ne {} && [string first "\u0000" $model]<0 && [::agent::utf8Bytes $model]<=1024}
}
proc ::agent::session::supported {exe} {
    expr {![catch {exec -- $exe --session-protocol} protocol] && $protocol eq "AGENT-SESSION-1"}
}
# Verify the bounded archive framing against the transaction metadata;
# the native archive codec also independently checks identity and content
# before every resumed/send request. Do not interpret message contents.
proc ::agent::session::archiveMatches {archive turns bytes} {
    set size [string length $archive]
    if {$size<18 || [string range $archive 0 7] ne "AGSESS1\n" ||
        [string index $archive 8] ni {O L} ||
        [binary scan $archive @9I modelBytes]!=1 || $modelBytes<1 || $modelBytes>1024 ||
        17+$modelBytes>$size} {return 0}
    set offset [expr {13+$modelBytes}]
    if {[binary scan $archive @${offset}I count]!=1 || $count!=2*$turns} {return 0}
    incr offset 4
    set used 0
    for {set i 0} {$i<$count} {incr i} {
        if {$offset+4>$size || [binary scan $archive @${offset}I n]!=1 ||
            $n<0 || $n>$bytes-$used || (!($i%2) && !$n)} {return 0}
        incr offset 4
        if {$n>$size-$offset} {return 0}
        incr offset $n
        incr used $n
    }
    return [expr {$offset==$size && $used==$bytes}]
}
proc ::agent::session::parse {raw} {
    variable frameLimit
    variable archiveLimit
    set size [string length $raw]
    set newline [string first "\n" $raw]
    if {$size>$frameLimit || $newline<0 || $newline>256 ||
        ![regexp {^AGENT-SESSION-1 (0|[1-9][0-9]*) (0|[1-9][0-9]*) (0|[1-9][0-9]*) (0|[1-9][0-9]*) ([0-3]) (0|[1-9][0-9]*) (0|[1-9][0-9]*)$} \
            [string range $raw 0 [expr {$newline-1}]] -> replyBytes archiveBytes turns bytes known input output]} {
        error "Invalid native session frame"
    }
    set start [expr {$newline+1}]
    if {$replyBytes>1048576 || $archiveBytes<18 || $archiveBytes>$archiveLimit ||
        $turns>128 || $bytes>1048576 || $input>18446744073709551615 ||
        $output>18446744073709551615 || (!($known&1) && $input) ||
        (!($known&2) && $output) || $start+$replyBytes+$archiveBytes!=$size} {
        error "Invalid native session frame length or counts"
    }
    set replyRaw [string range $raw $start [expr {$start+$replyBytes-1}]]
    set archive [string range $raw [expr {$start+$replyBytes}] end]
    if {![archiveMatches $archive $turns $bytes] ||
        [catch {::agent::decodeDraftFile $replyRaw} reply]} {
        error "Invalid native session payload"
    }
    return [dict create archive $archive reply $reply turns $turns bytes $bytes known $known input $input output $output]
}
proc ::agent::session::summary {state} {
    set known [dict get $state known]
    set input [expr {$known&1 ? [dict get $state input] : "n/a"}]
    set output [expr {$known&2 ? [dict get $state output] : "n/a"}]
    return "Session: [dict get $state turns] turns, [dict get $state bytes] B | Tokens in $input / out $output (last reply)"
}
proc ::agent::session::archiveInput {archive} {
    if {$archive eq {}} {return {}}
    set fd [file tempfile path]
    try {
        fconfigure $fd -translation binary
        puts -nonewline $fd $archive
        close $fd
    } on error {message options} {
        catch {close $fd}
        catch {file delete -- $path}
        return -options $options $message
    }
    return $path
}
proc ::agent::session::cleanupInput {path} {
    if {$path ne {}} {catch {file delete -- $path}}
}
proc ::agent::session::openTurn {command state prompt} {
    set path [archiveInput [dict get $state archive]]
    try {
        set ch [::agent::openUtf8Pipe [list {*}$command --session-turn $path] $prompt]
        fconfigure $ch -translation binary
    } on error {message options} {
        if {[info exists ch]} {catch {close $ch}}
        cleanupInput $path
        return -options $options $message
    }
    return [list $ch $path]
}
proc ::agent::session::runTurn {command state prompt} {
    variable frameLimit
    lassign [openTurn $command $state $prompt] ch path
    try {
        set raw [read $ch [expr {$frameLimit+1}]]
        close $ch
        set ch {}
        return [validateTurn $state $prompt [parse $raw]]
    } finally {
        if {$ch ne {}} {catch {close $ch}}
        cleanupInput $path
    }
}
proc ::agent::session::readArchive {exe provider model path} {
    variable frameLimit
    if {$path eq {} || [string first "\u0000" $path]>=0} {error "Select a session archive"}
    set path [file normalize $path]
    set ch [::agent::openUtf8Pipe [list $exe --session-read $provider $model $path] {}]
    try {
        fconfigure $ch -translation binary
        set raw [read $ch [expr {$frameLimit+1}]]
        close $ch
        set ch {}
        set next [parse $raw]
        if {[dict get $next reply] ne {} || [dict get $next known]} {error "Invalid archive frame"}
        return $next
    } finally {if {$ch ne {}} {catch {close $ch}}}
}
proc ::agent::session::saveArchive {state path} {
    set archive [dict get $state archive]
    if {$archive eq {} || $path eq {} || [string first "\u0000" $path]>=0} {error "No session archive to save"}
    # Exclusive creation; never replace any existing file.
    set fd [open [file normalize $path] {WRONLY CREAT EXCL} 0600]
    try {
        fconfigure $fd -translation binary
        puts -nonewline $fd $archive
    } finally {close $fd}
}
proc ::agent::session::validateTurn {previous prompt next} {
    if {[dict get $next turns] != [dict get $previous turns]+1 ||
        [dict get $next bytes] != [dict get $previous bytes]+[::agent::utf8Bytes $prompt]+[::agent::utf8Bytes [dict get $next reply]]} {
        error "Native session did not commit exactly one complete turn"
    }
    return $next
}
