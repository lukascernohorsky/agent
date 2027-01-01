# SPDX-License-Identifier: Apache-2.0
# Tcl's Windows env array treats assignment of an empty string as deletion.
# Use the native fixture for a genuinely present-empty option. The fixture
# itself permits only allowlisted options, providers and local endpoints.
namespace eval ::agent::test {}
proc ::agent::test::optionArgs {args emptyKey mode {launcher {}}} {
    if {$emptyKey eq {}} {return $args}
    set exe [file normalize [lindex $args 0]]
    if {$launcher eq {}} {
        set suffix [expr {$::tcl_platform(platform) eq "windows" ? ".exe" : ""}]
        set launcher [file join [file dirname $exe] cache-env$suffix]
    }
    set launcher [file normalize $launcher]
    if {[file isfile $launcher]} {
        set sibling [file join [file dirname $launcher] [expr {$::tcl_platform(platform) eq "windows" ? "agent.exe" : "agent"}]]
        if {[file normalize $sibling] ne $exe} {error "Native launcher must be beside the tested agent executable"}
        return [list $launcher [lindex $args 1] $emptyKey $mode]
    }
    if {$::tcl_platform(platform) eq "windows"} {error "Native empty-option launcher missing; run make build/cache-env.exe"}
    # Standalone POSIX tests retain their historical direct invocation.
    set ::env($emptyKey) {}
    return $args
}

# Assign nonempty values through the normal environment path; explicit empty
# has a separate native fixture argument. Current tests need one empty value
# per case (other options may be nonempty to exercise cross-option rules).
proc ::agent::test::setOptionValues {pairs} {
    set empty {}
    foreach {key value} $pairs {
        if {$value eq {}} {
            if {$empty ne {}} {error "Only one explicit empty option per case"}
            unset -nocomplain ::env($key)
            set empty $key
        } else {
            set ::env($key) $value
        }
    }
    return $empty
}
