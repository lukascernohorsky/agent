# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
# Validate staged frontend files and exercise installed scripts locally.
if {[llength $argv] != 1} {error "Usage: tclsh install-frontends.tcl PREFIX"}
set prefix [file normalize [lindex $argv 0]]
set root [file dirname [file dirname [file normalize [info script]]]]
set installed [file join $prefix share agent]
proc bytes {path} {
    set fd [open $path rb]
    try {return [read $fd]} finally {close $fd}
}
foreach name {terminal.tcl gui.tcl text.tcl} {
    set path [file join $installed $name]
    if {![file isfile $path] || [bytes $path] ne [bytes [file join $root ui $name]]} {
        error "Missing or differing installed frontend: $name"
    }
}
foreach {name launch} {terminal tclsh gui wish} {
    set path [file join $installed $name.tcl]
    if {[exec -- [info nameofexecutable] $path --help] ne "Usage: $launch $name.tcl AGENT PROVIDER URL MODEL"} {
        error "Installed frontend help differs: $name"
    }
    set rc [catch {exec -- [info nameofexecutable] $path 2>@1} result options]
    if {!$rc || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" ||
        [lindex [dict get $options -errorcode] 2] != 2} {
        error "Installed frontend invalid argument status differs: $name"
    }
}
# Exercise actual installed terminal and its sibling helper, with no live
# provider or executable. Only local /help, /status and /quit are sent.
set terminal [file join $installed terminal.tcl]
set absent [file join $prefix share agent "missing-agent-[pid]"]
set output [exec -- [info nameofexecutable] $terminal $absent ollama unused unused << "/help\n/status\n/quit\n"]
if {[string first {Local commands: /help, /status, /quit} $output] < 0 ||
    [string first {Session: 0 completed, 0 failed, 0 rejected; exit status so far: 0} $output] < 0} {
    error "Installed terminal local commands differ"
}
puts "PASS: installed frontend files, headless help, invalid argv and local terminal commands"
