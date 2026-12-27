# SPDX-License-Identifier: Apache-2.0
# Exact bounded localhost sampling control. Invalid local settings must not
# create a request; server rejection must not trigger a retry or fallback.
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
    set provider [expr {$calls<=9?"ollama":"llama"}]
    set ordinal [expr {($calls-1)%9}]
    set scenario [lindex {plain generation all partial-k partial-seed rejected archive-start archive-resume archive-new-config} $ordinal]
    set path "/sampling/$provider/$scenario"
    set messages {[{"role":"user","content":"hi"}]}
    if {$scenario in {archive-resume archive-new-config}} {
        set messages {[{"role":"user","content":"hi"},{"role":"assistant","content":"ready"},{"role":"user","content":"again"}]}
    }
    set want [format "\{\"model\":\"abc\",\"messages\":%s,\"stream\":false" $messages]
    set fields {}
    if {$scenario in {generation all rejected archive-start archive-resume}} {
        set fields [expr {$provider eq "ollama"?{"num_ctx":32768,"num_predict":4096}:{"max_tokens":4096}}]
    }
    set sample {}
    switch -- $scenario {
        all - rejected - archive-start - archive-resume {set sample {"temperature":0.000,"top_p":0.875,"top_k":40,"seed":0}}
        partial-k {set sample {"temperature":2.000,"top_k":2147483647}}
        partial-seed {set sample {"top_p":0.000,"seed":2147483647}}
        archive-new-config {set sample {"top_p":1.000}}
    }
    if {$sample ne {}} {if {$fields ne {}} {append fields ,};append fields $sample}
    if {$fields ne {}} {
        if {$provider eq "ollama"} {append want ",\"options\":\{$fields\}"} else {append want ",$fields"}
    }
    append want "\}"
    if {$calls<=18 && [string match "POST $path *" $buffers($ch)] && $payload eq $want} {
        if {$scenario eq "rejected"} {set status "422 Unprocessable Entity"} else {
            set status "200 OK"
            if {$provider eq "ollama"} {set body {{"message":{"content":"ready"},"done":true,"prompt_eval_count":42,"eval_count":7}}} else {
                set body {{"choices":[{"index":0,"message":{"role":"assistant","content":"ready"},"finish_reason":"stop"}],"usage":{"prompt_tokens":42,"completion_tokens":7}}}
            }
        }
        puts "Sampling fixture accepted $provider $scenario"
    } else {incr unexpected;puts stderr "Unexpected sampling wire request $calls for $provider/$scenario"}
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
if {$calls!=18 || $unexpected} {puts stderr "Sampling wire expected exactly eighteen valid requests, received $calls ($unexpected invalid)";exit 1}
exit $::result
