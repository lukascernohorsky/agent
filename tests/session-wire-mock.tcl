# SPDX-License-Identifier: Apache-2.0
if {$argc!=2} {error "usage: session-wire-mock.tcl EXE on|off"}
lassign $argv exe mode
set exe [file normalize $exe]
set root [file dirname [file dirname [file normalize [info script]]]]
source -encoding utf-8 [file join $root ui text.tcl]
source -encoding utf-8 [file join $root ui session.tcl]
proc check {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
check {[::agent::session::supported $exe]} "Native protocol missing"
foreach provider {ollama llama} {
    set command [list $exe $provider http://127.0.0.1:1/no-chat demo]
    set empty [::agent::session::empty]
    set first [::agent::session::runTurn $command $empty first]
    # The GUI accumulates binary fileevent chunks, which may split UTF-8
    # characters and archive fields. Exercise the same parser with short reads.
    lassign [::agent::session::openTurn $command $empty first] ch path
    set raw {}
    try {
        while {![eof $ch]} {append raw [read $ch 7]}
        close $ch;set ch {}
        set incremental [::agent::session::validateTurn $empty first [::agent::session::parse $raw]]
        check {$incremental eq $first} "Incremental binary frame changed"
    } finally {if {$ch ne {}} {catch {close $ch}};::agent::session::cleanupInput $path}
    check {[dict get $first turns]==1 && [dict get $first reply] eq "first reply \u010d\n"} "First turn incorrect"
    if {$mode eq "on"} {
        check {[dict get $first known]==3 && [dict get $first input]==65 && [dict get $first output]==8} "Measured tokens lost"
    } else {check {[dict get $first known]==0} "Missing usage invented"}
    check {[catch {::agent::session::runTurn $command $first fail}]} "Partial failed reply published"
    set second [::agent::session::runTurn $command $first second]
    check {[dict get $second turns]==2 && [dict get $second reply] eq "second reply"} "Second turn did not retain prior exact pair"
    close [file tempfile archive];file delete -- $archive
    try {
        ::agent::session::saveArchive $second $archive
        check {[catch {::agent::session::saveArchive $first $archive}]} "Existing archive overwritten"
        set resumed [::agent::session::readArchive $exe $provider demo $archive]
        check {[dict get $resumed archive] eq [dict get $second archive] &&
            [dict get $resumed turns]==2 && [dict get $resumed known]==0} "Reopened archive changed"
        set identity [::agent::session::archiveIdentity $resumed]
        set rows [::agent::session::archiveTranscriptRows $resumed]
        check {[dict get $identity provider] eq $provider && [dict get $identity model] eq "demo" &&
            [dict get $identity turns]==2 &&
            $rows eq [list [list Prompt "You: first\n"] [list Response "Agent: first reply \u010d\n"] \
                [list Prompt "You: second\n"] [list Response "Agent: second reply\n"]]} "Actual native archive restored rows differ"
        set view [::agent::session::archiveMessageView $resumed 2 assistant]
        check {[join [dict get $view pages] {}] eq "second reply" &&
            [dict get $resumed archive] eq [dict get $second archive]} "Read-only archive turn changed data"
        check {[catch {::agent::session::readArchive $exe $provider other $archive}]} "Mismatched model accepted"
        set third [::agent::session::runTurn $command $resumed third]
        check {[dict get $third turns]==3 && [dict get $third reply] eq "third reply"} "Resume did not retain both prior pairs"
        set other [::agent::session::runTurn [lreplace $command end end other] $empty new-model]
        check {[dict get $other turns]==1} "Empty model change did not start new history"
        set literal [::agent::session::runTurn $command $empty "literal\n/help"]
        check {[dict get $literal reply] eq "literal reply"} "Literal multiline prompt was interpreted"
        check {[catch {::agent::session::runTurn $command $empty large}]} "History overflow frame published"
        close [file tempfile saved];file delete -- $saved
        close [file tempfile firstSaved];file delete -- $firstSaved
        try {
            set input "first\n/session-save [list $firstSaved]\nfail\nsecond\n/session-preview [list $firstSaved]\n/session-turn 1 assistant\n/session-current\n/session-history\n/session-info\n/session-save [list $saved]\n/session-new\n/session-resume [list $saved]\n/transcript\nthird\n/session-info\n/quit\n"
            set rc [catch {::agent::execUtf8 [list [info nameofexecutable] -encoding utf-8 [file join $root ui terminal.tcl] --session {*}$command] $input 1} report opts]
            check {$rc && [lindex [dict get $opts -errorcode] 2]==1 &&
                [string first "third reply" $report]>=0 && [string first "Session: 3 turns" $report]>=0 &&
                [string first "Session resumed locally: 2 turns" $report]>=0 &&
                [string first "Session archive saved" $report]>=0 &&
                [string first "Turn 1 assistant | page 1/1" $report]>=0 &&
                [string first "Archive: $provider / demo | 2 turns" $report]>=0 &&
                [string first "You: first\nAgent: first reply \u010d\nYou: second\nAgent: second reply\n" $report]>=0 &&
                [string first "Request failed" $report]>=0} "Terminal session transaction/exit behavior differs"
        } finally {file delete -- $saved $firstSaved}
    } finally {file delete -- $archive}
    puts "PASS: native session transactions and terminal entry ($provider/$mode), exact multi-turn context, rollback, private archive and usage; no network"
}
