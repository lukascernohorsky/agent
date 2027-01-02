# SPDX-License-Identifier: Apache-2.0
# Explicit optional frontend dispatcher; Tcl/Tk is never loaded by native CLI.
set usage {Usage: tclsh agent.tcl --cli|--tui|--gui [--session] AGENT [PROVIDER URL MODEL]}
if {$argv eq {--help}} {puts $usage; exit 0}
if {[llength $argv]<2 || [lindex $argv 0] ni {--cli --tui --gui}} {
    puts stderr $usage
    exit 2
}
set mode [lindex $argv 0]
set keys 0
set session 0
if {$mode ne "--cli"} {
    while {[lindex $argv 1] in {--keys --session}} {
        set flag [lindex $argv 1]
        if {$flag eq "--keys" && $mode eq "--tui" && !$keys} {
            set keys 1
        } elseif {$flag eq "--session" && !$session} {
            set session 1
        } else {puts stderr $usage;exit 2}
        set argv [lreplace $argv 1 1]
    }
}
if {[llength $argv]<2} {puts stderr $usage; exit 2}
lassign $argv mode exe
set rest [lrange $argv 2 end]
set here [file dirname [file normalize [info script]]]
switch -- $mode {
    --cli {set command [list $exe --cli {*}$rest]}
    --tui {
        if {[llength $rest]!=3} {puts stderr $usage; exit 2}
        # Run TUI in this process so a terminated dispatcher cannot
        # orphan a child that owns terminal input settings.
        set argv [list --tui]
        if {$keys} {lappend argv --keys}
        if {$session} {lappend argv --session}
        lappend argv $exe {*}$rest
        set argc [llength $argv]
        source -encoding utf-8 [file join $here terminal.tcl]
        exit 0
    }
    --gui {
        if {[llength $rest]!=3} {puts stderr $usage; exit 2}
        set command [list [info nameofexecutable] -encoding utf-8 [file join $here gui.tcl]]
        if {$session} {lappend command --session}
        lappend command $exe {*}$rest
    }
}
try {
    exec -- {*}$command <@ stdin >@ stdout 2>@ stderr
} trap CHILDSTATUS {message options} {
    exit [lindex [dict get $options -errorcode] 2]
} on error {message options} {
    puts stderr "Unable to start requested Agent mode"
    exit 1
}
exit 0
