# SPDX-License-Identifier: Apache-2.0
# Provider-independent native CI entry point, including token configuration regression.
set root [file dirname [file dirname [file normalize [info script]]]]
set make make
set stage {}
set libai {}
set fixture {}
foreach arg $argv {
    if {[regexp {^--make=(make|bmake|gmake)$} $arg -> value]} {set make $value
    } elseif {[regexp {^--stage=(.+)$} $arg -> value]} {set stage [file normalize $value]
    } elseif {[regexp {^--with-libai=(.+)$} $arg -> value]} {set libai [file normalize $value]
    } elseif {[regexp {^--fixture=(.+)$} $arg -> value]} {set fixture [file normalize $value]
    } else {error "Unknown option: $arg"}
}
source [file join $root ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
cd $root
proc run {args} {
    puts [list {*}$args]
    if {[catch {exec {*}$args >@stdout 2>@stderr} message options]} {
        puts stderr "CI command failed: [list {*}$args]"
        return -options $options $message
    }
}
run $make check
run [info nameofexecutable] tests/text.test
run [info nameofexecutable] tests/freebsd-baseline.test
if {[auto_execok xvfb-run] ne {}} {
    run xvfb-run -a [info nameofexecutable] tests/gui.test
} elseif {[info exists ::env(DISPLAY)] || $::tcl_platform(platform) eq "windows" || $::tcl_platform(os) eq "Darwin"} {
    run [info nameofexecutable] tests/gui.test
} else {puts "SKIP GUI: no graphical environment"}
if {$libai ne {}} {
    set flags [list LIBAI_INCLUDE=[file join $libai include libai] LIBAI_ARCHIVE=[file join $libai lib libai.a]]
    run $make {*}$flags all
    run $make {*}$flags TCLSH=[info nameofexecutable] check-token-toggle
    if {$fixture ne {}} {run $make {*}$flags LIBAI_FIXTURE=$fixture TCLSH=[info nameofexecutable] integration}
    if {$stage ne {}} {
        run $make {*}$flags install DESTDIR=$stage PREFIX=/usr/local
        run [file join $stage usr local bin agent] --version
        run $make install-frontends DESTDIR=$stage PREFIX=/usr/local
        run [info nameofexecutable] tests/install-frontends.tcl [file join $stage usr local]
    }
} elseif {$stage ne {} || $fixture ne {}} {error "Specify --with-libai for integration or installation"}
