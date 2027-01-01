# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc ni {1 2}} {error "usage: cache-local.tcl PATH_TO_AGENT ?PATH_TO_EMPTY_ENV_LAUNCHER?"}
set emptyLauncher [expr {$argc == 2 ? [file normalize [lindex $argv 1]] : {}}]
if {$::tcl_platform(platform) eq "windows" && $emptyLauncher eq {}} {
    error "Native empty-environment launcher required on Windows"
}
set exe [file normalize [lindex $argv 0]]
if {$emptyLauncher ne {} && [file normalize [file join [file dirname $emptyLauncher] [expr {$::tcl_platform(platform) eq "windows" ? "agent.exe" : "agent"}]]] ne $exe} {
    error "Native launcher must be beside the tested agent executable"
}
set enabled [expr {[string first {Cache details: AGENT_CACHE_DETAILS=} [exec -- $exe --help]]>=0}]
foreach key {AGENT_CACHE_DETAILS AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED AGENT_RESPONSE_FORMAT AGENT_STOP_1 AGENT_STOP_2 AGENT_STOP_3 AGENT_STOP_4} {unset -nocomplain ::env($key)}
set ::env(no_proxy) 127.0.0.1
proc invoke {provider interactive {empty 0}} {
    global exe emptyLauncher
    set fd [file tempfile diagnostic]
    set out [file tempfile output]
    try {
        set args [list $exe $provider http://127.0.0.1:1/no-chat abc]
        if {$interactive} {lappend args --interactive}
        if {$empty && $emptyLauncher ne {}} {set args [list $emptyLauncher $provider $exe]}
        set code [catch {exec -- {*}$args << "/provider\n/usage\n/quit\n" >@ $out 2>@ $fd} reply opts]
        flush $fd; seek $fd 0; set report [read $fd]
        if {$code} {
            if {[lindex [dict get $opts -errorcode] 0] ne "CHILDSTATUS"} {error $reply}
            set rc [lindex [dict get $opts -errorcode] 2]
        } else {set rc 0}
        flush $out;seek $out 0
        if {[read $out] ne {}} {error "Unexpected output"}
        return [list $rc $report]
    } finally {close $fd;close $out;file delete -- $diagnostic $output}
}
foreach provider {ollama llama} {
    # An absent variable is the legacy opt-out, not an explicit empty value.
    unset -nocomplain ::env(AGENT_CACHE_DETAILS)
    lassign [invoke $provider 1] rc report
    if {$rc || [string first {Cached input tokens} $report]>=0} {error "Absent cache option altered legacy diagnostics"}
    # Tcl on Windows removes an environment variable assigned an empty string.
    # The native launcher sets the actual process environment instead.
    if {$emptyLauncher eq {}} {set ::env(AGENT_CACHE_DETAILS) {}}
    lassign [invoke $provider 1 1] rc report
    if {$rc!=2 || [string first {Invalid AGENT_CACHE_DETAILS} $report]<0} {error "Explicit empty cache option not refused"}
    foreach v {true 01 2 { 1} -1} {
        set ::env(AGENT_CACHE_DETAILS) $v
        lassign [invoke $provider 1] rc report
        if {$rc!=2 || [string first {Invalid AGENT_CACHE_DETAILS} $report]<0} {error "Invalid cache option: $v"}
    }
    set ::env(AGENT_CACHE_DETAILS) 1
    lassign [invoke $provider 0] rc report
    if {$rc!=2 || [string first {requires --interactive} $report]<0} {error "Noninteractive cache option not refused"}
    lassign [invoke $provider 1] rc report
    if {$enabled} {
        if {$rc || [string first {Cache details: enabled} $report]<0 || [string first {Cached input tokens unavailable} $report]<0} {error "Explicit cache unavailable diagnostics"}
    } elseif {$rc!=2 || [string first {Cache details require token usage support and newer libai build} $report]<0} {error "Unsupported cache option not refused"}
    set ::env(AGENT_CACHE_DETAILS) 0
    lassign [invoke $provider 1] rc report
    if {$rc || [string first {Cached input tokens} $report]>=0} {error "Disabled cache altered legacy diagnostics"}
    unset ::env(AGENT_CACHE_DETAILS)
}
puts "PASS: local cache diagnostics opt-in, invalid values and older SDK/token-off refusal (API available=$enabled)"
