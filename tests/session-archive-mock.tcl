# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=2} {error "usage: session-archive-mock.tcl PATH_TO_AGENT on|off"}
lassign $argv exe mode
set exe [file normalize $exe]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
proc invoke {provider model input} {
    global exe
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/no-chat $model --interactive << $input 2>@ $fd]
        flush $fd;seek $fd 0;return [list $reply [read $fd]]
    } finally {close $fd;file delete -- $diagnostic}
}
proc expect {value description} {if {![uplevel 1 [list expr $value]]} {error $description}}
proc bytes {path} {set fd [open $path rb];try {return [read $fd]} finally {close $fd}}
set fd [file tempfile temp];close $fd;file delete -- $temp;file mkdir $temp
try {
    set path [file join $temp {session with spaces.ag}]
    set empty [file join $temp empty.ag]
    set input "/history-save $empty\nhi\n/history-save $path\n/history-save $path\n/history-load $path\n/usage\n/clear\n/history-load $path\n/history\n/usage\n/status\n/quit\n"
    lassign [invoke ollama abc $input] reply report
    expect {$reply eq "a\x00b\n" && [regexp -all {Archive fixture CHAT 1} $report]==1 && [string first {Archive fixture CHAT 3} $report]<0} {Save/load unexpectedly sent a request}
    expect {[string first {History saved: 0 complete turns, 0 bytes} $report]>=0 && [string first {History saved: 1 complete turns, 5 bytes} $report]>=0 && [string first {contains private conversation data} $report]>=0 && [string first {History save refused: file already exists} $report]>=0 && [string first {History load requires empty complete history} $report]>=0 && [string first {History loaded: 1 complete turns, 5 bytes} $report]>=0 && [string first {History: 1 turns, 5 bytes} $report]>=0 && [string first {Session exit status so far: 0 (clean)} $report]>=0} {Archive lifecycle diagnostics incorrect}
    if {$mode eq "on"} {expect {[string first {Last input tokens: 64} $report]>=0 && [string first {Token usage unavailable} $report]>=0} {Imported history inherited stale usage}}
    set exact [binary format H* 414753455353310a4f000000036162630000000200000002686900000003610062]
    expect {[bytes $path] eq $exact} {Archive bytes changed or path collision overwrote data}
    if {$::tcl_platform(platform) eq "unix"} {
        # Tcl 9 formats -permissions with an explicit 0o prefix, whereas
        # scan %o expects bare octal digits. stat supplies the actual mode.
        file stat $path archiveStat
        expect {($archiveStat(mode) & 0o777)==0o600} {Archive was not created with private POSIX permissions}
    }
    lassign [invoke ollama abc "/history-load $path\nagain\n/history\n/quit\n"] reply report
    expect {$reply eq "second\n" && [regexp -all {Archive fixture CHAT 3} $report]==1 && [string first {Archive fixture CHAT 1} $report]<0 && [string first {History: 2 turns, 16 bytes} $report]>=0} {Fresh process did not restore exact user/assistant pair for next chat}
    foreach {provider model} {llama abc ollama wrong} {
        lassign [invoke $provider $model "/history-load $path\n/history\n/status\n/quit\n"] reply report
        expect {$reply eq {} && [string first {History load refused: provider or model differs} $report]>=0 && [string first {History: 0 turns, 0 bytes} $report]>=0} {Cross-provider/model import accepted}
    }
    set malformed [file join $temp malformed.ag]
    set fd [open $malformed wb];puts -nonewline $fd "${exact}x";close $fd
    set absent [file join $temp absent.ag]
    set links [list]
    if {$::tcl_platform(platform) eq "unix"} {
        set link [file join $temp linked.ag];file link -symbolic $link $path
        lappend links "/history-save $link"
        set dangling [file join $temp dangling.ag];set target [file join $temp absent-target.ag]
        # Tcl file link requires a target on some hosts; create then remove it.
        close [open $target wb]; file link -symbolic $dangling $target; file delete -- $target
        lappend links "/history-save $dangling"
        if {[auto_execok mkfifo] ne {}} {set fifo [file join $temp fifo.ag];exec mkfifo $fifo;lappend links "/history-load $fifo"}
    }
    lassign [invoke ollama abc "/history-load $malformed\n/history-load $absent\n/history-load $temp\n/history-save\n/history-load\n[join $links \n]\n/history\n/status\n/quit\n"] reply report
    expect {$reply eq {} && [string first {History load refused: invalid archive or argument} $report]>=0 && [string first {History load failed: local file I/O error} $report]>=0 && [string first {Usage: /history-save PATH} $report]>=0 && [string first {Usage: /history-load PATH} $report]>=0 && [string first {History: 0 turns, 0 bytes} $report]>=0 && [string first {Session exit status so far: 0 (clean)} $report]>=0 && [bytes $path] eq $exact} {Invalid local archive input changed session or request status}
    if {$::tcl_platform(platform) eq "unix"} {expect {![file exists $target] && [file type $dangling] eq "link"} {Dangling link unexpectedly followed on save}}
    set lost [file join $temp incomplete.ag]
    lassign [invoke ollama abc "incomplete\n/history-save $lost\n/history-load $path\n/history\n/status\n/quit\n"] reply report
    expect {[string length $reply]==1048577 && [regexp -all {Archive fixture CHAT 1} $report]==1 && [string first {Response not saved: history full} $report]>=0 && [string first {History incomplete; use /clear to reset} $report]>=0 && [string first {History load requires empty complete history} $report]>=0 && ![file exists $lost] && [string first {History state: incomplete} $report]>=0} {Incomplete history was saved or silently replaced}
} finally {file delete -force -- $temp}
puts "PASS: exact archive CLI, new-file privacy, malformed and stale history guards, resumed binary pair ($mode), no network"
