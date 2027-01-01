# SPDX-License-Identifier: Apache-2.0
# Tcl startup may decode scripts using a non-UTF-8 system encoding.
# Re-source explicitly if the literal sentinel was decoded incorrectly.
if {"é" ne "\u00e9"} {source -encoding utf-8 [info script]; return}
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
source [file join [file dirname [info script]] option-env.tcl]
if {$argc!=1} {error "usage: stop-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
set samplingKeys {AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED}
proc resetEnv {} {
    global samplingKeys
    foreach key [concat $samplingKeys {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_RESPONSE_FORMAT AGENT_STOP_1 AGENT_STOP_2 AGENT_STOP_3 AGENT_STOP_4}] {unset -nocomplain ::env($key)}
}
proc setSampling {} {
    foreach {key val} {AGENT_TEMPERATURE_MILLI 0000 AGENT_TOP_P_MILLI 0875 AGENT_TOP_K 0040 AGENT_SEED 000} {set ::env($key) $val}
}
proc setGeneration {provider} {
    if {$provider eq "ollama"} {set ::env(AGENT_OLLAMA_NUM_CTX) 32768;set ::env(AGENT_OLLAMA_NUM_PREDICT) 4096} else {set ::env(AGENT_LLAMA_MAX_TOKENS) 4096}
}
proc invoke {provider scenario input {interactive 1} {emptyKey {}}} {
    global exe base
    set ofd [file tempfile output];set dfd [file tempfile diagnostic]
    try {
        set args [list $exe $provider $base/stop/$provider/$scenario abc]
        if {$interactive} {lappend args --interactive}
        set args [::agent::test::optionArgs $args $emptyKey stop]
        set rc [catch {exec -- {*}$args << $input >@ $ofd 2>@ $dfd} msg options]
        set status 0
        if {$rc} {
            if {[lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS"} {error $msg}
            set status [lindex [dict get $options -errorcode] 2]
        }
        flush $ofd;seek $ofd 0;flush $dfd;seek $dfd 0
        return [list $status [read $ofd] [read $dfd]]
    } finally {close $ofd;close $dfd;file delete -- $output $diagnostic}
}
proc require {condition description} {if {![uplevel 1 [list expr $condition]]} {error $description}}
proc bytes {path} {set fd [open $path rb];try {return [read $fd]} finally {close $fd}}
# Preserve valid UTF-8 in the child environment even with a C locale.
encoding system utf-8
if {[string first {Stop sequences: AGENT_STOP_1..AGENT_STOP_4} [exec -- $exe --help]]<0} {error "Qualified stop API missing"}
set fd [file tempfile temp];close $fd;file delete -- $temp;file mkdir $temp
try {
    foreach provider {ollama llama} {
        resetEnv
        foreach invalid [list {AGENT_STOP_2 A} {AGENT_STOP_1 A AGENT_STOP_3 B} {AGENT_STOP_1 {}} {AGENT_STOP_1 A AGENT_STOP_2 {}} {AGENT_STOP_1 A AGENT_STOP_2 B AGENT_STOP_3 {}} {AGENT_STOP_1 A AGENT_STOP_2 B AGENT_STOP_3 C AGENT_STOP_4 {}} {AGENT_STOP_1 A AGENT_STOP_2 A} [list AGENT_STOP_1 [string repeat x 257]] [list AGENT_STOP_1 "\x7f"] [list AGENT_STOP_1 "\x01"]] {
            resetEnv
            set empty [::agent::test::setOptionValues $invalid]
            lassign [invoke $provider invalid first 0 $empty] code reply report
            require {$code==2 && $reply eq {} && [string first {Invalid AGENT_STOP} $report]>=0} {Invalid stop settings made a request}
        }
        resetEnv
        lassign [invoke $provider plain first 0] code reply report
        require {$code==0 && $reply eq "END remains"} {Unset stop changed default}
        set ::env(AGENT_STOP_1) END
        lassign [invoke $provider one "first\n/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq "END remains\n" && [string first {Requested stop sequences: 1 (server preference; not verified; values hidden)} $report]>=0 && [string first END $report]<0} {Stop text was stripped or disclosed}
        setGeneration $provider;set ::env(AGENT_RESPONSE_FORMAT) json-object
        set ::env(AGENT_TOP_P_MILLI) 875;set ::env(AGENT_SEED) 0
        set ::env(AGENT_STOP_2) "ä雪"
        set ::env(AGENT_STOP_3) " x,y "
        set ::env(AGENT_STOP_4) "\t\n\r\"\\"
        lassign [invoke $provider all "first\n/provider\n/quit\n"] code reply report
        set valid {{"value":"END remains"}}
        require {$code==0 && $reply eq "$valid\n" && [string first {Requested stop sequences: 4} $report]>=0 && [string first {Requested response format: json-object} $report]>=0} {Stop list lost generation/sampling/JSON settings}
        resetEnv;set ::env(AGENT_STOP_1) [string repeat x 256]
        lassign [invoke $provider long first 0] code reply report
        require {$code==0 && $reply eq "END remains"} {Exact 256 byte stop refused}
        set ::env(AGENT_STOP_1) END
        set archive [file join $temp "$provider session.ag"]
        lassign [invoke $provider archive-start "first\n/history-save $archive\n/quit\n"] code reply report
        require {$code==0 && $reply eq "END remains\n" && [string first {History saved: 1 complete turns} $report]>=0} {Archive with stop sequence failed}
        set exact [bytes $archive]
        set ::env(AGENT_STOP_1) OTHER
        lassign [invoke $provider archive-resume "/history-load $archive\nagain\n/quit\n"] code reply report
        require {$code==0 && $reply eq "END remains\n" && [bytes $archive] eq $exact} {Resume altered archive or stop configuration}
        resetEnv
        lassign [invoke $provider archive-unset "/history-load $archive\n/provider\nagain\n/quit\n"] code reply report
        require {$code==0 && $reply eq "END remains\n" && [bytes $archive] eq $exact && [string first {Requested stop sequences: 0 (omitted; server default)} $report]>=0} {Archive reinstated old stop preferences}
    }
} finally {file delete -force -- $temp}
puts "PASS: exact stop sequence defaults, UTF-8, bound, combined settings and archive replay for both providers; no local stripping"
