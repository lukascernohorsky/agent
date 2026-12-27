# SPDX-License-Identifier: Apache-2.0
# Exact bounded localhost response-format fixture. Invalid local settings
# must make no request; malformed response cannot be returned as content.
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
    set provider [expr {$calls<=11?"ollama":"llama"}]
    set ordinal [expr {($calls-1)%11}]
    set scenario [lindex {plain text all array duplicate trailing truncated retry retry archive-text archive-json} $ordinal]
    set path "/format/$provider/$scenario"
    set messages {[{"role":"user","content":"first"}]}
    if {$scenario in {archive-text archive-json}} {
        set messages {[{"role":"user","content":"first"},{"role":"assistant","content":"{ \"answer\": [1,true] }"},{"role":"user","content":"again"}]}
    }
    set want [format "\{\"model\":\"abc\",\"messages\":%s,\"stream\":false" $messages]
    if {$scenario eq "all"} {
        if {$provider eq "ollama"} {append want {,"options":{"num_ctx":32768,"num_predict":4096,"top_p":0.875,"seed":0}}} else {append want {,"max_tokens":4096,"top_p":0.875,"seed":0}}
    }
    if {$scenario ni {plain text archive-text}} {
        if {$provider eq "ollama"} {append want {,"format":"json"}} else {append want {,"response_format":{"type":"json_object"}}}
    }
    append want "\}"
    if {$calls<=22 && [string match "POST $path *" $buffers($ch)] && $payload eq $want} {
        set status "200 OK"
        # A JSON string in the provider's outer response, containing the model bytes.
        switch -- $scenario {
            plain - text - archive-text {set content {ready}}
            array {set content {[]}}
            duplicate {set content {{\"a\":1,\"\\u0061\":2}}}
            trailing {set content {{} {}}}
            truncated {set content [format {%c\"a\":} 123]}
            retry {if {$ordinal==7} {set content {[]}} else {set content {{ \"answer\": [1,true] }}}}
            default {set content {{ \"answer\": [1,true] }}}
        }
        if {$provider eq "ollama"} {set body [format {{"message":{"content":"%s"},"done":true}} $content]} else {
            set body [format {{"choices":[{"index":0,"message":{"role":"assistant","content":"%s"},"finish_reason":"stop"}]}} $content]
        }
        puts "Response-format fixture accepted $provider $scenario"
    } else {incr unexpected;puts stderr "Unexpected response format request $calls for $provider/$scenario"}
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
if {$calls!=22 || $unexpected} {puts stderr "Response-format wire expected exactly 22 valid requests, received $calls ($unexpected invalid)";exit 1}
exit $::result
