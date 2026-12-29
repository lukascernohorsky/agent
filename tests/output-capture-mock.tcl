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
    # New local query emits diagnostics only; an unexpected provider request
    # would fail the fixture, including invalid command arguments.
    lassign [invoke "/help output\n/output\nmetrics\n/output\n/output extra\nlines\n/output\nempty\n/output\nfail\n/output\nmetrics\n/output\ncancel\n/output\n/clear\n/output\n/quit\n" 1] rc bytes diagnostics
    require {$rc==1 && $bytes eq "A\r\n\xc3\xa9\nZ\na\n\xc3\xa9\n\n\nA\r\n\xc3\xa9\nZ\n"} "local output query changed raw response or sent input"
    require {[string first "/output: show measured visible reply" $diagnostics]>=0} "local help missing"
    require {[string first "Usage: /output" $diagnostics]>=0} "unexpected query argument not refused"
    if {[string first "requires newer libai text-output support" $diagnostics]>=0} {
        require {[regexp -all {requires newer libai text-output support} $diagnostics]==8} "legacy SDK local query changed"
    } else {
        require {[string first "Visible output: 7 bytes; 3 logical lines; 2 LF breaks; final LF: no" $diagnostics]>=0 &&
            [string first "Visible output: 5 bytes; 2 logical lines; 2 LF breaks; final LF: yes" $diagnostics]>=0 &&
            [string first "Visible output: 0 bytes; 0 logical lines; 0 LF breaks; final LF: no" $diagnostics]>=0} "completed visible metrics incorrect"
        require {[regexp -all {Visible output: unavailable} $diagnostics]==4} "missing initial, failed, cancelled or cleared observation"
    }
    lassign [invoke "/help output-total\n/output-total\n/output-total extra\nmetrics\n/output-total\nlines\n/output-total\nempty\n/output-total\nfail\n/output-total\nmetrics\n/output-total\ncancel\n/output-total\n/clear\n/output-total\n/quit\n" 1] rc bytes diagnostics
    require {$rc==1 && $bytes eq "A\r\n\xc3\xa9\nZ\na\n\xc3\xa9\n\n\nA\r\n\xc3\xa9\nZ\n"} "cumulative local query changed raw response or sent input"
    require {[string first "/output-total: show cumulative completed reply" $diagnostics]>=0 && [string first "Usage: /output-total" $diagnostics]>=0} "cumulative local help or argument refusal missing"
    if {[string first "requires newer libai text-output support" $diagnostics]>=0} {
        require {[regexp -all {Process visible output: unavailable} $diagnostics]==8} "legacy cumulative query changed"
    } else {
        set reports [regexp -all -inline {Process visible output: [0-9]+ completed replies; [0-9]+ bytes; [0-9]+ logical lines; [0-9]+ LF breaks} $diagnostics]
        set expected [lmap {n bytes lines breaks} {0 0 0 0 1 7 3 2 2 12 5 4 3 12 5 4 3 12 5 4 4 19 8 6 4 19 8 6 4 19 8 6} {
            format {Process visible output: %d completed replies; %d bytes; %d logical lines; %d LF breaks} $n $bytes $lines $breaks
        }]
        require {$reports eq $expected} "cumulative successful response totals differ: $reports"
        set boundaries [regexp -all -inline {Process visible reply boundaries: [0-9]+ empty; [0-9]+ final LF; [0-9]+ nonempty without final LF} $diagnostics]
        if {[string first "fixture output summary: enabled" $diagnostics]>=0} {
            set expectedBoundaries [lmap {empty terminated unterminated} {0 0 0 0 0 1 0 1 1 1 1 1 1 1 1 1 1 2 1 1 2 1 1 2} {
                format {Process visible reply boundaries: %d empty; %d final LF; %d nonempty without final LF} $empty $terminated $unterminated
            }]
            require {$boundaries eq $expectedBoundaries} "completed-response boundaries differ: $boundaries"
            puts "PASS native libai text-summary: exact empty/final-LF/unterminated periods"
        } else {
            require {[string first "fixture output summary: legacy" $diagnostics]>=0 && $boundaries eq {}} "legacy SDK unexpectedly reports new summary"
            puts "PASS native legacy text-output totals unchanged"
        }
    }
    lassign [invoke "exact\n/output\n/output-total\n/clear\n/output\n/output-total\n/quit\n" 1] rc bytes diagnostics
    require {$rc==0 && [string length $bytes]==1048577 && [string index $bytes end] eq "\n"} "output query exact limit changed"
    if {[string first "requires newer libai text-output support" $diagnostics]<0} {
        require {[string first "Visible output: 1048576 bytes; 2 logical lines; 1 LF breaks; final LF: no" $diagnostics]>=0} "exact limit measurement or unsaved reply lost"
        require {[regexp -all {Process visible output: 1 completed replies; 1048576 bytes; 2 logical lines; 1 LF breaks} $diagnostics]==2} "unsaved reply or cleared cumulative total lost"
    }
    puts "PASS native output report: local help, exact bytes/LF/lines, failures, reset and old SDK"
    puts "PASS native cumulative output: exact completed replies, reset boundaries, local query and old SDK"
    puts "PASS native output capture: exact limit, bytes, empty, overflow, transport, successful history, completion"
} finally {file delete -force $tmpPath $rawPath}
