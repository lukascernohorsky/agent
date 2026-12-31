# SPDX-License-Identifier: Apache-2.0
# Native FreeBSD qualification requires both running kernel and userland
# to be RELEASE, STABLE, CURRENT or numbered BETA/RC at or above 15.2.
namespace eval ::agent::ci {}
proc ::agent::ci::isFreeBSDRelease {version} {
    if {![regexp {^([1-9][0-9]*)\.(0|[1-9][0-9]*)-(?:RELEASE(?:-p(?:0|[1-9][0-9]*))?|STABLE|CURRENT|BETA[1-9][0-9]*|RC[1-9][0-9]*)$} \
            $version -> major minor]} {
        return 0
    }
    return [expr {$major > 15 || ($major == 15 && $minor >= 2)}]
}
proc ::agent::ci::checkFreeBSDVersions {running userland} {
    if {![isFreeBSDRelease $running] || ![isFreeBSDRelease $userland]} {
        error "Native FreeBSD tests require kernel and userland 15.2 or newer (RELEASE, STABLE, CURRENT, BETA or RC); running: $running; userland: $userland"
    }
}
proc ::agent::ci::checkNativeHost {} {
    if {$::tcl_platform(os) ne "FreeBSD"} return
    set running [string trim [exec -- freebsd-version -r]]
    set userland [string trim [exec -- freebsd-version -u]]
    puts "FreeBSD running kernel: $running; userland: $userland"
    checkFreeBSDVersions $running $userland
}
