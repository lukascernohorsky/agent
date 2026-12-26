# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
# Explicitly run with a local libai fixture supporting /api/chat-options.
set exe [lindex $argv 0]
set ::env(AGENT_OLLAMA_NUM_CTX) 32768
set ::env(AGENT_OLLAMA_NUM_PREDICT) 4096
set base $::env(IDE_TEST_ENDPOINT)
set reply [exec -keepnewline -- $exe ollama $base/api/chat-options abc << hi]
if {$reply ne "a\x00b"} {error "Unexpected local generation reply"}
puts "PASS: explicit context and output settings reached local request fixture"
