# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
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
set help [exec -- $exe --help]
foreach expected {Usage: --interactive --version /history /undo AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE} {
    if {[string first $expected $help] < 0} {error "Help omitted $expected"}
}
if {[exec -- $exe --version] ne "agent 0.1.0-dev"} {error "Unexpected agent version"}
foreach args [list {} {ollama} [list unknown $base/api/chat abc] \
    [list ollama {} abc] [list ollama $base/api/chat {}] \
    [list ollama $base/api/chat abc --unknown] {--help extra}] {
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

# Terminal-only help/status remain local and keep the provider request count unchanged.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set input "/help\n/status\nhi\n/status\n/quit\n"
    set report [exec -keepnewline -- [info nameofexecutable] $terminal $exe $provider $base$endpoint abc << $input]
    if {[regexp -all {a\?b} $report] != 1 ||
        [string first {Local commands: /help, /status, /quit} $report] < 0 ||
        [string first {Session: 0 completed, 0 failed, 0 rejected; exit status so far: 0} $report] < 0 ||
        [string first {Session: 1 completed, 0 failed, 0 rejected; exit status so far: 0} $report] < 0} {
        error "Local terminal help/status failed: $provider"
    }
}
puts "PASS: local terminal help and status with both adapters"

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

# Context configuration is local CLI state, not a provider request. Keep
# diagnostics on stderr so no command output is mistaken for model text.
set contextKeys {AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE}
set savedContext {}
foreach key $contextKeys {
    if {[info exists ::env($key)]} {dict set savedContext $key $::env($key)}
}
try {
    foreach {capacity reserve expected} {
        unset unset {Model context capacity: unknown}
        1024 unset {Reserved output: 0 tokens; input budget: 1024 tokens}
        1024 0 {Reserved output: 0 tokens; input budget: 1024 tokens}
        2048 256 {Reserved output: 256 tokens; input budget: 1792 tokens}
    } {
        foreach key $contextKeys value [list $capacity $reserve] {
            if {$value eq "unset"} {unset -nocomplain ::env($key)} else {set ::env($key) $value}
        }
        set channel [file tempfile diagnostic]
        try {
            set reply [exec -keepnewline -- $exe ollama $base/api/chat abc --interactive << "/context\n/history\n/drop\n/clear\n/quit\n" 2>@ $channel]
            if {$reply ne {}} {error "Local context commands produced model output"}
            flush $channel
            seek $channel 0
            set report [read $channel]
            foreach fragment [list $expected {History storage: 0/} {History: 0 turns, 0 bytes} {No complete turn to remove}] {
                if {[string first $fragment $report] < 0} {error "Missing context diagnostic: $fragment"}
            }
        } finally {
            close $channel
            file delete -force -- $diagnostic
        }
    }
    foreach {capacity reserve expected} {
        0 unset {Invalid AGENT_CONTEXT_TOKENS}
        twelve unset {Invalid AGENT_CONTEXT_TOKENS}
        unset 1 {Context reserve requires a larger configured capacity}
        1024 1024 {Context reserve requires a larger configured capacity}
        1024 1025 {Context reserve requires a larger configured capacity}
        1024 abc {Invalid AGENT_CONTEXT_RESERVE}
    } {
        foreach key $contextKeys value [list $capacity $reserve] {
            if {$value eq "unset"} {unset -nocomplain ::env($key)} else {set ::env($key) $value}
        }
        set failed [catch {exec -- $exe ollama $base/api/chat abc --interactive << "/quit\n" 2>@1} output options]
        if {!$failed || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" ||
            [lindex [dict get $options -errorcode] 2] != 2 || [string first $expected $output] < 0} {
            error "Unexpected context validation: $capacity/$reserve"
        }
    }
} finally {
    foreach key $contextKeys {
        unset -nocomplain ::env($key)
        if {[dict exists $savedContext $key]} {set ::env($key) [dict get $savedContext $key]}
    }
}

# Test populated history and discard complete turns before the next request.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set input "hi\n/history-sizes\n/history\n/trim\t5\n/history\n/trim  4 \n/history-sizes\n/history\nhi\n/history\n/drop\n/history\nhi\n/history\n/clear\n/history\n/quit\n"
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $channel]
        if {$reply ne "a\x00b\na\x00b\na\x00b\n"} {error "Unexpected history lifecycle reply: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        set offset 0
        foreach fragment {
            {Turn 1: user 2, assistant 3, total 5 bytes}
            {History: 1 turns, 5 bytes}
            {History retained: 5 bytes, 1 turns}
            {History: 1 turns, 5 bytes}
            {History retained: 0 bytes, 0 turns}
            {History turn sizes: no complete turns}
            {History: 0 turns, 0 bytes}
            {History: 1 turns, 5 bytes}
            {History: 0 turns, 0 bytes}
            {History: 1 turns, 5 bytes}
            {History: 0 turns, 0 bytes}
        } {
            set match [string first $fragment $report $offset]
            if {$match < 0} {error "Missing history transition ($provider): $fragment"}
            set offset [expr {$match + [string length $fragment]}]
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}

# A malformed local history command must not be sent to a provider.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set input "/trim\n/trim \n/trim invalid\n/trim 1048577\n/trim\t\n/trim 4 extra\nhi\n/quit\n"
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "Unexpected malformed history command reply: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        if {[regexp -all {Invalid history byte limit} $report] != 6} {
            error "Malformed history commands were not handled locally ($provider): $report"
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}

# Local commands also work in CRLF input, with both ordinary and spaced trims.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set input "hi\r\n/trim 5\r\n/trim\t4\r\n/history\r\n/help\r\n/quit\r\nignored\r\n"
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "Unexpected CRLF history reply: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        foreach fragment {{History retained: 5 bytes, 1 turns} {History retained: 0 bytes, 0 turns} {History: 0 turns, 0 bytes} {/help /history /drop /undo /clear /quit /context /trim BYTES}} {
            if {[string first $fragment $report] < 0} {
                error "Missing CRLF local diagnostic ($provider): $fragment"
            }
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}

# Decimal local limits accept leading zeroes, including a zero byte trim.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set input "hi\n/trim 0005\t\n/history\n/trim 0000\n/history\n/quit\n"
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "Unexpected decimal trim reply: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        set offset 0
        foreach fragment {{History retained: 5 bytes, 1 turns} {History: 1 turns, 5 bytes} {History retained: 0 bytes, 0 turns} {History: 0 turns, 0 bytes}} {
            set match [string first $fragment $report $offset]
            if {$match < 0} {error "Missing decimal trim transition ($provider): $fragment"}
            set offset [expr {$match + [string length $fragment]}]
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}

# Explicit turn-count preview is local and non-mutating; actual retention
# remains a separate command. Both adapters see only ordinary fixture input.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set input "hi\n/keep-preview 0\n/history\n/keep-preview\t1\n/keep-preview 129\n/keep-preview\n/keep-preview abc\n/keep-turns 0\n/history\n/quit\n"
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "Unexpected preview reply: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        set offset 0
        foreach fragment {
            {History keep preview: 1 turns would be removed, 0 bytes would remain (unchanged)}
            {History: 1 turns, 5 bytes}
            {History keep preview: 0 turns would be removed, 5 bytes would remain (unchanged)}
            {History retained: 0 bytes, 0 turns}
            {History: 0 turns, 0 bytes}
        } {
            set match [string first $fragment $report $offset]
            if {$match < 0} {error "Missing keep preview ($provider): $fragment"}
            set offset [expr {$match + [string length $fragment]}]
        }
        if {[regexp -all {Invalid history turn limit} $report] != 3} {error "Invalid preview handling: $provider"}
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: local keep-turn preview in both adapters"

foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "/status\nhi\n/status\n/clear\n/status\n/quit\n" 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "Status issued an unexpected request: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        set offset 0
        foreach fragment {{Complete turns in memory: 0; 0 bytes} {Complete turns in memory: 1; 5 bytes} {Complete turns in memory: 0; 0 bytes}} {
            set match [string first $fragment $report $offset]
            if {$match < 0} {error "Missing status transition ($provider): $fragment"}
            set offset [expr {$match + [string length $fragment]}]
        }
        if {[regexp -all {Session exit status so far: 0} $report] != 3} {error "Incorrect clean status: $provider"}
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: status tracks populated and cleared history"

# Role totals are stored byte counts, never estimated tokens or message content.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << "/history\nhi\n/history\n/undo\n/history\nhi\n/clear\n/history\n/quit\n" 2>@ $channel]
        if {$reply ne "a\x00b\na\x00b\n"} {error "Unexpected history summary request: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        set offset 0
        foreach fragment {
            {History by role: user 0 bytes; assistant 0 bytes (not tokens)}
            {History by role: user 2 bytes; assistant 3 bytes (not tokens)}
            {History by role: user 0 bytes; assistant 0 bytes (not tokens)}
            {History by role: user 0 bytes; assistant 0 bytes (not tokens)}
        } {
            set match [string first $fragment $report $offset]
            if {$match < 0} {error "Missing history role totals: $provider ($fragment)"}
            set offset [expr {$match + [string length $fragment]}]
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: local history role totals for both adapters"

# Limit the local size display, retaining history and original turn numbers.
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set input "hi\n/history-sizes\t1 \n/history-sizes 0\n/history-sizes 129\n/history-sizes x\n/history-sizes 128\n/history\n/quit\n"
        set reply [exec -keepnewline -- $exe $provider $base$endpoint abc --interactive << $input 2>@ $channel]
        if {$reply ne "a\x00b\n"} {error "Size display issued a request: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        set offset 0
        foreach fragment {
            {Turn 1: user 2, assistant 3, total 5 bytes}
            {History turn sizes: none requested}
            {Turn 1: user 2, assistant 3, total 5 bytes}
            {History: 1 turns, 5 bytes}
        } {
            set match [string first $fragment $report $offset]
            if {$match < 0} {error "Missing limited display ($provider): $fragment"}
            set offset [expr {$match + [string length $fragment]}]
        }
        if {[regexp -all {Turn 1:} $report] != 2 || [regexp -all {Invalid history turn limit} $report] != 2} {
            error "Unexpected size display limit: $provider"
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: limited local history sizes in both adapters"
