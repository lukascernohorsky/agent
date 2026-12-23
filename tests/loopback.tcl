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
