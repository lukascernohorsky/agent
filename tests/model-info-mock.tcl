# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=2} {error "usage: model-info-mock.tcl PATH_TO_AGENT on|off"}
lassign $argv exe mode
set exe [file normalize $exe]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL AGENT_MODEL_INFO_URL} {unset -nocomplain ::env($key)}
proc invoke {provider input} {
    global exe
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/no-chat test:current --interactive << $input 2>@ $fd]
        flush $fd;seek $fd 0;return [list $reply [read $fd]]
    } finally {close $fd;file delete -- $diagnostic}
}
proc expect {value description} {if {![uplevel 1 [list expr $value]]} {error $description}}
if {[string first {Ollama model info: AGENT_MODEL_INFO_URL} [exec -- $exe --help]]<0} {error "Qualified libai model metadata API missing"}
lassign [invoke ollama "/provider\n/context\n/model-info\n/model-info extra\n/quit\n"] reply report
expect {$reply eq {} && [string first {fixture} $report]<0 && [string first {Model info unavailable} $report]>=0 && [string first {Usage: /model-info} $report]>=0} {Unconfigured metadata unexpectedly dispatched}
set ::env(AGENT_MODEL_INFO_URL) http://127.0.0.1:1/api/show
lassign [invoke llama "/model-info\n/provider\n/context\n/quit\n"] reply report
expect {$reply eq {} && [string first {fixture} $report]<0 && [string first {Model info unavailable} $report]>=0 && [string first {Model info endpoint: not configured} $report]>=0} {Non-Ollama metadata unexpectedly dispatched}
set ::env(AGENT_CONTEXT_TOKENS) 100000
set ::env(AGENT_CONTEXT_RESERVE) 4096
set ::env(AGENT_OLLAMA_NUM_CTX) 65536
set ::env(AGENT_OLLAMA_PS_URL) http://127.0.0.1:1/api/ps
set ::env(AGENT_MODELS_URL) http://127.0.0.1:1/api/tags
set input "/provider\n/context\n/context-refresh\n/model-info\n/context\nhi\n/model-info\n/context\n/usage\n/model-info\n/context\n/usage\n/model-info\n/context\n/usage\n/models-refresh\n/model 1\n/context\n/clear\n/context\n/model 1\n/context\n/model-info\n/context\n/status\n/quit\n"
lassign [invoke ollama $input] reply report
expect {$reply eq "ok\n" && [regexp -all {Model info fixture POST } $report]==5 && [regexp -all {Model info fixture PS} $report]==1 && [regexp -all {Model info fixture CHAT} $report]==1 && [regexp -all {Model info fixture TAGS} $report]==1} {Unexpected metadata, runtime, catalog or chat dispatch count}
expect {[regexp -all {Architecture model context maximum: 393216 tokens} $report]==3 && [regexp -all {Server-reported serving context: 65536 tokens} $report]==3 && [string first {Model info request failed; previous observation retained} $report]>=0} {Failed metadata refresh did not retain both previous values}
expect {[regexp -all {Architecture model context maximum: 1000 tokens} $report]==3 && [regexp -all {Server-reported serving context: unknown} $report]>=5 && [string first {Architecture model context maximum: 131072 tokens} $report]>=0 && [string first {Server-reported serving context: 16384 tokens} $report]>=0} {Unknown, changed or new-model metadata incorrectly rendered}
expect {[regexp -all {Runtime context capacity: 32768 tokens} $report]==6 && [string first {Runtime context capacity: 65536 tokens} $report]<0 && [string first {Runtime context capacity: 393216 tokens} $report]<0 && [string first {Runtime context capacity: 16384 tokens} $report]<0} {Metadata contaminated loaded runtime observation}
expect {[regexp -all {Configured context capacity: 100000 tokens \(not verified\)} $report]==9 && [string first {Requested runtime limit 65536: differs from last observation} $report]>=0 && [string first {Requested Ollama num_ctx: 65536 (not verified)} $report]>=0} {Metadata changed requested or configured limits}
expect {[string first {Model change requires empty complete history} $report]>=0 && [string first {Selected model: def} $report]>=0 && [string first {Session exit status so far: 0 (clean)} $report]>=0 && [string first $::env(AGENT_MODEL_INFO_URL) $report]<0} {Model history/diagnostic safety changed}
set afterClear [string range $report [string last {Architecture model context maximum: unknown} $report] end]
expect {[string first {Architecture model context maximum: 131072 tokens} $afterClear]>=0 && [string first {Runtime context capacity: unknown} $afterClear]>=0} {Old model metadata survived selection/reset}
if {$mode eq "on"} {expect {[regexp -all {Last input tokens: 64} $report]==3} {Metadata refresh invalidated measured usage}}
puts "PASS: exact model metadata lifecycle, independent runtime, usage and selection ($mode), no network"
