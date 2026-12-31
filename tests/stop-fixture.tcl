# SPDX-License-Identifier: Apache-2.0
# Tcl startup may decode scripts using a non-UTF-8 system encoding.
# Re-source explicitly if the literal sentinel was decoded incorrectly.
if {"é" ne "\u00e9"} {source -encoding utf-8 [info script]; return}
# Exact bounded localhost stop-sequence fixture; absent and invalid settings
# must not change wire or create an unexpected request. No local stripping.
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
    set status "400 Bad Request";set body {}
    set payload [string range $buffers($ch) [expr {$end+4}] end]
    incr calls
    set provider [expr {$calls<=7?"ollama":"llama"}]
    set ordinal [expr {($calls-1)%7}]
    set scenario [lindex {plain one all long archive-start archive-resume archive-unset} $ordinal]
    set path "/stop/$provider/$scenario"
    set messages {[{"role":"user","content":"first"}]}
    if {$scenario in {archive-resume archive-unset}} {
        set messages {[{"role":"user","content":"first"},{"role":"assistant","content":"END remains"},{"role":"user","content":"again"}]}
    }
    set want [format "\{\"model\":\"abc\",\"messages\":%s,\"stream\":false" $messages]
    set fields {}
    if {$scenario eq "all"} {
        if {$provider eq "ollama"} {set fields {"num_ctx":32768,"num_predict":4096,"top_p":0.875,"seed":0}} else {set fields {"max_tokens":4096,"top_p":0.875,"seed":0}}
    }
    set stop {}
    switch -- $scenario {
        one - archive-start {set stop {["END"]}}
        all {set stop {["END","ä雪"," x,y ","\u0009\u000a\u000d\"\\"]}}
        long {set stop [format {["%s"]} [string repeat x 256]]}
        archive-resume {set stop {["OTHER"]}}
    }
    if {$stop ne {}} {
        if {$fields ne {}} {append fields ,};append fields [format {"stop":%s} $stop]
    }
    if {$fields ne {}} {
        if {$provider eq "ollama"} {append want ",\"options\":\{$fields\}"} else {append want ",$fields"}
    }
    if {$scenario eq "all"} {
        if {$provider eq "ollama"} {append want {,"format":"json"}} else {append want {,"response_format":{"type":"json_object"}}}
    }
    append want "\}"
    if {$calls<=14 && [string match "POST $path *" $buffers($ch)] && $payload eq [encoding convertto utf-8 $want]} {
        set status "200 OK"
        set content {END remains}
        if {$scenario eq "all"} {set content {{\"value\":\"END remains\"}}}
        if {$provider eq "ollama"} {set body [format {{"message":{"content":"%s"},"done":true}} $content]} else {
            set body [format {{"choices":[{"index":0,"message":{"role":"assistant","content":"%s"},"finish_reason":"stop"}]}} $content]
        }
        puts "Stop fixture accepted $provider $scenario"
    } else {incr unexpected;puts stderr "Unexpected stop wire request $calls for $provider/$scenario"}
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
set timeout [after 30000 {set ::result 1}]
vwait ::result
after cancel $timeout
close $server
if {$calls!=14 || $unexpected} {puts stderr "Stop wire expected exactly 14 valid requests, received $calls ($unexpected invalid)";exit 1}
exit $::result
