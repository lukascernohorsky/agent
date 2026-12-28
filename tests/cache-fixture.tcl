# SPDX-License-Identifier: Apache-2.0
# Isolated ordinary full-response usage fixtures, exact expected chat history.
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
set calls 0
set unexpected 0
proc accept {ch addr port} {
    fconfigure $ch -blocking 0 -translation binary -buffering none
    fileevent $ch readable [list request $ch]
}
proc request {ch} {
    global buffers calls unexpected
    append buffers($ch) [read $ch]
    set end [string first "\r\n\r\n" $buffers($ch)]
    if {$end<0 && ![eof $ch] && [string length $buffers($ch)]<8192} return
    if {[regexp -nocase {Content-Length: ([0-9]+)} $buffers($ch) -> n] && $n<=4096 && $end>=0 && [string length $buffers($ch)]<$end+4+$n && ![eof $ch]} return
    set payload [string range $buffers($ch) [expr {$end+4}] end]
    incr calls
    set provider [expr {$calls<=9?"ollama":"llama"}]
    set ordinal [expr {($calls-1)%9}]
    set scenario [expr {$ordinal<5?"cycle":($ordinal<7?"legacy":($ordinal==7?"zero":"cacheonly"))}]
    set path "/cache/$provider/$scenario"
    set messages {}
    set history [lindex {{} {one} {one} {one three} {one three four} {} {} {} {}} $ordinal]
    foreach text $history {lappend messages [format {{"role":"user","content":"%s"}} $text] {{"role":"assistant","content":"ok"}}}
    set prompt [lindex {one two three four five legacy legacy zero cacheonly} $ordinal]
    lappend messages [format {{"role":"user","content":"%s"}} $prompt]
    set want [format {{"model":"abc","messages":[%s],"stream":false}} [join $messages ,]]
    set status "400 Bad Request";set body {}
    if {$calls<=18 && [string match "POST $path *" $buffers($ch)] && $payload eq $want} {
        set status "200 OK"
        set cache [lindex {40 101 0 absent 30 101 101 0 30} $ordinal]
        set input [expr {$ordinal==7?0:100}]
        if {$provider eq "ollama"} {
            set fields {"message":{"content":"ok"},"done":true,"eval_count":7}
            if {$ordinal ni {4 8}} {append fields [format {,"prompt_eval_count":%s} $input]}
            if {$cache ne "absent"} {append fields [format {,"prompt_eval_cached_count":%s} $cache]}
            set body [format {{%s}} $fields]
        } else {
            set fields {"completion_tokens":7}
            if {$ordinal ni {4 8}} {append fields [format {,"prompt_tokens":%s} $input]}
            if {$cache ne "absent"} {append fields [format {,"prompt_tokens_details":{"cached_tokens":%s}} $cache]}
            set body [format {{"choices":[{"index":0,"message":{"role":"assistant","content":"ok"},"finish_reason":"stop"}],"usage":{%s}}} $fields]
        }
        puts "Cache fixture accepted $provider $ordinal exact legacy-format body"
    } else {incr unexpected;puts stderr "Unexpected cache wire request $calls for $provider/$ordinal"}
    catch {puts -nonewline $ch "HTTP/1.1 $status\r\nContent-Length: [string length $body]\r\nConnection: close\r\n\r\n$body"}
    unset buffers($ch);catch {close $ch}
}
proc finished {ch} {
    if {[eof $ch]} {fconfigure $ch -blocking 1;set ::result [catch {close $ch} msg];if {$::result} {puts stderr $msg}} else {puts -nonewline [read $ch]}
}
set server [socket -server accept -myaddr 127.0.0.1 0]
set ::env(IDE_TEST_ENDPOINT) http://127.0.0.1:[lindex [fconfigure $server -sockname] end]
set ::env(no_proxy) 127.0.0.1
set child [open [list | {*}$argv 2>@1] r]
fconfigure $child -blocking 0
fileevent $child readable [list finished $child]
set timeout [after 30000 {set ::result 1}]
vwait ::result
after cancel $timeout
close $server
if {$calls!=18 || $unexpected} {puts stderr "Cache wire expected 18 valid requests, received $calls ($unexpected invalid)";exit 1}
exit $::result
