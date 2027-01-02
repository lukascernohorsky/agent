# SPDX-License-Identifier: Apache-2.0
source [file join [file dirname [file dirname [file normalize [info script]]]] ci freebsd-baseline.tcl]
::agent::ci::checkNativeHost
if {$argc!=1} {error "usage: workspace-native.tcl PATH_TO_AGENT"}
set exe [file normalize [lindex $argv 0]]
source -encoding utf-8 [file join [file dirname [info script]] .. ui text.tcl]
proc check {condition message} {if {![uplevel 1 [list expr $condition]]} {error $message}}
proc rejected {code args} {
    global exe
    set rc [catch {exec -- $exe --workspace {*}$args 2>@1} msg opts]
    check {$rc && [lindex [dict get $opts -errorcode] 0] eq "CHILDSTATUS" &&
        [lindex [dict get $opts -errorcode] 2]==$code} "Unexpected workspace exit"
    return $msg
}
if {$::tcl_platform(platform) eq "windows"} {
    check {[string first {unavailable on Windows} [rejected 2 list unused]]>=0} "Missing unsupported status"
    check {[catch {::agent::workspaceSnapshot $exe list unused} m] && [string first {unavailable on Windows} $m]>=0} "Missing frontend unavailable status"
    puts "PASS: Windows workspace explicitly unavailable"
    exit 0
}
proc fixtureWrite {path data} {
    set fd [open $path wb]
    try {puts -nonewline $fd $data} finally {close $fd}
}
# Physical directory spelling: macOS /tmp and /var are symlinks.
close [file tempfile tmp]
file delete -- $tmp
file mkdir $tmp
set saved [pwd]
try {
    cd $tmp
    set base [exec -- pwd -P]
    cd $saved
    set root [file join $base root]
    set outside [file join $base outside]
    file mkdir [file join $root nested] $outside
    fixtureWrite [file join $root nested {sample [literal].txt}] [binary format H* 48656c6c6f20c48d0a1b5b324a]
    fixtureWrite [file join $outside outside.txt] "outside fixture"
    fixtureWrite [file join $root "name\nline"] {}
    file link -symbolic [file join $root link] $outside
    file link -symbolic [file join $root leaf] [file join $outside outside.txt]
    file link -symbolic [file join $base root-link] $root
    set listing [exec -- $exe --workspace list $root]
    check {[string first "directory\tnested" $listing]>=0 && [string first "symlink\tlink" $listing]>=0 &&
        [string first {name\x0Aline} $listing]>=0 && [string first "outside.txt" $listing]<0} "Incorrect bounded listing"
    set snap [::agent::workspaceSnapshot $exe list $root]
    check {[string first "directory\tnested" [dict get $snap text]]>=0} "Frontend root listing"
    fixtureWrite [file join $root {>literal}] "redirect-like filename"
    check {[dict get [::agent::workspaceSnapshot $exe preview $root {>literal}] text] eq {redirect-like filename}} "Literal frontend path"
    check {[catch {::agent::workspaceSnapshot $exe preview $root link/outside.txt}]} "Frontend followed link"
    check {[catch {::agent::workspaceSnapshot $exe preview $root ../outside/outside.txt}]} "Frontend traversed parent"
    set nested [exec -- $exe --workspace list $root nested]
    check {$nested eq "file\tsample \[literal\].txt"} "Wrong directory listing"
    set preview [exec -- $exe --cli --workspace preview $root {nested/sample [literal].txt}]
    check {[binary encode hex [encoding convertto utf-8 $preview]] eq "48656c6c6f20c48d0a5c757b303031427d5b324a"} "Preview encoding or control escaping"
    foreach path [list link/outside.txt leaf ../outside/outside.txt /outside/outside.txt nested/../leaf nested//x nested/] {
        set msg [rejected 2 preview $root $path]
        check {[string first {outside fixture} $msg]<0} "Unexpected file content"
    }
    rejected 2 list [file join $base root-link]
    rejected 2 list $root link
    rejected 2 list $root nested/..
    rejected 2 preview $root nested
    rejected 2 list relative
    rejected 2 preview $root [string repeat x 4097]
    rejected 2 preview $root {}
    rejected 2 list
    set fifo [file join $root fifo]
    exec -- mkfifo $fifo
    rejected 2 preview $root fifo
    set path [file join $root limit]
    foreach data [list [binary format H* 610062] [binary format H* eda080] [string repeat x 1048577] [string repeat "\n" 20001]] {
        fixtureWrite $path $data
        rejected 2 preview $root limit
    }
    fixtureWrite $path [binary format H* 610062]
    check {[catch {::agent::workspaceSnapshot $exe preview $root limit} msg] && [string first {NUL-free UTF-8} $msg]>=0} "Missing binary refusal detail"
    fixtureWrite $path [string repeat x 1048576]
    check {[string length [exec -- $exe --workspace preview $root limit]]==1048576} "Exact byte limit"
    fixtureWrite $path [string repeat "\n" 20000]
    check {[string length [exec -keepnewline -- $exe --workspace preview $root limit]]==20000} "Exact row limit"
    fixtureWrite $path {}
    check {[exec -- $exe --workspace preview $root limit] eq {}} "Empty file"
    set large [file join $root large]
    file mkdir $large
    for {set i 0} {$i<257} {incr i} {fixtureWrite [file join $large $i] {}}
    set report [rejected 3 list $root large]
    check {[regexp -all -line {^file\t} $report]==256 &&
        [string first {listing limited to 256 entries} $report]>=0} "Listing cap"
    set limited [::agent::workspaceSnapshot $exe list $root large]
    check {[dict get $limited limited] && [regexp -all -line {^file\t} [dict get $limited text]]==256} "Frontend listing cap"
    set file [file join $root limit]
    fixtureWrite $file [string repeat "\x1b" 150000]
    check {[catch {::agent::workspaceSnapshot $exe preview $root limit} msg] && [string first {1 MiB} $msg]>=0} "Frontend display cap"
    foreach invalid {00 zz 0} {
        check {[catch {exec -- $exe --workspace-wire list $invalid 2>@1} msg opts] && [lindex [dict get $opts -errorcode] 2]==2} "Invalid frontend arguments"
    }
    set fd [open [file join $outside outside.txt] rb]
    try {check {[read $fd] eq {outside fixture}} "Fixture changed"} finally {close $fd}
    puts "PASS: explicitly selected read-only workspace, bounded listing/UTF-8 preview, symlinks and nonregular entries refused"
} finally {
    cd $saved
    file delete -force -- $tmp
}
