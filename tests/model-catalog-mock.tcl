# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=2} {error "usage: model-catalog-mock.tcl PATH_TO_AGENT on|off"}
lassign $argv exe mode
set exe [file normalize $exe]
foreach key {AGENT_OLLAMA_NUM_CTX AGENT_OLLAMA_NUM_PREDICT AGENT_CONTEXT_TOKENS AGENT_CONTEXT_RESERVE AGENT_LLAMA_MAX_TOKENS AGENT_OLLAMA_PS_URL AGENT_MODELS_URL} {unset -nocomplain ::env($key)}
proc invoke {provider input} {
    global exe
    set fd [file tempfile diagnostic]
    try {
        set reply [exec -keepnewline -- $exe $provider http://127.0.0.1:1/no-chat test:current --interactive << $input 2>@ $fd]
        flush $fd;seek $fd 0;return [list $reply [read $fd]]
    } finally {close $fd;file delete -- $diagnostic}
}
proc expect {value description} {if {![uplevel 1 [list expr $value]]} {error $description}}
foreach {provider endpoint} {ollama /api/tags llama /v1/models} {
    unset -nocomplain ::env(AGENT_MODELS_URL)
    lassign [invoke $provider "/models\n/models-refresh\n/model 1\n/provider\n/models extra\n/models-refresh extra\n/model 0\n/model 999999999999999999999\n/quit\n"] reply report
    expect {$reply eq {} && [string first {Catalog fixture} $report]<0 && [string first {Model catalog refresh unavailable} $report]>=0} {Unconfigured catalog unexpectedly made a request}
    set ::env(AGENT_MODELS_URL) http://127.0.0.1:1$endpoint
    set ::env(AGENT_CATALOG_FIXTURE_PROVIDER) $provider
    if {$provider eq "ollama"} {set ::env(AGENT_OLLAMA_PS_URL) http://127.0.0.1:1/api/ps} else {unset -nocomplain ::env(AGENT_OLLAMA_PS_URL)}
    set before [expr {$provider eq "ollama"?"/context-refresh\n":""}]
    set input "/provider\n/models\n$before/models-refresh\n/model 1\n/context\n/model 02\n/context\n/provider\nhi\n/model 1\n/model 3\n/usage\n/models-refresh\n/models\n/models-refresh\n/models\n/model 1\n/models-refresh\n/models-refresh\n/models-refresh\n/models\n/models-refresh\n/models-refresh\n/models\n/provider\n/clear\n/model 1\n/provider\n/context\n/quit\n"
    lassign [invoke $provider $input] reply report
    expect {$reply eq "ok\n" && [regexp -all {Catalog fixture GET } $report]==8 && [regexp -all {Catalog fixture CHAT def} $report]==1} {Unexpected model list or chat dispatch count}
    expect {[regexp -all {Model catalog refresh failed; previous catalog retained} $report]==5 && [string first {partial} $report]<0 && [string first {overflow} $report]<0} {Failed refresh published partial/over-limit results}
    expect {[string first {Model catalog: 0 entries} $report]>=0 && [string first {Model catalog: 2 entries} $report]>=0 && [regexp -all {Model catalog: 4 entries} $report]>=2} {Catalog states not retained or replaced correctly}
    expect {[regexp -all {Selected model: def \(local selection; no request made\)} $report]==1 && [string first {Selected model: new (local selection; no request made)} $report]>=0 && [regexp -all {Model unchanged} $report]==2} {Explicit model selection not performed exactly}
    expect {[string first {Model change requires empty complete history} $report]>=0 && [string first {Model: test:current} $report]>=0 && [string first {Model: def} $report]>=0 && [string first {Model: new} $report]>=0} {History guard or selected identifier incorrect}
    expect {[string first {strange\x1B\x5Cid} $report]>=0 && [string first "\x1b" $report]<0 && [string first $::env(AGENT_MODELS_URL) $report]<0} {Catalog identifiers or URL unsafe in diagnostics}
    if {$provider eq "ollama"} {
        expect {[regexp -all {Runtime context capacity: 32768 tokens} $report]==2 && [regexp -all {Runtime context capacity: unknown} $report]>=2} {Model change did not invalidate historical runtime observation}
    }
    if {$mode eq "on"} {expect {[string first {Last input tokens: 64} $report]>=0} {Same model selection invalidated valid usage}}
    lassign [invoke $provider "/models-refresh\n/model 4\n/provider\n/quit\n"] reply report
    expect {$reply eq {} && [regexp -all {Catalog fixture GET } $report]==1 && [string first {Selected model: strange\x1B\x5Cid} $report]>=0 && [string first {Model: strange\x1B\x5Cid} $report]>=0 && [string first "\x1b" $report]<0} {Selected unsafe display bytes were not escaped}

    if {[string first {Catalog fixture ranked available} $report]>=0} {
        set ::env(AGENT_CATALOG_FIXTURE_RANKED) 1
        try {
            lassign [invoke $provider "/models-find def\n/models-refresh\n/models-find\n/models-find DEF\n/models-find xyz\n/model 3\n/models-find def\n/provider\n/quit\n"] reply report
            expect {$reply eq {} && [regexp -all {Catalog fixture GET } $report]==1 && [string first {Catalog fixture CHAT} $report]<0} {Ranked search dispatched a request or chat}
            expect {[string first {Model catalog unavailable} $report]>=0 && [string first {Usage: /models-find LITERAL} $report]>=0 && [string first {Model catalog matches: 0} $report]>=0} {Ranked search did not report empty or unavailable catalog}
            expect {[regexp {Model catalog matches: 5 \(original entry numbers\)\n  3   def\n  4   Def\n  5   def\n  2   def-long\n  1   x-def} $report]} {Ranked results did not retain original numbers and exact/prefix/interior ordering}
            expect {[string first {Selected model: def (local selection; no request made)} $report]>=0 && [string first {Model: def} $report]>=0 && [regexp {Model catalog matches: 5 \(original entry numbers\)\n  3 \* def\n  4   Def\n  5 \* def} $report]} {Ranked display changed selection or exact duplicate markers}
        } finally {unset ::env(AGENT_CATALOG_FIXTURE_RANKED)}
    }

}
puts "PASS: exact model catalog lifecycle and selection for both providers ($mode), no network"
