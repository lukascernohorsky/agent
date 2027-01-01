# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
source [file join [file dirname [info script]] option-env.tcl]
if {$argc!=1} {error "usage: response-format-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
set samplingKeys {AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED}
proc resetEnv {} {
    global samplingKeys
    foreach key [concat $samplingKeys {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_RESPONSE_FORMAT}] {unset -nocomplain ::env($key)}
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
        set args [list $exe $provider $base/format/$provider/$scenario abc]
        if {$interactive} {lappend args --interactive}
        set args [::agent::test::optionArgs $args $emptyKey format]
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
if {[string first {Response format: AGENT_RESPONSE_FORMAT=text|json-object} [exec -- $exe --help]]<0} {error "Qualified response format API missing"}
set fd [file tempfile temp];close $fd;file delete -- $temp;file mkdir $temp
try {
    foreach provider {ollama llama} {
        resetEnv
        foreach value {{} json JSON-OBJECT {json-object } { text} unknown} {
            set empty [::agent::test::setOptionValues [list AGENT_RESPONSE_FORMAT $value]]
            lassign [invoke $provider invalid first 0 $empty] code reply report
            require {$code==2 && $reply eq {} && [string first {Invalid AGENT_RESPONSE_FORMAT} $report]>=0} {Invalid response format was not rejected locally}
        }
        resetEnv
        lassign [invoke $provider plain first 0] code reply report
        require {$code==0 && $reply eq "ready"} {Default text wire changed}
        set ::env(AGENT_RESPONSE_FORMAT) text
        lassign [invoke $provider text "first\n/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [string first {Requested response format: text (default)} $report]>=0} {Explicit text unexpectedly changed wire}
        set ::env(AGENT_RESPONSE_FORMAT) json-object
        setGeneration $provider
        set ::env(AGENT_TOP_P_MILLI) 875
        set ::env(AGENT_SEED) 0
        set valid {{ "answer": [1,true] }}
        lassign [invoke $provider all "first\n/provider\n/quit\n"] code reply report
        require {$code==0 && $reply eq "$valid\n" && [string first {Requested response format: json-object} $report]>=0} {Valid exact JSON response or combined settings failed}
        resetEnv
        set ::env(AGENT_RESPONSE_FORMAT) json-object
        foreach scenario {array duplicate trailing truncated} {
            lassign [invoke $provider $scenario "first\n/history\n/quit\n"] code reply report
            require {$code==1 && $reply eq {} && [string first {History: 0 turns, 0 bytes} $report]>=0} "Malformed response $scenario was exposed or retained"
        }
        set archive [file join $temp "$provider session.ag"]
        lassign [invoke $provider retry "/draft-begin\nfirst\n/draft-end\n/draft-send\n/history\n/draft-info\n/draft-send\n/history\n/history-save $archive\n/quit\n"] code reply report
        require {$code==1 && $reply eq "$valid\n" && [string first {History: 0 turns, 0 bytes} $report]>=0 && [string first {Staged draft retained} $report]>=0 && [string first {History saved: 1 complete turns} $report]>=0} {Malformed staged send did not retain draft for explicit successful retry}
        set exact [bytes $archive]
        set ::env(AGENT_RESPONSE_FORMAT) text
        lassign [invoke $provider archive-text "/history-load $archive\n/provider\nagain\n/quit\n"] code reply report
        require {$code==0 && $reply eq "ready\n" && [bytes $archive] eq $exact && [string first {Requested response format: text (default)} $report]>=0} {Archive restored stale JSON mode or altered text}
        set ::env(AGENT_RESPONSE_FORMAT) json-object
        lassign [invoke $provider archive-json "/history-load $archive\nagain\n/quit\n"] code reply report
        require {$code==0 && $reply eq "$valid\n" && [bytes $archive] eq $exact} {Archive replay did not use current JSON mode}
    }
} finally {file delete -force -- $temp}
puts "PASS: exact response format defaults, combined sampling, malformed response rejection, staged retry and archive replay for both providers"
