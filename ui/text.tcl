# SPDX-License-Identifier: Apache-2.0
# Measure external UTF-8 bytes, not the interpreter's internal representation.
namespace eval ::agent {}
proc ::agent::utf8Bytes {text} {
    string length [encoding convertto utf-8 $text]
}
# Preserve model formatting while ensuring the next prompt starts on a new line.
proc ::agent::withFinalNewline {text} {
    if {[string index $text end] ne "\n"} {append text "\n"}
    return $text
}
# Frontends report cumulative local counts, independent of the transcript.
proc ::agent::sessionCounts {completed failed rejected} {
    return "Session: $completed completed, $failed failed, $rejected rejected"
}
