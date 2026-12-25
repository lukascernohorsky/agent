# SPDX-License-Identifier: Apache-2.0
# Tcltest's normal cleanup exits with status 0 in a noninteractive Tk
# process. Preserve the result and let our test entry point own exit.
proc finishGuiTests {} {
    set failed $::tcltest::numTests(Failed)
    ::tcltest::testConstraint interactive 1
    ::tcltest::cleanupTests
    if {[llength [info commands destroy]]} {destroy .}
    exit [expr {$failed != 0}]
}
