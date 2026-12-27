# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: model-info-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
if {[string first {Ollama model info: AGENT_MODEL_INFO_URL} [exec -- $exe --help]]<0} {
    if {[info exists ::env(AGENT_REQUIRE_OPTIONS)] && $::env(AGENT_REQUIRE_OPTIONS) eq "1"} {error "Qualified libai model metadata API missing"}
    puts "SKIP: older libai model metadata unsupported"
    exit 0
}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
set ::env(AGENT_CONTEXT_TOKENS) 100000
set ::env(AGENT_CONTEXT_RESERVE) 4096
set ::env(AGENT_OLLAMA_NUM_CTX) 65536
set ::env(AGENT_OLLAMA_PS_URL) $base/api/ps
foreach {path model required} {
    /api/show mistral3:latest {Architecture model context maximum: 393216 tokens}
    /show-escaped {a"b\c} {Architecture model context maximum: 393216 tokens}
    /show-empty mistral3:latest {Model metadata does not establish a loaded runtime allocation}
    /show-bad mistral3:latest {Model info request failed; no observation available}
    /show-http mistral3:latest {Model info request failed; no observation available}
    /show-limit mistral3:latest {Model info request failed; no observation available}
    /show-remote mistral3:latest {Model info request failed; no observation available}
} {
    set ::env(AGENT_MODEL_INFO_URL) $base$path
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe ollama $base/no-chat $model --interactive << "/context\n/context-refresh\n/model-info\n/context\n/clear\n/context\n/status\n/quit\n" 2>@ $fd]
        flush $fd;seek $fd 0;set report [read $fd]
        if {$reply ne {} || [string first $required $report]<0 || [string first {Configured context capacity: 100000 tokens (not verified)} $report]<0 ||
            [string first {Runtime context capacity: 393216 tokens} $report]>=0 || [string first {Runtime context capacity: 65536 tokens} $report]>=0 ||
            [string first {Session exit status so far: 0 (clean)} $report]<0 || [string first $::env(AGENT_MODEL_INFO_URL) $report]>=0} {error "Unexpected isolated model info ($path): $report"}
        set final [string range $report [string last {History storage:} $report] end]
        if {[string first {Architecture model context maximum: unknown} $final]<0 || [string first {Server-reported serving context: unknown} $final]<0} {error "Metadata survived /clear: $path"}
        if {$path in {/api/show /show-escaped}} {
            if {[regexp -all {Architecture model context maximum: 393216 tokens} $report]!=2 || [regexp -all {Server-reported serving context: 65536 tokens} $report]!=2} {error "Metadata was not retained locally: $path"}
        } elseif {[string first {Architecture model context maximum: 393216 tokens} $report]>=0 || [string first {Server-reported serving context: 65536 tokens} $report]>=0} {error "Unreported or failed response supplied metadata: $path"}
        if {$model eq "mistral3:latest" && [regexp -all {Runtime context capacity: 32768 tokens} $report]!=2} {error "Model metadata changed independent runtime observation: $path"}
    } finally {close $fd;file delete -- $diagnostic}
}
puts "PASS: seven actual isolated Ollama model metadata POSTs, exact escaped ID, runtime independence and failure handling"
