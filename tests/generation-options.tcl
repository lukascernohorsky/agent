# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc != 2} {error "usage: generation-options.tcl PATH_TO_AGENT LIBAI_FIXTURE"}
lassign $argv exe fixture
set exe [file normalize $exe]
set fixture [file normalize $fixture]
set dir [file dirname [file normalize [info script]]]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_LLAMA_MAX_TOKENS AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE} {unset -nocomplain ::env($key)}
set help [exec -- $exe --help]
foreach {marker script} {{Ollama generation options:} ollama-generation.tcl {llama generation options:} llama-generation.tcl} {
    if {[string first $marker $help] < 0} {
        if {[info exists ::env(AGENT_REQUIRE_OPTIONS)] && $::env(AGENT_REQUIRE_OPTIONS) eq "1"} {error "Required generation options unavailable: $marker"}
        puts "SKIP $script: installed libai does not support options"
    } else {
        exec -- [info nameofexecutable] $fixture [info nameofexecutable] [file join $dir $script] $exe >@stdout 2>@stderr
    }
}
