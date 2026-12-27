# SPDX-License-Identifier: Apache-2.0
# Exact bounded localhost wire control: four chat requests, one initial and
# one resumed binary-message pair per provider; any extra request fails.
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
set expectedFirst {{"model":"abc","messages":[{"role":"user","content":"hi"}],"stream":false}}
set expectedResume {{"model":"abc","messages":[{"role":"user","content":"hi"},{"role":"assistant","content":"a\u0000b"},{"role":"user","content":"again"}],"stream":false}}
set calls 0
set unexpected 0
proc accept {ch addr port} {
    fconfigure $ch -blocking 0 -translation binary -buffering none
    fileevent $ch readable [list request $ch]
}
proc request {ch} {
    global buffers calls unexpected expectedFirst expectedResume
    append buffers($ch) [read $ch]
    set end [string first "\r\n\r\n" $buffers($ch)]
    if {$end<0 && ![eof $ch] && [string length $buffers($ch)]<8192} return
    if {[regexp -nocase {Content-Length: ([0-9]+)} $buffers($ch) -> n] && $n<=4096 && $end>=0 && [string length $buffers($ch)]<$end+4+$n && ![eof $ch]} return
    set status "400 Bad Request";set body {}
    set payload [string range $buffers($ch) [expr {$end+4}] end]
    incr calls
    set provider [expr {$calls<=2?"ollama":"llama"}]
    set path [expr {$provider eq "ollama"?"/api/chat":"/v1/chat/completions"}]
    set want [expr {$calls%2?$expectedFirst:$expectedResume}]
    if {$calls<=4 && [string match "POST $path *" $buffers($ch)] && $payload eq $want} {
        set status "200 OK"
        set content [expr {$calls%2?{a\u0000b}:{second}}]
        if {$provider eq "ollama"} {
            set body [format {{"message":{"content":"%s"},"done":true}} $content]
        } else {
            set body [format {{"choices":[{"index":0,"message":{"role":"assistant","content":"%s"},"finish_reason":"stop"}]}} $content]
        }
        puts "Archive wire fixture accepted $provider request $calls"
    } else {incr unexpected;puts stderr "Unexpected archive wire request $calls"}
    catch {puts -nonewline $ch "HTTP/1.1 $status\r\nContent-Length: [string length $body]\r\nConnection: close\r\n\r\n$body"}
    unset buffers($ch);catch {close $ch}
}
proc finished {ch} {
    if {[eof $ch]} {
        fconfigure $ch -blocking 1
        set ::result [catch {close $ch} msg]
        if {$::result} {puts stderr $msg}
    } else {puts -nonewline [read $ch]}
}
set server [socket -server accept -myaddr 127.0.0.1 0]
set port [lindex [fconfigure $server -sockname] end]
set ::env(IDE_TEST_ENDPOINT) http://127.0.0.1:$port
set ::env(no_proxy) 127.0.0.1
set child [open [list | {*}$argv 2>@1] r]
fconfigure $child -blocking 0
fileevent $child readable [list finished $child]
set timeout [after 20000 {set ::result 1}]
vwait ::result
after cancel $timeout
close $server
if {$calls!=4 || $unexpected} {puts stderr "Archive wire expected exactly four valid chats, received $calls ($unexpected invalid)";exit 1}
exit $::result
