# SPDX-License-Identifier: Apache-2.0
set exe [lindex $argv 0]
set base $::env(IDE_TEST_ENDPOINT)
set reply [exec -keepnewline -- $exe ollama $base/api/chat abc << hi]
if {$reply ne "a\x00b"} {error "Unexpected Ollama reply"}
set reply [exec -keepnewline -- $exe llama $base/llama-chat abc << hi]
if {$reply ne "a\x00b"} {error "Unexpected llama-server reply"}
