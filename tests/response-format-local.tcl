# SPDX-License-Identifier: Apache-2.0
# Explicit format controls must not make any request, including old SDKs.
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
source [file join [file dirname [info script]] option-env.tcl]
if {$argc!=1} {error "usage: response-format-local.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set available [expr {[string first {Response format: AGENT_RESPONSE_FORMAT=text|json-object} [exec -- $exe --help]]>=0}]
if {!$available && [info exists ::env(AGENT_REQUIRE_RESPONSE_FORMAT)] && $::env(AGENT_REQUIRE_RESPONSE_FORMAT) eq "1"} {error "Required JSON-object response API missing"}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED AGENT_RESPONSE_FORMAT} {unset -nocomplain ::env($key)}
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
    foreach value {unset text json-object {} json JSON-OBJECT {json-object } { text} unknown} {
        set empty {}
        if {$value eq "unset"} {unset -nocomplain ::env(AGENT_RESPONSE_FORMAT)} else {set empty [::agent::test::setOptionValues [list AGENT_RESPONSE_FORMAT $value]]}
        lassign [invoke $provider $empty] code report
        if {$value in {unset text}} {
            if {$code!=0 || [string first {Requested response format: text (default)} $report]<0} {error "Default text failed"}
        } elseif {$value eq "json-object" && $available} {
            if {$code!=0 || [string first {Requested response format: json-object} $report]<0} {error "Structured diagnostics failed"}
        } elseif {$value eq "json-object"} {
            if {$code!=2 || [string first {JSON-object response mode requires a newer libai build} $report]<0} {error "Legacy SDK silently accepted unsupported mode"}
        } elseif {$code!=2 || [string first {Invalid AGENT_RESPONSE_FORMAT} $report]<0} {error "Invalid mode was not rejected"}
    }
}
puts "PASS: local response-format controls and unsupported SDK rejection (JSON API available=$available)"
