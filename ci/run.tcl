# SPDX-License-Identifier: Apache-2.0
# Provider-independent native CI entry point.
set root [file dirname [file dirname [file normalize [info script]]]]
cd $root
set make make
set stage {}
foreach arg $argv {
    if {[regexp {^--make=(make|bmake|gmake)$} $arg -> value]} {set make $value
    } elseif {[regexp {^--stage=(.+)$} $arg -> value]} {set stage [file normalize $value]
    } else {error "Unknown option: $arg"}
}
proc run {args} {
    puts [list {*}$args]
    exec {*}$args >@stdout 2>@stderr
}
run $make check
# Full integration requires an independently supplied libai installation.
if {$stage ne {}} {error "Agent staged installation requires libai; run make install explicitly"}
