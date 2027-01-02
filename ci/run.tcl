# SPDX-License-Identifier: Apache-2.0
# Provider-independent native CI entry point, including token configuration regression.
set root [file dirname [file dirname [file normalize [info script]]]]
set make make
set stage {}
set libai {}
set fixture {}
set requireGui 0
set exeext [expr {$::tcl_platform(platform) eq "windows" ? ".exe" : ""}]
set makeFlags [list EXEEXT=$exeext]
foreach arg $argv {
    if {[regexp {^--make=(make|bmake|gmake)$} $arg -> value]} {set make $value
    } elseif {[regexp {^--stage=(.+)$} $arg -> value]} {set stage [file normalize $value]
    } elseif {[regexp {^--with-libai=(.+)$} $arg -> value]} {set libai [file normalize $value]
    } elseif {[regexp {^--fixture=(.+)$} $arg -> value]} {set fixture [file normalize $value]
    } elseif {$arg eq "--require-gui"} {set requireGui 1
    } else {error "Unknown option: $arg"}
}
source [file join $root ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
cd $root
# Qualification must not inherit a developer's optional sampling preferences.
foreach key {AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED AGENT_RESPONSE_FORMAT AGENT_CACHE_DETAILS AGENT_STOP_1 AGENT_STOP_2 AGENT_STOP_3 AGENT_STOP_4} {unset -nocomplain ::env($key)}
proc run {args} {
    puts [list {*}$args]
    if {[catch {exec {*}$args >@stdout 2>@stderr} message options]} {
        puts stderr "CI command failed: [list {*}$args]"
        return -options $options $message
    }
}
# Required native GUI qualification always reports the active fixture,
# including setup and cleanup, without changing optional local runs or
# leaking the trace setting into another test subprocess.
proc runGui {args} {
    global requireGui
    set hadGuiTrace [info exists ::env(AGENT_GUI_TRACE)]
    if {$hadGuiTrace} {set savedGuiTrace $::env(AGENT_GUI_TRACE)}
    try {
        if {$requireGui} {set ::env(AGENT_GUI_TRACE) 1}
        run {*}$args
    } finally {
        if {$hadGuiTrace} {
            set ::env(AGENT_GUI_TRACE) $savedGuiTrace
        } else {unset -nocomplain ::env(AGENT_GUI_TRACE)}
    }
}
run $make {*}$makeFlags TCLSH=[info nameofexecutable] check
run [info nameofexecutable] -encoding utf-8 tests/text.test
set ::env(AGENT_TEST_MAKE) $make
run [info nameofexecutable] tests/freebsd-baseline.test
unset ::env(AGENT_TEST_MAKE)
run [info nameofexecutable] tests/gui-exit.test
if {[auto_execok xvfb-run] ne {}} {
    set guiRunner {xvfb-run -a}
    runGui {*}$guiRunner [info nameofexecutable] -encoding utf-8 tests/gui.test
    runGui {*}$guiRunner [info nameofexecutable] tests/nativeui-cursor.gui.test ui
    runGui {*}$guiRunner [info nameofexecutable] tests/nativeui-appearance.gui.test ui
} elseif {[info exists ::env(DISPLAY)] || $::tcl_platform(platform) eq "windows" || $::tcl_platform(os) eq "Darwin"} {
    set guiRunner {}
    runGui [info nameofexecutable] -encoding utf-8 tests/gui.test
    runGui [info nameofexecutable] tests/nativeui-cursor.gui.test ui
    runGui [info nameofexecutable] tests/nativeui-appearance.gui.test ui
} elseif {$requireGui} {error "GUI test qualification requires a graphical environment"
} else {puts "SKIP GUI: no graphical environment"}
if {$libai ne {}} {
    set flags [list LIBAI_INCLUDE=[file join $libai include libai] LIBAI_ARCHIVE=[file join $libai lib libai.a]]
    run $make {*}$makeFlags {*}$flags all
    if {[info exists guiRunner]} {
        runGui {*}$guiRunner [info nameofexecutable] -encoding utf-8 tests/gui-workspace.test
    }
    # An omitted fixture must remain omitted, rather than accidentally
    # inheriting the Makefile's sibling-checkout default.
    run $make {*}$makeFlags {*}$flags LIBAI_FIXTURE=$fixture TCLSH=[info nameofexecutable] check-token-toggle
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-cache-details
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-runtime-context
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-model-catalog
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-model-info
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-session-archive
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-session-wire
    if {[info exists guiRunner]} {
        set ::env(AGENT_SESSION_FIXTURE) [file join $root build session-wire-on$exeext]
        try {runGui {*}$guiRunner [info nameofexecutable] -encoding utf-8 tests/gui-session.test} finally {
            unset ::env(AGENT_SESSION_FIXTURE)
        }
    }
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-history-turn-tools
    run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-output-capture
    if {$fixture ne {}} {
        set ::env(AGENT_REQUIRE_OPTIONS) 1
        set ::env(AGENT_REQUIRE_RESPONSE_FORMAT) 1
        set ::env(AGENT_REQUIRE_STOP_SEQUENCES) 1
        try {run $make {*}$makeFlags {*}$flags LIBAI_FIXTURE=$fixture TCLSH=[info nameofexecutable] integration} finally {unset ::env(AGENT_REQUIRE_OPTIONS) ::env(AGENT_REQUIRE_RESPONSE_FORMAT) ::env(AGENT_REQUIRE_STOP_SEQUENCES)}
    } else {
        run $make {*}$makeFlags {*}$flags TCLSH=[info nameofexecutable] check-native-draft
    }
    if {$stage ne {}} {
        run $make {*}$makeFlags {*}$flags install DESTDIR=$stage PREFIX=/usr/local
        run [file join $stage usr local bin agent$exeext] --version
        set installed [file join $stage usr local bin agent$exeext]
        foreach path [list [file join $root build agent$exeext] $installed] {
            set channel [open $path rb]
            try {lappend binaryBytes [read $channel]} finally {close $channel}
        }
        if {[lindex $binaryBytes 0] ne [lindex $binaryBytes 1]} {error "Installed agent differs from qualified executable"}
        run $installed --help-commands
        # The launcher is a test fixture, never an installed product file.
        set stagedLauncher [file join [file dirname $installed] cache-env$exeext]
        if {[file exists $stagedLauncher]} {error "Unexpected installed test launcher"}
        try {
            file copy [file join $root build cache-env$exeext] $stagedLauncher
            run [info nameofexecutable] tests/response-format-local.tcl $installed
            run [info nameofexecutable] tests/stop-local.tcl $installed
        } finally {file delete -- $stagedLauncher}
        run $make {*}$makeFlags install-frontends DESTDIR=$stage PREFIX=/usr/local
        run [info nameofexecutable] tests/install-frontends.tcl [file join $stage usr local]
        set installedUi [file join $stage usr local share agent]
        run [info nameofexecutable] tests/nativeui-cursor.test [file join $installedUi nativeui]
        run [info nameofexecutable] tests/nativeui-appearance.test $installedUi
        if {[info exists guiRunner]} {
            runGui {*}$guiRunner [info nameofexecutable] tests/nativeui-cursor.gui.test $installedUi
            runGui {*}$guiRunner [info nameofexecutable] tests/nativeui-appearance.gui.test $installedUi
        }
    }
} elseif {$stage ne {} || $fixture ne {}} {error "Specify --with-libai for integration or installation"}
