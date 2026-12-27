# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=2} {error "usage: session-archive-loopback.tcl PATH_TO_AGENT PATH_TO_STREAM_CONTROL"}
lassign $argv exe streamControl
set exe [file normalize $exe]
set streamControl [file normalize $streamControl]
set terminal [file join [file dirname [file dirname [file normalize [info script]]]] ui terminal.tcl]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
set fd [file tempfile temp];close $fd;file delete -- $temp;file mkdir $temp
proc invoke {provider endpoint input} {
    global exe base
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $fd]
        flush $fd;seek $fd 0;return [list $reply [read $fd]]
    } finally {close $fd;file delete -- $diagnostic}
}
proc bytes {path} {set fd [open $path rb];try {return [read $fd]} finally {close $fd}}
proc noMetadata {value} {if {[string first {IGNORED-METADATA-SENTINEL} $value]>=0} {error "Non-content metadata leaked into visible or stored data"}}
try {
    foreach {provider endpoint} {ollama /api/chat llama /v1/chat/completions} {
        set archive [file join $temp "$provider archive.ag"]
        lassign [invoke $provider $endpoint "hi\n/history-save $archive\n/quit\n"] reply report
        if {$reply ne "a\x00b\n" || [string first {History saved: 1 complete turns, 5 bytes} $report]<0} {error "Archive save failed for $provider"}
        noMetadata $reply;noMetadata $report
        set saved [bytes $archive]
        set format [expr {$provider eq "ollama"?{4f}:{4c}}]
        set expected [binary format H* "414753455353310a${format}000000036162630000000200000002686900000003610062"]
        if {$saved ne $expected} {error "Archive included unexpected bytes for $provider"}
        noMetadata $saved
        lassign [invoke $provider $endpoint "/history-load $archive\n/history\n/quit\n"] reply report
        if {$reply ne {} || [string first {History loaded: 1 complete turns, 5 bytes} $report]<0} {error "Archive local-only load failed for $provider"}
        lassign [invoke $provider $endpoint "/history-load $archive\nagain\n/history\n/quit\n"] reply report
        if {$reply ne "second\n" || [string first {History: 2 turns, 16 bytes} $report]<0} {error "Archive resume failed for $provider"}
        noMetadata $reply;noMetadata $report
        set transcript [file join $temp "$provider transcript.txt"]
        set reply [exec -keepnewline -- [info nameofexecutable] $terminal $exe $provider $base$endpoint abc << "hi\n/transcript\n/transcript-save $transcript\n/quit\n"]
        set exported [bytes $transcript]
        if {[string first {a?b} $reply]<0 || [string first {Agent: a?b} $exported]<0} {error "Visible terminal transcript missing for $provider"}
        noMetadata $reply;noMetadata $exported
        set empty [file join $temp "$provider rejected.ag"]
        set fd [file tempfile diagnostic]
        try {
            set rc [catch {exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi\n/history-save $empty\n/status\n/quit\n" 2>@ $fd} failure options]
            flush $fd;seek $fd 0;set report [read $fd]
            if {!$rc || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" || [lindex [dict get $options -errorcode] 2]!=1 ||
                [string first {History saved: 0 complete turns, 0 bytes} $report]<0 || [string first {Session exit status so far: 1 (request failed)} $report]<0} {error "Metadata-only chat did not fail without a history turn for $provider"}
            set rejected [bytes $empty]
            if {$rejected ne [binary format H* "414753455353310a${format}0000000361626300000000"]} {error "Metadata-only failure polluted saved history"}
            noMetadata $failure;noMetadata $report;noMetadata $rejected
        } finally {close $fd;file delete -- $diagnostic}
        set control [exec -- $streamControl $base $provider $archive]
        if {[string first {PASS: resumed archive stream emits visible content only} $control]<0 || [bytes $archive] ne $saved} {error "Stream control failed or changed archive for $provider"}
        noMetadata $control
        puts $control
    }
} finally {file delete -force -- $temp}
puts "PASS: actual isolated chat and resumed archive wire, terminal transcript export and stream controls exclude non-content metadata for Ollama and llama"
