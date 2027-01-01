# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
source [file join [file dirname [info script]] option-env.tcl]
# Local preflight: neither input fits a complete turn, so the provider
# is never called. Verify the distinct interactive input error status.
if {$argc != 1} {error "usage: interactive-status.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_MODELS_URL} {
    unset -nocomplain ::env($key)
}
set fullLine [string repeat x 1048576]
set invalidLine "${fullLine}x"
foreach {input expected} [list "$fullLine\n/quit\n" 1 "$invalidLine\n$fullLine\n/quit\n" 2 "$fullLine\n$invalidLine\n/quit\n" 2] {
    set failed [catch {exec -- $exe ollama http://127.0.0.1:1/api/chat abc --interactive << $input 2>@1} output options]
    if {!$failed || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" ||
        [lindex [dict get $options -errorcode] 2] != $expected ||
        [string first "History full" $output] < 0 ||
        ($expected == 2 && [string first "Invalid input line" $output] < 0)} {
        error "Unexpected interactive exit status: $expected"
    }
}
puts "PASS: three local interactive exit-status checks"

foreach provider {ollama llama} {
    set channel [file tempfile diagnostic]
    try {
        set endpoint http://127.0.0.1:1/api/chat
        set reply [exec -keepnewline -- $exe $provider $endpoint local-demo --interactive << "/provider\n/help\n/quit\n" 2>@ $channel]
        if {$reply ne {}} {error "Provider info produced stdout"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        foreach fragment [list "Provider: $provider" "Model: local-demo" {Chat endpoint: configured (not verified)} {Model listing endpoint: not configured} {CLI request mode: chat (non-streaming)} /provider] {
            if {[string first $fragment $report] < 0} {error "Missing local provider info ($provider): $fragment"}
        }
        if {[string first $endpoint $report] >= 0} {error "Provider info exposed endpoint URL"}
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
if {[string first /provider [exec -- $exe --help]] < 0} {error "Provider info omitted from CLI help"}
puts "PASS: local provider information for both adapters"

set ::env(AGENT_CONTEXT_TOKENS) 32768
set ::env(AGENT_CONTEXT_RESERVE) 4096
set help [exec -- $exe --help]
set supports [expr {[string first {Ollama generation options: AGENT_OLLAMA_NUM_CTX, AGENT_OLLAMA_NUM_PREDICT.} $help] >= 0}]
proc diagnostic {provider expect fragment {emptyKey {}}} {
    global exe
    set args [::agent::test::optionArgs [list $exe $provider http://127.0.0.1:1/api/chat local-demo --interactive] $emptyKey generation]
    set rc [catch {exec -- {*}$args << "/provider\n/context\n/quit\n" 2>@1} out opts]
    set status [expr {$rc ? [lindex [dict get $opts -errorcode] 2] : 0}]
    if {$status != $expect || [string first $fragment $out] < 0} {
        error "Unexpected local generation configuration: $status $out"
    }
    return $out
}
set report [diagnostic ollama 0 {Requested Ollama num_ctx: server default}]
if {[string first "Runtime context capacity: unknown\n" $report] < 0} {
    error "A configured diagnostic limit was incorrectly treated as a measured runtime limit"
}
if {[string first {Requested Ollama num_predict: server default} $report] < 0} {
    error "Diagnostic context setting affected generation defaults"
}
set ::env(AGENT_OLLAMA_NUM_CTX) 32768
set ::env(AGENT_OLLAMA_NUM_PREDICT) 4096
diagnostic llama 2 {Ollama generation settings require provider ollama}
if {$supports} {
    set report [diagnostic ollama 0 {Requested Ollama num_ctx: 32768 (not verified)}]
    if {[string first {Runtime context capacity: unknown (requested limit not verified)} $report] < 0} {
        error "Requested runtime limit was not distinguished from verified runtime"
    }
    if {[string first {Requested Ollama num_predict: 4096 (not verified)} $report] < 0} {
        error "Missing explicit output request"
    }
    unset ::env(AGENT_OLLAMA_NUM_PREDICT)
    diagnostic ollama 0 {Requested Ollama num_predict: server default}
    unset ::env(AGENT_OLLAMA_NUM_CTX)
    set ::env(AGENT_OLLAMA_NUM_PREDICT) 4096
    diagnostic ollama 0 {Requested Ollama num_ctx: server default}
    foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT} {
        unset -nocomplain ::env(AGENT_OLLAMA_NUM_CTX) ::env(AGENT_OLLAMA_NUM_PREDICT)
        foreach value {{} 0 -1 +1 abc 999999999999999999999999999999999999} {
            set empty [::agent::test::setOptionValues [list $key $value]]
            diagnostic ollama 2 "Invalid $key" $empty
        }
    }
} else {
    diagnostic ollama 2 {Ollama generation settings require a newer libai build}
}
puts "PASS: local opt-in generation configuration and validation"

unset -nocomplain ::env(AGENT_OLLAMA_NUM_CTX) ::env(AGENT_OLLAMA_NUM_PREDICT)
set supportsLlama [expr {[string first {llama generation options: AGENT_LLAMA_MAX_TOKENS.} $help] >= 0}]
diagnostic llama 0 {Requested llama max_tokens: server default}
set ::env(AGENT_LLAMA_MAX_TOKENS) 4096
diagnostic ollama 2 {llama generation settings require provider llama}
if {$supportsLlama} {
    diagnostic llama 0 {Requested llama max_tokens: 4096 (not verified)}
    foreach value {{} 0 -1 +1 abc 999999999999999999999999999999999999} {
        set empty [::agent::test::setOptionValues [list AGENT_LLAMA_MAX_TOKENS $value]]
        diagnostic llama 2 {Invalid AGENT_LLAMA_MAX_TOKENS} $empty
    }
} else {
    diagnostic llama 2 {llama generation settings require a newer libai build}
}
unset ::env(AGENT_LLAMA_MAX_TOKENS)
puts "PASS: local opt-in llama generation configuration and validation"

# Both context values are bounded options. Present-empty is invalid,
# absent is the default, and reserve zero remains a valid explicit value.
foreach provider {ollama llama} {
    foreach key {AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE} {
        foreach value {{} -1 +1 abc 999999999999999999999999999999999999} {
            set ::env(AGENT_CONTEXT_TOKENS) 32768
            set ::env(AGENT_CONTEXT_RESERVE) 4096
            set empty [::agent::test::setOptionValues [list $key $value]]
            diagnostic $provider 2 "Invalid $key" $empty
        }
    }
    set ::env(AGENT_CONTEXT_TOKENS) 32768
    set ::env(AGENT_CONTEXT_RESERVE) 0
    diagnostic $provider 0 {Runtime context capacity: unknown}
}
set ::env(AGENT_CONTEXT_TOKENS) 32768
set ::env(AGENT_CONTEXT_RESERVE) 4096
puts "PASS: context option empty/invalid values and explicit zero reserve"

foreach provider {ollama llama} {
    set channel [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/api/chat local-demo --interactive << "/trim-preview 0\n/trim-preview\t10\n/trim-preview\n/trim-preview abc\n/history-sizes\n/history\n/help\n/quit\n" 2>@ $channel]
        if {$reply ne {}} {error "Trim preview produced stdout"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        if {[regexp -all {History trim preview: 0 turns would be removed, 0 bytes would remain \(unchanged\)} $report] != 2 ||
            [regexp -all {Invalid history byte limit} $report] != 2 ||
            [string first {History: 0 turns, 0 bytes} $report] < 0 ||
            [string first {History turn sizes: no complete turns} $report] < 0 ||
            [string first /history-sizes $report] < 0 ||
            [string first {/trim-preview BYTES} $report] < 0} {
            error "Unexpected trim preview report"
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: local history trim preview"

foreach provider {ollama llama} {
    set channel [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/api/chat local-demo --interactive << "/keep-turns 0\n/keep-turns\t3\n/keep-turns 128\n/keep-turns 129\n/keep-turns\n/keep-turns abc\n/history\n/help\n/quit\n" 2>@ $channel]
        if {$reply ne {}} {error "Keep-turns produced stdout"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        if {[regexp -all {History retained: 0 bytes, 0 turns} $report] != 3 ||
            [regexp -all {Invalid history turn limit} $report] != 3 ||
            [string first {History: 0 turns, 0 bytes} $report] < 0 ||
            [string first {/keep-turns N} $report] < 0} {
            error "Unexpected keep-turns report"
        }
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: local history turn retention"

# Status is local, even following an input preflight failure. Clearing
# history does not silently clear the cumulative exit status.
foreach provider {ollama llama} {
    foreach {input expected fragment} [list "/status\n/quit\n" 0 {0 (clean)} "$fullLine\n/status\n/clear\n/status\n/quit\n" 1 {1 (request failed)} "$invalidLine\n/status\n/clear\n/status\n/quit\n" 2 {2 (invalid input)}] {
        set channel [file tempfile diagnostic]
        set replyChannel [file tempfile replyFile]
        try {
            set failed [catch {exec -keepnewline -- $exe $provider http://127.0.0.1:1/api/chat local-demo --interactive << $input >@ $replyChannel 2>@ $channel} output options]
            flush $replyChannel
            seek $replyChannel 0
            set reply [read $replyChannel]
            if {$expected == 0} {
                if {$failed || $reply ne {}} {error "Status produced output or error: $provider"}
            } elseif {!$failed || [lindex [dict get $options -errorcode] 0] ne "CHILDSTATUS" || [lindex [dict get $options -errorcode] 2] != $expected || $reply ne {}} {
                error "Unexpected cumulative status: $provider ($expected)"
            }
            flush $channel
            seek $channel 0
            set report [read $channel]
            set count [expr {$expected == 0 ? 1 : 2}]
            if {[regexp -all -- {Session exit status so far:} $report] != $count ||
                [string first "Session exit status so far: $fragment" $report] < 0 ||
                [regexp -all -- {History state: complete} $report] != $count ||
                [regexp -all -- {Complete turns in memory: 0; 0 bytes} $report] != $count} {
                error "Unexpected local status report: $provider ($expected)"
            }
        } finally {
            close $replyChannel
            close $channel
            file delete -force -- $diagnostic $replyFile
        }
    }
}
puts "PASS: local status reports cumulative exit status and stored history"

# Topic help is entirely local, including unsupported or malformed topics.
foreach provider {ollama llama} {
    set channel [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/api/chat local-demo --interactive << "/help trim-preview\n/help\t/keep-preview  \n/help status\n/help usage\n/help nonsense\n/help trim 1\n/help /\n/help\t\n/quit\n" 2>@ $channel]
        if {$reply ne {}} {error "Help topic produced stdout: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        foreach fragment {
            {/trim-preview BYTES: predict byte-limit trimming}
            {/keep-preview N: predict turn retention}
            {/status: show cumulative exit status}
        } {
            if {[string first $fragment $report] < 0} {error "Missing help topic: $provider ($fragment)"}
        }
        if {[regexp -all -- {Unknown help topic} $report] != 4} {error "Unexpected unknown help topics: $provider"}
        if {[string first /usage [exec -- $exe --help]] >= 0} {
            set expected {/usage: report the last measured token usage}
        } else {
            set expected {/usage: token usage support is not compiled in.}
        }
        if {[string first $expected $report] < 0} {error "Incorrect local token help: $provider"}
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: local topic help for both adapters and token configurations"

# Detailed reference comes from the same table in both CLI and conversation.
set detailed [exec -keepnewline -- $exe --help-commands]
foreach command {help history history-sizes status context provider trim trim-preview keep-turns keep-preview drop undo clear quit usage} {
    set pattern [format {^/%s([ :\[])} $command]
    if {[regexp -line -all -- $pattern $detailed] != 1} {error "Missing or duplicate command description: $command"}
}
foreach {provider endpoint} {ollama /api/chat llama /llama-chat} {
    set channel [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1$endpoint local-demo --interactive << "/help all\n/quit\n" 2>@ $channel]
        if {$reply ne {}} {error "Detailed local help produced model output: $provider"}
        flush $channel
        seek $channel 0
        set report [read $channel]
        if {$report ne "> $detailed> "} {error "Interactive and standalone references differ: $provider"}
    } finally {
        close $channel
        file delete -force -- $diagnostic
    }
}
puts "PASS: standalone and interactive detailed help agree for both adapters"
