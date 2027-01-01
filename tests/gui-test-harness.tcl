# SPDX-License-Identifier: Apache-2.0
# Keep tcltest's arguments separate from the application's launcher
# arguments, even if an ordinary fixture source fails.
proc sourceGuiFixture {path args} {
    set savedArgv $::argv
    set savedArgc $::argc
    try {
        set ::argv $args
        set ::argc [llength $args]
        uplevel #0 [list source -encoding utf-8 $path]
    } finally {
        set ::argv $savedArgv
        set ::argc $savedArgc
    }
}
proc guiQualificationTrace {phase} {
    if {[info exists ::env(AGENT_GUI_TRACE)] && $::env(AGENT_GUI_TRACE) eq "1"} {
        puts "Native GUI phase: $phase"
        flush stdout
    }
}
# Tcltest's own verbose "start" is emitted after -setup. The additional
# enter/leave markers identify a stalled setup or cleanup too. Print
# only the test name and completion code, never the command/body/input.
proc guiQualificationTestEnter {command operation} {
    guiQualificationTrace [list test-enter [lindex $command 1]]
}
proc guiQualificationTestLeave {command code result operation} {
    guiQualificationTrace [list test-leave [lindex $command 1] code $code]
}
proc guiQualificationUpdateEnter {command operation} {
    set mode [expr {[lindex $command 1] eq "idletasks" ? "idletasks" : "events"}]
    guiQualificationTrace [list update-enter $mode]
}
proc guiQualificationUpdateLeave {command code result operation} {
    set mode [expr {[lindex $command 1] eq "idletasks" ? "idletasks" : "events"}]
    guiQualificationTrace [list update-leave $mode code $code]
}
proc configureGuiTestHarness {traceNativeUpdate} {
    # Querying a configurable option forces Tcltest's lazy command-line
    # parsing while argv/argc still hold the actual test-runner options.
    set verbose [::tcltest::configure -verbose]
    if {![info exists ::env(AGENT_GUI_TRACE)] || $::env(AGENT_GUI_TRACE) ne "1"} {return}
    ::tcltest::configure -verbose [concat $verbose {start pass}]
    trace add execution ::tcltest::test enter guiQualificationTestEnter
    trace add execution ::tcltest::test leave guiQualificationTestLeave
    if {$traceNativeUpdate} {
        trace add execution update enter guiQualificationUpdateEnter
        trace add execution update leave guiQualificationUpdateLeave
    }
}
