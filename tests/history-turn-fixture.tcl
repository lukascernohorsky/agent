# SPDX-License-Identifier: Apache-2.0
# Exact bounded localhost wire control, four chats per provider. The final
# JSON must omit the deliberately removed middle turn and retain the others.
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
set expected [list \
    {{"model":"abc","messages":[{"role":"user","content":"first"}],"stream":false}} \
    {{"model":"abc","messages":[{"role":"user","content":"first"},{"role":"assistant","content":"alpha"},{"role":"user","content":"remove secret"}],"stream":false}} \
    {{"model":"abc","messages":[{"role":"user","content":"first"},{"role":"assistant","content":"alpha"},{"role":"user","content":"remove secret"},{"role":"assistant","content":"delete"},{"role":"user","content":"third"}],"stream":false}} \
    {{"model":"abc","messages":[{"role":"user","content":"first"},{"role":"assistant","content":"alpha"},{"role":"user","content":"third"},{"role":"assistant","content":"omega"},{"role":"user","content":"last"}],"stream":false}}]
set replies {alpha delete omega done}
set calls 0
set unexpected 0
proc accept {ch addr port} {
    fconfigure $ch -blocking 0 -translation binary -buffering none
    fileevent $ch readable [list request $ch]
}
proc request {ch} {
    global buffers calls unexpected expected replies
    append buffers($ch) [read $ch]
    set end [string first "\r\n\r\n" $buffers($ch)]
    if {$end<0 && ![eof $ch] && [string length $buffers($ch)]<8192} return
    if {[regexp -nocase {Content-Length: ([0-9]+)} $buffers($ch) -> n] && $n<=4096 && $end>=0 && [string length $buffers($ch)]<$end+4+$n && ![eof $ch]} return
    set status "400 Bad Request";set body {}
    set payload [string range $buffers($ch) [expr {$end+4}] end]
    incr calls
    set provider [expr {$calls<=4?"ollama":"llama"}]
    set ordinal [expr {($calls-1)%4}]
    set path [expr {$provider eq "ollama"?"/api/chat":"/v1/chat/completions"}]
    if {$calls<=8 && [string match "POST $path *" $buffers($ch)] && $payload eq [lindex $expected $ordinal]} {
        set status "200 OK";set content [lindex $replies $ordinal]
        if {$provider eq "ollama"} {set body [format {{"message":{"content":"%s"},"done":true}} $content]} else {
            set body [format {{"choices":[{"index":0,"message":{"role":"assistant","content":"%s"},"finish_reason":"stop"}]}} $content]
        }
        puts "History turn wire accepted $provider request $calls"
    } else {incr unexpected;puts stderr "Unexpected history turn wire request $calls"}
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
if {$calls!=8 || $unexpected} {puts stderr "History turn wire expected exactly eight valid requests, received $calls ($unexpected invalid)";exit 1}
exit $::result
