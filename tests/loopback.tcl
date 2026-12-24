# SPDX-License-Identifier: Apache-2.0
set exe [lindex $argv 0]
set base $::env(IDE_TEST_ENDPOINT)
set reply [exec -keepnewline -- $exe ollama $base/api/chat abc << hi]
if {$reply ne "a\x00b"} {error "Unexpected Ollama reply"}
set reply [exec -keepnewline -- $exe llama $base/llama-chat abc << hi]
if {$reply ne "a\x00b"} {error "Unexpected llama-server reply"}
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi\n\n/clear\nhi\n/quit\nignored\n" 2>@ stderr]
    if {$reply ne "a\x00b\na\x00b\n"} {error "Unexpected interactive reply: $provider"}
    set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi" 2>@ stderr]
    if {$reply ne "a\x00b\n"} {error "Unexpected EOF reply: $provider"}
    set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "/quit\n" 2>@ stderr]
    if {$reply ne ""} {error "Quit produced output: $provider"}
}

foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "/history\n/drop\n/clear\n/quit\n" 2>@ stderr]
    if {$reply ne ""} {error "Local history commands produced model output: $provider"}
}

# CLI argument errors must fail before contacting the provider.
foreach args [list {} {ollama} [list unknown $base/api/chat abc] \
    [list ollama {} abc] [list ollama $base/api/chat {}] \
    [list ollama $base/api/chat abc --unknown]] {
    set failed [catch {exec -- $exe {*}$args << {} 2>@1} output options]
    if {!$failed || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" ||
        [lindex [dict get $options -errorcode] 2] != 2 ||
        ![string match *Usage:* $output]} {
        error "Unexpected argument validation: $args"
    }
}
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi\r\n/quit\r\n" 2>@ stderr]
    if {$reply ne "a\x00b\n"} {error "CRLF input failed: $provider"}
    set failed [catch {
        exec -- $exe $provider $base$endpoint abc --interactive << "bad\x00input\n/quit\n" 2>@1
    } output options]
    if {!$failed || [lindex [dict get $options -errorcode] 2] != 2 ||
        ![string match *Invalid\ input\ line* $output]} {
        error "NUL input was not rejected: $provider"
    }
}

# Exercise the standalone Tcl terminal frontend using the same loopback fixture.
set terminal [file join [file dirname [file dirname [file normalize [info script]]]] ui terminal.tcl]
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set reply [exec -keepnewline -- [info nameofexecutable] $terminal $exe $provider $base$endpoint abc << "\nhi\nhi\n/quit\nignored\n"]
    if {[regexp -all {a\?b} $reply] != 2 || [string first "\x00" $reply] >= 0} {
        error "Terminal output sanitization or repeated input failed: $provider"
    }
}

# Capture diagnostics independently of the binary response.
set channel [file tempfile diagnostic]
try {
    foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
        foreach input [list {} "\n\n" "/quit\nignored\n"] {
            set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $channel]
            if {$reply ne {}} {error "Empty session produced stdout: $provider"}
        }
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi\n" 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "EOF after newline failed: $provider"}
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi\n/quit\nhi\n" 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "Input after quit was processed: $provider"}
    }
    flush $channel
    seek $channel 0
    if {[read $channel] eq {}} {error "Interactive diagnostics missing from stderr"}
} finally {
    close $channel
    file delete -force -- $diagnostic
}

# Undo is local, and the next request must contain only the new user turn.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi\n/undo\nhi\n/undo\n/undo\n/quit\n" 2>@ stderr]
    if {$reply ne "a\x00b\na\x00b\n"} {error "Undo did not restore empty conversation: $provider"}
}

# Repeated local clearing must leave the next request independent.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "hi\n/clear\n/clear\nhi\n/drop\n/clear\nhi\n/quit\n" 2>@ stderr]
    if {$reply ne "a\x00b\na\x00b\na\x00b\n"} {error "Repeated clear failed: $provider"}
}
