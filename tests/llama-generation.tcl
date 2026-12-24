# SPDX-License-Identifier: Apache-2.0
# Explicitly run with the local libai fixture supporting /llama-options.
set exe [lindex $argv 0]
unset -nocomplain ::env(AGENT_OLLAMA_NUM_CTX) ::env(AGENT_OLLAMA_NUM_PREDICT)
set ::env(AGENT_LLAMA_MAX_TOKENS) 4096
set base $::env(IDE_TEST_ENDPOINT)
set reply [exec -keepnewline -- $exe llama $base/llama-options abc << hi]
if {$reply ne "a\x00b"} {error "Unexpected local llama generation reply"}
puts "PASS: explicit llama output setting reached local request fixture"
