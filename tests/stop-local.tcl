# SPDX-License-Identifier: Apache-2.0
# Tcl startup may decode scripts using a non-UTF-8 system encoding.
# Re-source explicitly if the literal sentinel was decoded incorrectly.
if {"é" ne "\u00e9"} {source -encoding utf-8 [info script]; return}
# Explicit stop controls must not make any request, including old SDKs.
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
source [file join [file dirname [info script]] option-env.tcl]
if {$argc!=1} {error "usage: stop-local.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set available [expr {[string first {Stop sequences: AGENT_STOP_1..AGENT_STOP_4} [exec -- $exe --help]]>=0}]
if {!$available && [info exists ::env(AGENT_REQUIRE_STOP_SEQUENCES)] && $::env(AGENT_REQUIRE_STOP_SEQUENCES) eq "1"} {error "Required stop sequence API missing"}
encoding system utf-8
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED AGENT_RESPONSE_FORMAT AGENT_STOP_1 AGENT_STOP_2 AGENT_STOP_3 AGENT_STOP_4} {unset -nocomplain ::env($key)}
set ::env(no_proxy) 127.0.0.1
proc invoke {provider {emptyKey {}}} {
    global exe
    set fd [file tempfile diagnostic]
    try {
        set args [::agent::test::optionArgs [list $exe $provider http://127.0.0.1:1/no-chat abc --interactive] $emptyKey local]
        set failed [catch {exec -keepnewline -- {*}$args << "/provider\n/quit\n" 2>@ $fd} reply opts]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$failed} {
            if {[lindex [dict get $opts -errorcode] 0] ne "CHILDSTATUS"} {error $reply}
            set status [lindex [dict get $opts -errorcode] 2]
        } else {
            if {$reply ne {}} {error "Local diagnostic produced stdout"}
            set status 0
        }
        return [list $status $report]
    } finally {close $fd;file delete -- $diagnostic}
}
foreach provider {ollama llama} {
    lassign [invoke $provider] code report
    if {$code!=0 || [string first {Requested stop sequences: 0 (omitted; server default)} $report]<0} {error "Default stop diagnostics failed"}
    foreach values [list {AGENT_STOP_1 END} {AGENT_STOP_1 { }} [list AGENT_STOP_1 [string repeat é 128]] {AGENT_STOP_1 A AGENT_STOP_2 B AGENT_STOP_3 C AGENT_STOP_4 D}] {
        foreach {k v} $values {set ::env($k) $v}
        lassign [invoke $provider] code report
        if {$available} {
            if {$code!=0 || [string first "Requested stop sequences: [expr {[llength $values]/2}] (server preference" $report]<0} {error "Valid stop configuration failed"}
        } elseif {$code!=2 || [string first {Stop sequences require a newer libai build} $report]<0} {error "Legacy SDK silently accepted unsupported stop mode"}
        foreach {k v} $values {unset -nocomplain ::env($k)}
    }
    foreach values [list {AGENT_STOP_1 {}} {AGENT_STOP_1 A AGENT_STOP_2 {}} {AGENT_STOP_1 A AGENT_STOP_2 B AGENT_STOP_3 {}} {AGENT_STOP_1 A AGENT_STOP_2 B AGENT_STOP_3 C AGENT_STOP_4 {}} {AGENT_STOP_2 A} {AGENT_STOP_1 A AGENT_STOP_3 B} {AGENT_STOP_1 A AGENT_STOP_2 A} [list AGENT_STOP_1 [string repeat é 129]] [list AGENT_STOP_1 "\x7f"]] {
        set empty [::agent::test::setOptionValues $values]
        lassign [invoke $provider $empty] code report
        if {$code!=2 || ($available && [string first {Invalid AGENT_STOP} $report]<0) || (!$available && [string first {Stop sequences require a newer libai build} $report]<0)} {error "Invalid/unsupported stop configuration not rejected"}
        foreach {k v} $values {unset -nocomplain ::env($k)}
    }
}
puts "PASS: local stop sequence controls, exact UTF-8 byte limit and old SDK refusal (API available=$available)"
