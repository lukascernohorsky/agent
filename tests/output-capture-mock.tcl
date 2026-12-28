# SPDX-License-Identifier: Apache-2.0
# Run the production CLI against a local deterministic provider fixture.
if {$argc != 1} {error "expected executable"}
set exe [lindex $argv 0]
set tmp [file tempfile tmpPath]; close $tmp
set raw [file tempfile rawPath]; close $raw
proc invoke {input interactive} {
    global exe tmpPath rawPath
    set command [list $exe ollama http://127.0.0.1:1/api/chat model]
    if {$interactive} {lappend command --interactive}
    set rc [catch {exec {*}$command << $input > $rawPath 2> $tmpPath} message opts]
    set fh [open $rawPath rb]; set bytes [read $fh]; close $fh
    set fh [open $tmpPath rb]; set diagnostics [read $fh]; close $fh
    if {$rc && [lindex [dict get $opts -errorcode] 0] ne "CHILDSTATUS"} {
        return -options $opts $message
    }
    return [list $rc $bytes $diagnostics]
}
proc require {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
try {
    lassign [invoke exact 0] rc bytes diagnostics
    require {$rc==0 && [string length $bytes]==1048576 && [string range $bytes 0 3] eq "A\r\n\x00" && [string range $bytes 4 end] eq [string repeat x 1048572]} "exact limit rejected or raw response differs"
    lassign [invoke empty 0] rc bytes diagnostics
    require {$rc==0 && $bytes eq {}} "empty completion should succeed"
    lassign [invoke over 0] rc bytes diagnostics
    require {$rc==1 && $bytes eq {}} "overflow published partial data"
    lassign [invoke fail 0] rc bytes diagnostics
    require {$rc==1 && $bytes eq {}} "transport failure published partial data"
    lassign [invoke "first\nfail\nnext\n/quit\n" 1] rc bytes diagnostics
    require {$rc==1 && $bytes eq "ok\nnext\n"} "failed turn changed response history"
    lassign [invoke incomplete 0] rc bytes diagnostics
    if {[string first "fixture completion check: strict" $diagnostics]>=0} {
        require {$rc==1 && $bytes eq {}} "incomplete response published data"
    } else {
        require {[string first "fixture completion check: legacy" $diagnostics]>=0 && $rc==0 && $bytes eq "temporary"} "legacy SDK behavior changed"
    }
    puts "PASS native output capture: exact limit, bytes, empty, overflow, transport, successful history, completion"
} finally {file delete -force $tmpPath $rawPath}
