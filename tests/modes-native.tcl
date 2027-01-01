# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: modes-native.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set root [file dirname [file dirname [file normalize [info script]]]]
set launcher [file join $root ui agent.tcl]
foreach arg {--help --help-commands --version} {
    if {[exec -- $exe $arg] ne [exec -- $exe --cli $arg]} {error "Explicit CLI mode changed $arg"}
}
foreach provider {ollama llama} {
    set args [list $provider http://127.0.0.1:1/no-chat local-demo --interactive]
    set input "/provider\n/status\n/quit\n"
    set legacy [exec -- $exe {*}$args << $input 2>@1]
    set modern [exec -- $exe --cli {*}$args << $input 2>@1]
    set dispatched [exec -- [info nameofexecutable] $launcher --cli $exe {*}$args << $input 2>@1]
    if {$legacy ne $modern || $legacy ne $dispatched || [string first {Session exit status so far: 0 (clean)} $legacy]<0} {
        error "Explicit CLI changed local interactive behavior ($provider)"
    }
    foreach command [list [list $exe] [list $exe --cli] [list [info nameofexecutable] $launcher --cli $exe]] {
        # Empty one-shot input is invalid and reaches no provider.
        set rc [catch {exec -- {*}$command $provider http://127.0.0.1:1/no-chat local-demo << {} 2>@1} report opts]
        if {!$rc || [lindex [dict get $opts -errorcode] 0] ne "CHILDSTATUS" ||
            [lindex [dict get $opts -errorcode] 2]!=2} {error "Explicit CLI changed empty-input status"}
    }
}
set rc [catch {exec -- $exe --tui-input << {} 2>@1} report opts]
if {!$rc || [lindex [dict get $opts -errorcode] 0] ne "CHILDSTATUS" ||
    [lindex [dict get $opts -errorcode] 2]!=2} {error "Native key helper accepted redirected input"}
puts "PASS: explicit native CLI and optional dispatcher preserve local output and exit statuses; key helper refuses redirected input"
