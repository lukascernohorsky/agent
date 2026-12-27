# SPDX-License-Identifier: Apache-2.0
# Local commands and exact bounds without issuing a provider request.
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: draft-native.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL AGENT_TEMPERATURE_MILLI AGENT_TOP_P_MILLI AGENT_TOP_K AGENT_SEED} {unset -nocomplain ::env($key)}
set ::env(no_proxy) 127.0.0.1
proc invoke {provider input} {
    global exe
    set in [file tempfile inpath]
    set diag [file tempfile diagpath]
    try {
        fconfigure $in -translation binary -encoding binary
        puts -nonewline $in $input
        flush $in; seek $in 0
        set failed [catch {exec -keepnewline -- $exe $provider http://127.0.0.1:1/no-chat abc --interactive <@ $in 2>@ $diag} reply opts]
        flush $diag; seek $diag 0
        set status 0
        if {$failed} {
            if {[lindex [dict get $opts -errorcode] 0] ne "CHILDSTATUS"} {error $reply}
            set status [lindex [dict get $opts -errorcode] 2]
        } elseif {$reply ne ""} {error "Local-only draft unexpectedly produced stdout"}
        return [list $status [read $diag]]
    } finally {close $in; close $diag; file delete -- $inpath $diagpath}
}
proc expect {value description} {if {![uplevel 1 [list expr $value]]} {error $description}}
foreach provider {ollama llama} {
    lassign [invoke $provider "/draft-begin\r\n/help\r\n//draft-end\r\n///draft-abort\r\n/quit\r\n/draft-send\r\n\r\n/draft-end\r\n/draft-info\n/draft-show\n/draft-begin\n/draft-send extra\n/draft-discard\n/draft-show\n/quit\n"] status report
    expect {$status==0 && [string first {Lines: 6; bytes: 49 (not tokens)} $report]>=0 && [string first {Draft (escaped bytes): /help\x0A/draft-end\x0A//draft-abort\x0A/quit\x0A/draft-send\x0A} $report]>=0 && [string first {Draft already staged} $report]>=0 && [string first {Usage: /draft-send} $report]>=0 && [string first {No staged draft} $report]>=0} "Literal capture, escaping or local inspection failed"
    lassign [invoke $provider "/draft-begin\n\n/draft-end\n/draft-send\n/draft-begin\n/quit\n/draft-abort\n/draft-send\n/draft-begin\nunfinished\n"] status report
    expect {$status==0 && [regexp -all {No staged draft} $report]==2 && [string first {Draft capture discarded} $report]>=0 && [string first {Unfinished draft discarded on exit} $report]>=0} "Empty, aborted or EOF capture failed"
    lassign [invoke $provider "/draft-begin\nbytes\n/draft-end\n/quit\n"] status report
    expect {$status==0 && [string first {Unsent draft discarded on exit} $report]>=0} "Exit did not discard staged draft"
    lassign [invoke $provider "/draft-begin\n\xc5\xbe\xc4\x9b\x1b\n/draft-end\n/draft-show\n/draft-info\n/draft-discard\n/quit\n"] status report
    expect {$status==0 && [string first {Lines: 1; bytes: 5} $report]>=0 && [string first {Draft (escaped bytes): \xC5\xBE\xC4\x9B\x1B} $report]>=0 && [string first "\x1b" $report]<0} "UTF-8 and terminal control bytes not preserved/sanitized"
    set cap [string repeat x 1048576]
    lassign [invoke $provider "/draft-begin\n$cap\n/draft-end\n/draft-info\n/draft-send\n/draft-info\n/draft-discard\n/quit\n"] status report
    expect {$status==1 && [regexp -all {Lines: 1; bytes: 1048576} $report]==2 && [string first {Staged draft retained} $report]>=0 && [string first {History full; use /drop or /clear to free space} $report]>=0} "Exact limit or failed send retention incorrect"
    foreach invalid [list "nul\x00input" "${cap}x" "$cap\nx"] {
        lassign [invoke $provider "/draft-begin\n$invalid\n/quit\nordinary\n/draft-end\n/draft-send\n/draft-begin\nvalid\n/draft-end\n/draft-info\n/draft-discard\n/quit\n"] status report
        expect {$status==2 && [string first {Draft capture rejected} $report]>=0 && [string first {No staged draft} $report]>=0 && [string first {Lines: 1; bytes: 5} $report]>=0} "Invalid input escaped capture or blocked later valid capture"
    }
}
puts "PASS: native multiline local staging, escape, empty, abort, EOF, exact limit and drain for both providers (16 scenarios)"
