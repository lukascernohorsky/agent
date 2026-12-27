# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: model-catalog-loopback.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
set base $::env(IDE_TEST_ENDPOINT)
if {![regexp {^http://127\.0\.0\.1:[0-9]+$} $base]} {error "Invalid isolated fixture endpoint"}
if {[string first {Model catalog: AGENT_MODELS_URL} [exec -- $exe --help]]<0} {
    if {[info exists ::env(AGENT_REQUIRE_OPTIONS)] && $::env(AGENT_REQUIRE_OPTIONS) eq "1"} {error "Qualified libai model catalog missing"}
    puts "SKIP: older libai model catalog unsupported"
    exit 0
}
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL} {unset -nocomplain ::env($key)}
proc invoke {provider chat input} {
    global exe base
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider $base$chat initial --interactive << $input 2>@ $fd]
        flush $fd;seek $fd 0;return [list $reply [read $fd]]
    } finally {close $fd;file delete -- $diagnostic}
}
foreach {provider endpoint chat entries} {ollama /api/tags /api/chat 1 llama /v1/models /llama-chat 2} {
    set ::env(AGENT_MODELS_URL) $base$endpoint
    set intermediate [expr {$provider eq "llama"?"/model 2\n/provider\n":""}]
    lassign [invoke $provider $chat "/provider\n/models\n/models-refresh\n$intermediate/model 1\n/provider\nhi\n/quit\n"] reply report
    if {$reply ne "a\x00b\n" || [string first "Model catalog: $entries entries" $report]<0 ||
        [string first {Selected model: abc (local selection; no request made)} $report]<0 ||
        [string first {Model: abc} $report]<0 || [string first $::env(AGENT_MODELS_URL) $report]>=0} {error "Unexpected real listing/selected chat ($provider): $report"}
    if {$provider eq "llama" && [string first {Selected model: def} $report]<0} {error "Second model not selectable"}
}
set ::env(AGENT_MODELS_URL) $base/bad-models
lassign [invoke llama /no-chat "/models-refresh\n/models\n/model 1\n/provider\n/quit\n"] reply report
if {$reply ne {} || [string first {Model catalog refresh failed; no catalog available} $report]<0 ||
    [string first {Model catalog unavailable} $report]<0 || [string first {Model: initial} $report]<0 ||
    [string first {Selected model:} $report]>=0 || [string first {abc} $report]>=0} {error "Malformed real model list was published: $report"}
puts "PASS: actual loopback model lists and selected chat for both providers; malformed response rejected"
