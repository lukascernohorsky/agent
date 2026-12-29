# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: cache-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
if {[string first {Cache details: AGENT_CACHE_DETAILS=} [exec -- $exe --help]]<0} {error "Qualified cache API missing"}
foreach key {AGENT_CACHE_DETAILS AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED AGENT_RESPONSE_FORMAT AGENT_STOP_1 AGENT_STOP_2 AGENT_STOP_3 AGENT_STOP_4} {unset -nocomplain ::env($key)}
proc invoke {provider scenario input} {
    global exe base
    set ofd [file tempfile output];set dfd [file tempfile diagnostic]
    try {
        set rc [catch {exec -- $exe $provider $base/cache/$provider/$scenario abc --interactive << $input >@ $ofd 2>@ $dfd} msg options]
        set status 0
        if {$rc} {if {[lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS"} {error $msg};set status [lindex [dict get $options -errorcode] 2]}
        flush $ofd;seek $ofd 0;flush $dfd;seek $dfd 0
        return [list $status [read $ofd] [read $dfd]]
    } finally {close $ofd;close $dfd;file delete -- $output $diagnostic}
}
proc require {condition description} {if {![uplevel 1 [list expr $condition]]} {error $description}}
set cumulative [expr {[string first {Process cache summary:} [exec -- $exe --help]]>=0}]
set fraction [expr {[string first {Process cache fraction:} [exec -- $exe --help]]>=0}]
foreach provider {ollama llama} {
    set ::env(AGENT_CACHE_DETAILS) 1
    set ::env(AGENT_CONTEXT_TOKENS) 100
    set fd [file tempfile archive];close $fd;file delete -- $archive
    try {
        lassign [invoke $provider cycle "/usage\n/output-total\none\n/usage\n/output-total\ntwo\n/usage\n/output-total\nthree\n/usage\n/output-total\nfour\n/usage\n/output-total\nfive\n/usage\n/output-total\n/history-save $archive\n/undo\n/usage\n/output-total\n/history-load $archive\n/usage\n/output-total\n/clear\n/usage\n/output-total\n/quit\n"] rc output report
        set fd [open $archive rb];try {set archived [read $fd]} finally {close $fd}
        require {[string first {AGENT_CACHE_DETAILS} $archived]<0 && [string first {cached_input} $archived]<0 && [string first {Last cached input tokens} $archived]<0 && [string first {Process successful detailed completions} $archived]<0 && [string first {Measured cached input sum} $archived]<0 && [string first {Measured paired cached fraction} $archived]<0 && [string first {Process visible output:} $archived]<0} {Archive stored cache settings or diagnostics}
    } finally {file delete -- $archive}
    require {$rc==1 && $output eq "ok\nok\nok\nok\n"} {Failure was not isolated from successful transcript}
    if {[string first {Process visible output: unavailable} $report]>=0} {
        require {[regexp -all {Process visible output: unavailable} $report]==9} {Legacy cumulative query count differs}
    } else {
        set observed [regexp -all -inline {Process visible output: [0-9]+ completed replies; [0-9]+ bytes; [0-9]+ logical lines; [0-9]+ LF breaks} $report]
        set expected [lmap count {0 1 1 2 3 4 4 4 4} {format {Process visible output: %d completed replies; %d bytes; %d logical lines; 0 LF breaks} $count [expr {$count*2}] $count}]
        require {$observed eq $expected} {Detailed cumulative output differs}
    }
    set lines [regexp -all -inline {Last cached input tokens: [0-9]+ \(subset of input\)|Cached input tokens unavailable|Last uncached input tokens: [0-9]+|Uncached input tokens unavailable} $report]
    require {$lines eq [list {Cached input tokens unavailable} {Uncached input tokens unavailable} {Last cached input tokens: 40 (subset of input)} {Last uncached input tokens: 60} {Last cached input tokens: 40 (subset of input)} {Last uncached input tokens: 60} {Last cached input tokens: 0 (subset of input)} {Last uncached input tokens: 100} {Cached input tokens unavailable} {Uncached input tokens unavailable} {Last cached input tokens: 30 (subset of input)} {Uncached input tokens unavailable} {Cached input tokens unavailable} {Uncached input tokens unavailable} {Cached input tokens unavailable} {Uncached input tokens unavailable} {Cached input tokens unavailable} {Uncached input tokens unavailable}]} "Cache known/unknown/failure/history invalidation mismatch: $lines"
    if {$cumulative} {
        set counts [regexp -all -inline {Process successful detailed completions: [0-9]+} $report]
        set expected [lmap n {0 1 1 2 3 4 4 4 4} {format {Process successful detailed completions: %d} $n}]
        require {$counts eq $expected} "Cumulative completion accounting mismatch: $counts"
        set cache [regexp -all -inline {Measured cached input sum: [0-9]+ tokens \([0-9]+/[0-9]+ completions\)} $report]
        set paired [regexp -all -inline {Measured paired uncached input sum: [0-9]+ tokens \([0-9]+/[0-9]+ completions\)} $report]
        set cacheExpected [lmap {sum measured count} {40 1 1 40 1 1 40 2 2 40 2 3 70 3 4 70 3 4 70 3 4 70 3 4} {format {Measured cached input sum: %d tokens (%d/%d completions)} $sum $measured $count}]
        set pairedExpected [lmap {sum measured count} {60 1 1 60 1 1 160 2 2 160 2 3 160 2 4 160 2 4 160 2 4 160 2 4} {format {Measured paired uncached input sum: %d tokens (%d/%d completions)} $sum $measured $count}]
        require {$cache eq $cacheExpected && $paired eq $pairedExpected} "Partial measured coverage mismatch: $cache / $paired"
    }
    if {$fraction} {
        set observed [regexp -all -inline {Measured paired cached fraction: [0-9]+/[0-9]+ tokens \([0-9]+/[0-9]+ completions\)} $report]
        set expected [lmap {cache input measured count} {40 100 1 1 40 100 1 1 40 200 2 2 40 200 2 3 40 200 2 4 40 200 2 4 40 200 2 4 40 200 2 4} {format {Measured paired cached fraction: %d/%d tokens (%d/%d completions)} $cache $input $measured $count}]
        require {$observed eq $expected && [regexp -all {Measured paired cached fraction:} $report]==8} "Exact process cache fraction mismatch: $observed"
    } else {
        require {[string first {Measured paired cached fraction:} $report]<0} {Old SDK unexpectedly reports new fraction}
    }
    require {[regexp -all {Context budget reached} $report]==3} {Cache incorrectly subtracted from total input budget}
    foreach opt {0 unset} {
        if {$opt eq "unset"} {unset ::env(AGENT_CACHE_DETAILS)} else {set ::env(AGENT_CACHE_DETAILS) $opt}
        lassign [invoke $provider legacy "legacy\n/usage\n/quit\n"] rc output report
        require {$rc==0 && $output eq "ok\n" && [string first {Last input tokens: 100} $report]>=0 && [string first {Last cached input tokens} $report]<0 && [string first {Process successful detailed completions} $report]<0 && [string first {Measured paired cached fraction:} $report]<0} {Legacy opt-out changed default request or usage}
    }
    unset ::env(AGENT_CONTEXT_TOKENS)
    set ::env(AGENT_CACHE_DETAILS) 1
    foreach {scenario reason} {zero {zero measured input} cacheonly {0 paired completions}} {
        lassign [invoke $provider $scenario "/usage\n$scenario\n/usage\n/quit\n"] rc output report
        require {$rc==0 && $output eq "ok\n"} {Zero/cache-only completion failed}
        if {$fraction} {
            set expected "Measured paired cached fraction: unavailable ($reason)"
            require {[string first $expected $report]>=0 && [regexp -all {Measured paired cached fraction:} $report]==1} "Unknown or zero denominator shown incorrectly: $report"
        } else {
            require {[string first {Measured paired cached fraction:} $report]<0} {Old SDK fraction leaked}
        }
    }
}
puts "PASS: opt-in cache known/zero/unknown/cache-only, failed chat retention, history invalidation, total budget and exact legacy request"
puts "PASS: detailed providers cumulative visible output, failed reply, archive and clear lifecycle"

if {$cumulative} {puts "PASS: process cumulative cache coverage, paired-only uncached sum, exact failed/empty/clear/archive lifecycle"}
if {$fraction} {puts "PASS: exact paired cache fraction, zero denominator and missing observations"}
