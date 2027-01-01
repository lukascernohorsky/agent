# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
source [file join [file dirname [info script]] option-env.tcl]
if {$argc!=1} {error "usage: sampling-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
set samplingKeys {AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED}
proc resetEnv {} {
    global samplingKeys
    foreach key [concat $samplingKeys {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL}] {unset -nocomplain ::env($key)}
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
        set args [list $exe $provider $base/sampling/$provider/$scenario abc]
        if {$interactive} {lappend args --interactive}
        set args [::agent::test::optionArgs $args $emptyKey sampling]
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
if {[string first {Sampling options (explicit integers;} [exec -- $exe --help]]<0} {error "Qualified sampling API missing"}
set fd [file tempfile temp];close $fd;file delete -- $temp;file mkdir $temp
try {
    foreach provider {ollama llama} {
        resetEnv
        # Any invalid configuration must fail locally before even a chat.
        foreach {key values} {
            AGENT_TEMPERATURE_MILLI {{} -1 +1 { 1} {1 } 0.1 2001 2e3 99999999999999999999}
            AGENT_TOP_P_MILLI {{} -1 +1 { 1} 0.5 1001 1e3 99999999999999999999}
            AGENT_TOP_K {{} -1 +1 0 {1 } 1.0 2147483648 99999999999999999999}
            AGENT_SEED {{} -1 +0 { 0} 0.0 2147483648 99999999999999999999}
        } {
            foreach value $values {
                set empty [::agent::test::setOptionValues [list $key $value]]
                lassign [invoke $provider invalid "hi\n/quit\n" 1 $empty] code reply report
                require {$code==2 && $reply eq {} && [string first "Invalid $key" $report]>=0} "Invalid $key was not rejected locally"
                unset -nocomplain ::env($key)
            }
        }
        lassign [invoke $provider plain "/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq {} && [regexp -all {Requested (temperature|top_p|top_k|seed): server default} $report]==4} {Unconfigured diagnostics unexpectedly enable sampling}
        lassign [invoke $provider plain hi 0] code reply report
        require {$code==0 && $reply eq "ready"} {Default one-shot changed}
        setGeneration $provider
        lassign [invoke $provider generation "hi\n/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [regexp -all {Requested (temperature|top_p|top_k|seed): server default} $report]==4} {Generation-only request changed sampling defaults}
        setSampling
        lassign [invoke $provider all "hi\n/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [string first {Requested temperature: 0.000 (not verified)} $report]>=0 && [string first {Requested top_p: 0.875 (not verified)} $report]>=0 && [string first {Requested seed: 0 (not verified; determinism not guaranteed)} $report]>=0 && [string first {Requested top_k: 40 (not verified)} $report]>=0} {Explicit sampling configuration missing}
        resetEnv
        set ::env(AGENT_TEMPERATURE_MILLI) 2000;set ::env(AGENT_TOP_K) 2147483647
        lassign [invoke $provider partial-k "hi\n/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [string first {Requested temperature: 2.000 (not verified)} $report]>=0 && [string first {Requested top_k: 2147483647 (not verified)} $report]>=0 && [string first {Requested top_p: server default} $report]>=0 && [string first {Requested seed: server default} $report]>=0} {Partial temperature/top_k request changed defaults}
        resetEnv
        set ::env(AGENT_TOP_P_MILLI) 0;set ::env(AGENT_SEED) 2147483647
        lassign [invoke $provider partial-seed "hi\n/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [string first {Requested top_p: 0.000 (not verified)} $report]>=0 && [string first {Requested seed: 2147483647} $report]>=0 && [string first {Requested temperature: server default} $report]>=0 && [string first {Requested top_k: server default} $report]>=0} {Partial top_p/seed request changed defaults}
        resetEnv;setGeneration $provider;setSampling
        lassign [invoke $provider rejected "hi\n/provider\n/history\n/status\n/quit\n"] code reply report
        require {$code==1 && $reply eq {} && [string first {History: 0 turns, 0 bytes} $report]>=0 && [string first {Session exit status so far: 1 (request failed)} $report]>=0} {Remote sampling rejection was hidden or added history}
        set archive [file join $temp "$provider sample.ag"]
        lassign [invoke $provider archive-start "hi\n/history-save $archive\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [string first {History saved: 1 complete turns, 7 bytes} $report]>=0} {Sampling archive source failed}
        set marker [expr {$provider eq "ollama"?"4f":"4c"}]
        set exact [binary format H* "414753455353310a${marker}0000000361626300000002000000026869000000057265616479"]
        require {[bytes $archive] eq $exact} {Archive stored sampling configuration or changed messages}
        lassign [invoke $provider archive-resume "/history-load $archive\n/provider\nagain\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [string first {History loaded: 1 complete turns, 7 bytes} $report]>=0 && [string first {Requested temperature: 0.000 (not verified)} $report]>=0 && [bytes $archive] eq $exact} {Resumed history did not retain current sampling config}
        resetEnv;set ::env(AGENT_TOP_P_MILLI) 1000
        lassign [invoke $provider archive-new-config "/history-load $archive\n/provider\nagain\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [string first {Requested temperature: server default} $report]>=0 && [string first {Requested top_p: 1.000 (not verified)} $report]>=0 && [bytes $archive] eq $exact} {Archive implicitly reinstated old sampling settings}
    }
} finally {file delete -force -- $temp}
puts "PASS: explicit sampling defaults/ranges/rejection and same or changed current configuration on archive replay, exact isolated wire both providers"
