# SPDX-License-Identifier: Apache-2.0
# Exact bounded localhost wire control: per provider one initial and one
# resumed native chat, one Tcl terminal chat, one metadata-only chat rejection, and two library stream
# controls. Any extra request or metadata in resumed history fails.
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
    set provider [expr {$calls<=6?"ollama":"llama"}]
    set ordinal [expr {($calls-1)%6}]
    set path [expr {$provider eq "ollama"?"/api/chat":"/v1/chat/completions"}]
    set want [expr {$ordinal==1?$expectedResume:$expectedFirst}]
    if {${ordinal}>=4} {
        set path [expr {$ordinal==4?"/archive-stream-ok":"/archive-stream-only"}]
        if {$provider eq "ollama"} {
            set want [string map [list {"stream":false} {"stream":true}] $expectedResume]
        } else {
            set want [string map [list {"stream":false} {"stream":true,"stream_options":{"include_usage":true}}] $expectedResume]
        }
    }
    if {$calls<=12 && [string match "POST $path *" $buffers($ch)] && $payload eq $want} {
        set status "200 OK"
        if {$ordinal<4} {
            set content [expr {$ordinal==1?{second}:($ordinal==3?{}:{a\u0000b})}]
            if {$provider eq "ollama"} {
                set body [format {{"message":{"content":"%s","thinking":"IGNORED-METADATA-SENTINEL"},"done":true}} $content]
            } else {
                set body [format {{"choices":[{"index":0,"message":{"role":"assistant","content":"%s","reasoning_content":"IGNORED-METADATA-SENTINEL"},"finish_reason":"stop"}]}} $content]
            }
        } elseif {$provider eq "ollama"} {
            set head {{"message":{"thinking":"IGNORED-METADATA-SENTINEL"},"done":false}}
            set mid {{"message":{"thinking":"IGNORED-METADATA-SENTINEL","content":"sec"},"done":false}}
            set finish {{"message":{"thinking":"IGNORED-METADATA-SENTINEL","content":"ond"},"done":true,"done_reason":"stop","prompt_eval_count":42,"eval_count":7}}
            set empty {{"message":{"content":""},"done":true,"done_reason":"stop"}}
            set body [expr {$ordinal==4?"$head\n$mid\n$finish\n":"$head\n$empty\n"}]
        } else {
            set head {{"choices":[{"index":0,"delta":{"reasoning_content":"IGNORED-METADATA-SENTINEL"},"finish_reason":null}]}}
            set mid {{"choices":[{"index":0,"delta":{"reasoning_content":"IGNORED-METADATA-SENTINEL","content":"sec"},"finish_reason":null}]}}
            set finish {{"choices":[{"index":0,"delta":{"reasoning_content":"IGNORED-METADATA-SENTINEL","content":"ond"},"finish_reason":"stop"}],"usage":{"prompt_tokens":42,"completion_tokens":7}}}
            set empty {{"choices":[{"index":0,"delta":{"content":""},"finish_reason":"stop"}]}}
            set done "data: \[DONE\]\n\n"
            set body [expr {$ordinal==4?"data: $head\n\ndata: $mid\n\ndata: $finish\n\n$done":"data: $head\n\ndata: $empty\n\n$done"}]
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
if {$calls!=12 || $unexpected} {puts stderr "Archive wire expected exactly twelve valid requests, received $calls ($unexpected invalid)";exit 1}
exit $::result
