# SPDX-License-Identifier: Apache-2.0
# Measure external UTF-8 bytes, not the interpreter's internal representation.
namespace eval ::agent {}
proc ::agent::utf8Bytes {text} {
    string length [encoding convertto utf-8 $text]
}
