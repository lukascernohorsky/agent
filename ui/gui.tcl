# SPDX-License-Identifier: Apache-2.0
if {$argv eq {--help}} {
    puts "Usage: wish gui.tcl ?--session? AGENT PROVIDER URL MODEL"
    exit 0
}
set sessionEnabled [expr {[lindex $argv 0] eq "--session"}]
if {$sessionEnabled} {set argv [lrange $argv 1 end]}
if {[llength $argv] != 4} {
    puts stderr "Usage: wish gui.tcl AGENT PROVIDER URL MODEL"
    exit 2
}
# A direct Tcl launcher can supply Xcursor hints before Tk initializes.
# Existing wish invocations and GUI tests with Tk already loaded retain
# their native defaults; no late mutation of desktop settings.
set ::agentNativeUiWait [expr {[package provide Tk] eq {} &&
    [file normalize [info script]] eq [file normalize $argv0]}]
source -encoding utf-8 [file join [file dirname [info script]] nativeui cursor.tcl]
::nativeui::cursor::preflight
package require Tk 8.6 9
::nativeui::cursor::initWindows
source -encoding utf-8 [file join [file dirname [info script]] text.tcl]
source -encoding utf-8 [file join [file dirname [info script]] session.tcl]
source -encoding utf-8 [file join [file dirname [info script]] appearance.tcl]
lassign $argv exe provider url model
if {$sessionEnabled && (![::agent::session::modelValid $model] || ![::agent::session::supported $exe])} {
    puts stderr "Native session mode unavailable; use matching Agent executable and model"
    exit 2
}
set sessionState [::agent::session::empty]
set sessionRevision 0
set sessionArchiveView {}
set sessionArchiveTurn 1
set sessionArchiveRole user
set sessionInputPath {}
proc captureReadingWidget {widget} {
    set values {}
    foreach option {-background -foreground -selectbackground -selectforeground -inactiveselectbackground} {
        lappend values $option [$widget cget $option]
    }
    return $values
}
proc captureReadingTag {widget tag} {
    return [list -background [$widget tag cget $tag -background] -foreground [$widget tag cget $tag -foreground]]
}
proc applyReadingPalette {} {
    global readingPaletteMode transcriptNativePalette transcriptSystemPalette previewNativePalette previewSystemPalette
    ::agent::appearance::sync_mode
    set systemPalette [::agent::readingPalette $::agent::appearance::effectiveMode]
    if {$systemPalette eq {}} {
        set transcriptSystemPalette $transcriptNativePalette
        set previewSystemPalette $previewNativePalette
    } else {
        set transcriptSystemPalette $systemPalette
        set previewSystemPalette [dict get $systemPalette widget]
    }
    set palette [::agent::readingPalette $readingPaletteMode]
    if {$palette eq {}} {set logPalette $transcriptSystemPalette} else {set logPalette $palette}
    .log configure {*}[dict get $logPalette widget]
    if {[winfo exists .contextPreview.body]} {
        .contextPreview.body configure {*}[dict get $logPalette widget]
    }
    .log tag configure searchMatch {*}[dict get $logPalette current]
    .log tag configure allMatches {*}[dict get $logPalette all]
    if {[winfo exists .draftPreview.body]} {
        if {$palette eq {}} {set options $previewSystemPalette} else {set options [dict get $palette widget]}
        .draftPreview.body configure {*}$options
    }
}
set channel ""
set output ""
set outputLimit 1048576
set transcriptByteLimit 4194304
set discardedTranscriptLines 0
set transcriptEpoch 0
set transcriptLineSnapshot {}
set transcriptLineInput {}
set transcriptBookmarks {}
set transcriptSections {}
set transcriptOutlineRows {}
set transcriptOutlineFilter All
set completed 0
set failedRequests 0
set rejected 0
set wrapTranscript 1
set followTranscript 1
set pendingTranscriptUpdates 0
set parkedPrompt {}
set failedPrompt {}
set inFlightPrompt {}
set requestSerial 0
set draftPreviewScope {}
set draftPreviewPagedLines {}
set draftPreviewPageLocation 1.0
set composerText {}
set composerVisibleText {}
set composerPageStart 0
set composerPageLength 0
set composerRendering 0
set composerModelWriting 0
set composerPendingRender {}
set composerRenderAfter {}
set composerRevision 0
set parkedRevision 0
set draftEditorRevision {}
set draftEditorScope {}
set draftEditorOriginal {}
set draftEditorGeneration 0
set draftEditorQuery {}
set draftEditorReplacement {}
set composerBudgetPending {}
set lastTranscriptQuery ""
set transcriptQuery ""
set matchTranscriptCase 0
set showTranscriptTools 1
set compactLayout 0
set compactSearchShown 0
set contextPreviewVisible 0
set contextPreviewPages {}
set contextPreviewIndex 0
set contextPreviewScope {}
set latestResponseSnapshot {}
set contextPreviewResponseBytes 0
set contextPreviewArchiveBytes 0
set contextPreviewFile {}
set contextPreviewRevision 0
wm title . "Agent"
text .log -wrap word -state disabled -yscrollcommand [list .scroll set] \
    -xscrollcommand [list .hscroll set]
# Own a font per transcript rather than changing the Tk system font used
# by the other widgets.
font create AgentTranscriptFont {*}[font actual [.log cget -font]]
set transcriptBaseSize [font configure AgentTranscriptFont -size]
.log configure -font AgentTranscriptFont
.log tag configure searchMatch -background #f6db75 -foreground black
.log tag configure allMatches -background #d1e6fa -foreground black
set transcriptNativePalette [dict create widget [captureReadingWidget .log] current [captureReadingTag .log searchMatch] all [captureReadingTag .log allMatches]]
set transcriptSystemPalette $transcriptNativePalette
set readingPaletteMode System
set previewNativePalette {}
set previewSystemPalette {}
# Keep the current match and native selection more prominent than the
# optional snapshot of all matches.
.log tag lower allMatches sel
ttk::scrollbar .scroll -orient vertical -command scrollTranscript
ttk::scrollbar .hscroll -orient horizontal -command [list .log xview]
ttk::frame .composer
ttk::entry .prompt -textvariable composerVisibleText
ttk::frame .composer.pages
ttk::button .composer.pages.previous -text "Previous page" -command [list composerNavigatePage previous]
ttk::button .composer.pages.next -text "Next page" -command [list composerNavigatePage next]
ttk::button .composer.pages.discard -text "Clear full prompt" -command clearPromptModel
ttk::label .composer.pages.position -text ""
pack .composer.pages.previous .composer.pages.next .composer.pages.discard -side left
pack .composer.pages.position -side left -padx 4
ttk::menubutton .draft -text Draft -menu .draft.menu
menu .draft.menu -tearoff 0
.draft.menu add command -label "Park current prompt" -command [list promptDraft park]
.draft.menu add command -label "Restore parked prompt" -command [list promptDraft restore]
.draft.menu add command -label "Swap parked and current" -command [list promptDraft swap]
.draft.menu add separator
.draft.menu add command -label "Discard parked prompt" -command [list promptDraft discard]
.draft.menu add separator
.draft.menu add command -label "Preview current draft..." -command [list openDraftPreview current]
.draft.menu add command -label "Preview parked draft..." -command [list openDraftPreview parked]
.draft.menu add command -label "Pin current draft in side preview" -command [list pinContextPreview current]
.draft.menu add command -label "Pin parked draft in side preview" -command [list pinContextPreview parked]
.draft.menu add command -label "Edit in expanded composer..." -command openDraftEditor
.draft.menu add command -label "Edit parked draft in expanded composer..." -command [list openDraftEditor parked]
.draft.menu add separator
.draft.menu add command -label "Restore last failed prompt" -command [list failedPromptAction restore]
.draft.menu add command -label "Park last failed prompt" -command [list failedPromptAction park]
.draft.menu add command -label "Discard last failed prompt" -command [list failedPromptAction discard]
ttk::label .draftFeedback -text "No parked prompt"
ttk::label .promptBudget -text ""
ttk::button .send -text Send -command send
ttk::button .clear -text "Clear transcript" -command clearTranscript
ttk::label .status -text Ready
ttk::checkbutton .wrap -text "Wrap transcript" -variable wrapTranscript -command updateTranscriptWrap
ttk::checkbutton .follow -text "Follow new output" -variable followTranscript -command updateTranscriptFollow
ttk::frame .reading
ttk::frame .compactStatus
# Fixed width avoids reflowing the reading viewport when the count changes.
ttk::button .latest -text Latest -width 23 -command [list navigateTranscript latest]
ttk::frame .search
ttk::entry .search.query -textvariable transcriptQuery
ttk::button .search.next -text "Find next" -command findTranscript
ttk::button .search.previous -text "Find previous" -command [list findTranscript previous]
ttk::checkbutton .search.case -text "Match case" -variable matchTranscriptCase -command resetTranscriptSearch
ttk::label .search.result -text ""
ttk::button .search.all -text "Highlight matches" -command highlightTranscriptMatches
ttk::button .search.clear -text "Clear marks" -command clearTranscriptMarks
ttk::label .search.summary -text ""
ttk::button .search.hide -text "Hide search" -command hideCompactSearch
grid .search.query -row 0 -column 0 -columnspan 4 -sticky ew
grid .search.previous -row 1 -column 0 -sticky w
grid .search.next -row 1 -column 1 -sticky w
grid .search.case -row 1 -column 2 -sticky w
grid .search.result -row 1 -column 3 -sticky w
grid .search.all -row 2 -column 0 -sticky w
grid .search.clear -row 2 -column 1 -sticky w
grid .search.summary -row 2 -column 2 -columnspan 2 -sticky w
grid .search.hide -row 0 -column 3 -sticky ew
grid remove .search.hide
grid columnconfigure .search 3 -weight 1
ttk::frame .export
ttk::label .transcriptFeedback -text ""
ttk::label .retention -text ""
ttk::checkbutton .tools -text "Transcript tools" -variable showTranscriptTools -command updateTranscriptTools
ttk::frame .nav
ttk::button .nav.first -text "Oldest" -command [list navigateTranscript oldest]
ttk::button .nav.last -text "Latest" -command [list navigateTranscript latest]
ttk::button .nav.select -text "Select transcript" -command selectTranscript
ttk::button .nav.clear -text "Clear selection" -command clearTranscriptSelection
ttk::button .nav.find -text "Find selection" -command findSelectedTranscript
ttk::button .nav.copySelection -text "Copy selection" -command [list copyTranscript selection]
ttk::button .nav.copyAll -text "Copy transcript" -command [list copyTranscript all]
grid .nav.first -row 0 -column 0 -sticky w
grid .nav.last -row 0 -column 1 -sticky w
grid .nav.select -row 1 -column 0 -sticky w
grid .nav.clear -row 1 -column 1 -sticky w
grid .nav.find -row 1 -column 2 -sticky w
grid .nav.copySelection -row 2 -column 0 -sticky w
grid .nav.copyAll -row 2 -column 1 -sticky w
ttk::frame .fontbar
ttk::button .fontbar.smaller -text "Smaller text" -command [list zoomTranscript smaller]
ttk::button .fontbar.larger -text "Larger text" -command [list zoomTranscript larger]
ttk::button .fontbar.reset -text "Reset text size" -command [list zoomTranscript reset]
pack .fontbar.smaller .fontbar.larger .fontbar.reset -side left
ttk::button .export.save -text "Save transcript..." -command saveTranscript
ttk::button .export.saveSelection -text "Save selection..." -command [list saveTranscript selection]
ttk::button .export.info -text "Transcript info" -command showTranscriptInfo
ttk::button .export.selectionInfo -text "Selection info" -command showTranscriptSelectionInfo
grid .export.save -row 0 -column 0 -sticky w
grid .export.info -row 0 -column 1 -sticky w
grid .export.selectionInfo -row 0 -column 2 -sticky w
grid .export.saveSelection -row 1 -column 0 -sticky w
grid columnconfigure .export 2 -weight 1
grid .log -row 0 -column 0 -columnspan 2 -sticky nsew
grid .scroll -row 0 -column 2 -sticky ns
grid .hscroll -row 1 -column 0 -columnspan 2 -sticky ew
grid remove .hscroll
grid .composer -row 2 -column 0 -columnspan 2 -sticky ew
grid .prompt -in .composer -row 0 -column 0 -sticky ew
grid .draft -in .composer -row 0 -column 1
grid .send -in .composer -row 0 -column 2
grid .draftFeedback -in .composer -row 1 -column 0 -columnspan 3 -sticky w
grid .promptBudget -in .composer -row 2 -column 0 -columnspan 3 -sticky w
grid .composer.pages -row 3 -column 0 -columnspan 3 -sticky ew
grid remove .composer.pages
grid columnconfigure .composer 0 -weight 1
if {$sessionEnabled} {
    ttk::frame .sessionBar
    ttk::menubutton .sessionBar.menu -text Session -menu .sessionBar.menu.items
    menu .sessionBar.menu.items -tearoff 0
    .sessionBar.menu.items add command -label "New session..." -command newGuiSession
    .sessionBar.menu.items add command -label "Save session..." -command saveGuiSession
    .sessionBar.menu.items add command -label "Resume session..." -command resumeGuiSession
    .sessionBar.menu.items add command -label "View session history..." -command [list openGuiArchiveView current]
    .sessionBar.menu.items add command -label "Preview archive..." -command [list openGuiArchiveView file]
    .sessionBar.menu.items add command -label "Choose model..." -command openSessionModel
    ttk::label .sessionBar.summary -text ""
    ttk::button .sessionBar.discard -text "Discard pending result" -command discardSessionResult -state disabled
    pack .sessionBar.menu .sessionBar.summary -side left
    pack .sessionBar.discard -side right
    grid .sessionBar -in .composer -row 4 -column 0 -columnspan 3 -sticky ew
    .sessionBar.summary configure -text [::agent::session::summary $sessionState]
}
grid .status -row 3 -column 0 -sticky w
grid .compactStatus -row 3 -column 0 -sticky ew
grid remove .compactStatus
grid columnconfigure .compactStatus 0 -weight 1
grid .clear -row 3 -column 1 -sticky e
grid .reading -row 4 -column 0 -columnspan 2 -sticky ew
grid .wrap -in .reading -row 0 -column 0 -sticky w
grid .follow -in .reading -row 0 -column 1 -sticky e
grid .latest -in .reading -row 0 -column 2 -sticky e
grid columnconfigure .reading 0 -weight 1
grid .search -row 5 -column 0 -columnspan 2 -sticky ew
grid .export -row 6 -column 0 -columnspan 2 -sticky ew
grid .retention -row 7 -column 0 -sticky w
grid .tools -row 7 -column 1 -sticky e
grid .nav -row 8 -column 0 -columnspan 2 -sticky w
grid .fontbar -row 9 -column 0 -columnspan 2 -sticky e
# Keep feedback and every local transcript action available even when
# F8 hides the optional tool panels.
ttk::menubutton .transcriptActions -text "Transcript actions" -menu .transcriptActions.menu
menu .transcriptActions.menu -tearoff 0
menu .transcriptActions.menu.reading -tearoff 0
foreach {label mode} {System System Light Light Dark Dark {High contrast} Contrast} {
    .transcriptActions.menu.reading add radiobutton -label $label -variable readingPaletteMode -value $mode -command applyReadingPalette
}
.transcriptActions.menu add cascade -label "Reading colors" -menu .transcriptActions.menu.reading
.transcriptActions.menu add separator
.transcriptActions.menu add command -label "Oldest" -command [list navigateTranscript oldest]
.transcriptActions.menu add command -label "Latest" -command [list navigateTranscript latest]
.transcriptActions.menu add separator
.transcriptActions.menu add command -label "Select transcript" -command selectTranscript
.transcriptActions.menu add command -label "Clear selection" -command clearTranscriptSelection
.transcriptActions.menu add command -label "Find selection" -command findSelectedTranscript
.transcriptActions.menu add command -label "Copy selection" -command [list copyTranscript selection]
.transcriptActions.menu add command -label "Copy transcript" -command [list copyTranscript all]
.transcriptActions.menu add separator
.transcriptActions.menu add command -label "Save selection..." -command [list saveTranscript selection]
.transcriptActions.menu add command -label "Save transcript..." -command saveTranscript
.transcriptActions.menu add command -label "Selection info" -command showTranscriptSelectionInfo
.transcriptActions.menu add command -label "Transcript info" -command showTranscriptInfo
.transcriptActions.menu add separator
.transcriptActions.menu add command -label "Bookmark reading position" -command [list editTranscriptBookmark add]
.transcriptActions.menu add command -label "Remove bookmark here" -command [list editTranscriptBookmark remove]
menu .transcriptActions.menu.bookmarks -tearoff 0 -postcommand rebuildTranscriptBookmarkMenu
.transcriptActions.menu add cascade -label "Go to bookmark" -menu .transcriptActions.menu.bookmarks
.transcriptActions.menu add command -label "Clear bookmarks" -command clearTranscriptBookmarks
# Append independent reading actions without changing existing items.
.transcriptActions.menu add separator
.transcriptActions.menu add command -label "Go to retained line..." -command openTranscriptLineChooser
.transcriptActions.menu add command -label "Select retained lines..." -command [list openTranscriptLineChooser range]
.transcriptActions.menu add command -label "Reading position" -command showTranscriptReadingPosition
.transcriptActions.menu add command -label "Conversation outline..." -command openTranscriptOutline
.transcriptActions.menu add command -label "Stage selection as prompt..." -command stageTranscriptSelection
.transcriptActions.menu add separator
.transcriptActions.menu add command -label "Toggle side preview (F5)" -command toggleContextPreview
.transcriptActions.menu add command -label "Pin selection in side preview" -command [list pinContextPreview selection]
.transcriptActions.menu add command -label "Open text file in side preview..." -command chooseContextFile
.transcriptActions.menu add command -label "Read-only workspace..." -command openWorkspaceChooser
.transcriptActions.menu add command -label "Refresh pinned file" -command refreshContextFile
.transcriptActions.menu add command -label "Pin latest completed response" -command [list selectResponsePreview response]
.transcriptActions.menu add command -label "Follow completed responses" -command [list selectResponsePreview follow-response]
.transcriptActions.menu add separator
.transcriptActions.menu add checkbutton -label "Compact reading layout (F6)" -variable compactLayout -command compactLayoutChanged
.transcriptActions.menu add command -label "Find transcript..." -command focusTranscriptSearch
.transcriptActions.menu add checkbutton -label "Wrap transcript" -variable wrapTranscript -command updateTranscriptWrap
.transcriptActions.menu add checkbutton -label "Follow new output" -variable followTranscript -command updateTranscriptFollow
# The dock is independent of transcript-tool density. Its page widget never
# acquires the native PRIMARY selection, and does not submit or edit content.
ttk::frame .contextPreview -padding 4
ttk::label .contextPreview.title -text "Context preview" -width 30
text .contextPreview.body -state disabled -width 26 -height 6 -wrap word \
    -font AgentTranscriptFont -exportselection 0 -yscrollcommand [list .contextPreview.scroll set]
ttk::scrollbar .contextPreview.scroll -orient vertical -command [list .contextPreview.body yview]
ttk::label .contextPreview.page -text "Nothing pinned"
ttk::button .contextPreview.previous -text Previous -command [list stepContextPreview -1]
ttk::button .contextPreview.next -text Next -command [list stepContextPreview 1]
ttk::button .contextPreview.clear -text Clear -command clearContextPreview
ttk::button .contextPreview.close -text Hide -command toggleContextPreview
ttk::button .contextPreview.open -text "Open file..." -command chooseContextFile
ttk::button .contextPreview.refresh -text Refresh -command refreshContextFile
grid .contextPreview.title -row 0 -column 0 -columnspan 2 -sticky w
grid .contextPreview.body -row 1 -column 0 -sticky nsew
grid .contextPreview.scroll -row 1 -column 1 -sticky ns
grid .contextPreview.page -row 2 -column 0 -columnspan 2 -sticky w
ttk::frame .contextPreview.controls
grid .contextPreview.previous -in .contextPreview.controls -row 0 -column 0 -sticky ew
grid .contextPreview.next -in .contextPreview.controls -row 0 -column 1 -sticky ew
grid .contextPreview.clear -in .contextPreview.controls -row 1 -column 0 -sticky ew
grid .contextPreview.close -in .contextPreview.controls -row 1 -column 1 -sticky ew
grid .contextPreview.open -in .contextPreview.controls -row 2 -column 0 -sticky ew
grid .contextPreview.refresh -in .contextPreview.controls -row 2 -column 1 -sticky ew
grid columnconfigure .contextPreview.controls {0 1} -weight 1
grid .contextPreview.controls -row 3 -column 0 -columnspan 2 -sticky ew
grid rowconfigure .contextPreview 1 -weight 1
grid columnconfigure .contextPreview 0 -weight 1
.contextPreview.previous state disabled
.contextPreview.next state disabled
.contextPreview.refresh state disabled
grid .contextPreview -row 0 -column 3 -rowspan 11 -sticky nsew
grid remove .contextPreview
grid .transcriptFeedback -row 10 -column 0 -sticky ew
grid .transcriptActions -row 10 -column 1 -sticky e
grid rowconfigure . 0 -weight 1
grid columnconfigure . 0 -weight 1
# Toggle without replacing the snapshot, page, or draft. Keep focus in
# the main window when hiding a previously focused dock widget.
proc toggleContextPreview {} {
    global contextPreviewVisible followTranscript
    set top [.log index @0,0]
    set contextPreviewVisible [expr {!$contextPreviewVisible}]
    if {$contextPreviewVisible} {
        grid .contextPreview
    } else {
        if {[string match .contextPreview.* [focus]]} {focus .prompt}
        grid remove .contextPreview
    }
    update idletasks
    if {![winfo exists .log]} {return}
    if {$followTranscript} {
        scrollFollowingTranscript
    } else {
        if {[package vcompare [package provide Tk] 8.6.5] >= 0} {.log sync}
        .log yview $top
    }
}
proc renderContextPreview {} {
    global contextPreviewPages contextPreviewIndex
    set count [llength $contextPreviewPages]
    set body .contextPreview.body
    $body configure -state normal
    $body delete 1.0 end
    if {$count} {$body insert 1.0 [lindex $contextPreviewPages $contextPreviewIndex]}
    $body configure -state disabled
    $body yview moveto 0
    set pageLabel [expr {$count ? "Page [expr {$contextPreviewIndex+1}] of $count" : "Nothing pinned"}]
    if {$::contextPreviewScope eq "file"} {
        if {[dict get $::contextPreviewFile bytes]==0} {set pageLabel "Empty file"}
        append pageLabel " | [dict get $::contextPreviewFile bytes] B"
    } elseif {$::contextPreviewScope eq "archive"} {
        if {$::contextPreviewArchiveBytes==0} {set pageLabel "Empty message"}
        append pageLabel " | $::contextPreviewArchiveBytes B"
    } elseif {$::contextPreviewScope in {response follow-response}} {
        if {!$count} {
            set pageLabel "Waiting for a completed response"
        } else {
            if {$::contextPreviewResponseBytes==0} {set pageLabel "Empty response"}
            append pageLabel " | $::contextPreviewResponseBytes B"
        }
    }
    .contextPreview.page configure -text $pageLabel
    .contextPreview.refresh state [expr {$::contextPreviewScope eq "file" ? "!disabled" : "disabled"}]
    .contextPreview.previous state [expr {$contextPreviewIndex>0 ? "!disabled" : "disabled"}]
    .contextPreview.next state [expr {$contextPreviewIndex+1<$count ? "!disabled" : "disabled"}]
}
proc stepContextPreview {delta} {
    global contextPreviewPages contextPreviewIndex
    set next [expr {$contextPreviewIndex+$delta}]
    if {$next<0 || $next>=[llength $contextPreviewPages]} {return 0}
    set contextPreviewIndex $next
    renderContextPreview
    return 1
}
proc clearContextPreview {} {
    set ::contextPreviewPages {}
    set ::contextPreviewIndex 0
    set ::contextPreviewScope {}
    set ::contextPreviewFile {}
    set ::contextPreviewResponseBytes 0
    set ::contextPreviewArchiveBytes 0
    incr ::contextPreviewRevision
    .contextPreview.title configure -text "Context preview"
    renderContextPreview
}
proc pinContextPreview {scope} {
    switch -- $scope {
        selection {set text [selectedTranscriptText]; set title "Transcript selection"}
        current {set text $::composerText; set title "Current draft"}
        parked {set text $::parkedPrompt; set title "Parked draft"}
        default {return 0}
    }
    lassign [::agent::contextPreviewPages $text] status pages
    if {$status ne "ready"} {
        .transcriptFeedback configure -text [expr {$status eq "empty" ? "$title is empty" : "$title exceeds the 1 MiB side preview limit"}]
        return 0
    }
    set ::contextPreviewPages $pages
    set ::contextPreviewIndex 0
    set ::contextPreviewScope $scope
    set ::contextPreviewFile {}
    set ::contextPreviewResponseBytes 0
    incr ::contextPreviewRevision
    .contextPreview.title configure -text "$title (pinned)"
    renderContextPreview
    if {!$::contextPreviewVisible} {toggleContextPreview}
    return 1
}
# File reading is explicit and read-only; a failed refresh or newly
# invalid file leaves the already displayed snapshot and page unchanged.
proc pinContextFile {path} {
    if {[catch {::agent::contextFileSnapshot $path} snapshot]} {
        .transcriptFeedback configure -text $snapshot
        return 0
    }
    lassign [::agent::contextPreviewPages [dict get $snapshot text]] status pages
    if {$status eq "empty"} {
        # An empty file is a valid snapshot, unlike an empty selection.
        set pages [list {}]
    } elseif {$status ne "ready"} {
        .transcriptFeedback configure -text "File exceeds the side preview limit"
        return 0
    }
    # Keep path/size only; the display pages already own the exact text.
    set ::contextPreviewFile [dict remove $snapshot text]
    set ::contextPreviewPages $pages
    set ::contextPreviewIndex 0
    set ::contextPreviewScope file
    set ::contextPreviewResponseBytes 0
    incr ::contextPreviewRevision
    .contextPreview.title configure -text "File: [file tail [dict get $snapshot path]]"
    renderContextPreview
    .transcriptFeedback configure -text "File pinned (read-only)"
    if {!$::contextPreviewVisible} {toggleContextPreview}
    return 1
}
proc chooseContextFile {} {
    set revision $::contextPreviewRevision
    set path [tk_getOpenFile -parent . -title "Preview UTF-8 text file" \
        -filetypes {{{Text files} {.txt .md}} {{All files} {*}}}]
    if {$path eq {} || ![winfo exists .contextPreview.body]} {return 0}
    # A modal chooser may run nested events. Do not overwrite another
    # context that was pinned or cleared while it was open.
    if {$revision != $::contextPreviewRevision} {return 0}
    return [pinContextFile $path]
}
# Explicit modeless workspace view: selecting a directory only prepares
# its field. The List/Preview buttons are the sole native read actions.
proc openWorkspaceChooser {} {
    if {[winfo exists .workspaceChooser]} {raise .workspaceChooser; return}
    if {![info exists ::workspaceRootInput]} {set ::workspaceRootInput {}}
    if {![info exists ::workspaceRelativeInput]} {set ::workspaceRelativeInput {}}
    if {![info exists ::workspaceSearchInput]} {set ::workspaceSearchInput {}}
    if {![info exists ::workspaceRowInput]} {set ::workspaceRowInput {}}
    toplevel .workspaceChooser
    wm title .workspaceChooser "Read-only workspace"
    wm transient .workspaceChooser .
    ttk::label .workspaceChooser.rootLabel -text "Absolute workspace root"
    ttk::entry .workspaceChooser.root -textvariable workspaceRootInput -exportselection 0 -width 42
    ttk::button .workspaceChooser.choose -text "Choose directory..." -command chooseWorkspaceDirectory
    ttk::label .workspaceChooser.relativeLabel -text "Relative path (empty for root listing)"
    ttk::entry .workspaceChooser.relative -textvariable workspaceRelativeInput -exportselection 0 -width 42
    ttk::button .workspaceChooser.list -text "List directory" -command [list applyWorkspaceChooser list]
    ttk::button .workspaceChooser.preview -text "Preview file" -command [list applyWorkspaceChooser preview]
    ttk::label .workspaceChooser.searchLabel -text "Find literal in pinned view (no reread)"
    ttk::entry .workspaceChooser.search -textvariable workspaceSearchInput -exportselection 0 -width 42
    ttk::button .workspaceChooser.find -text Find -command [list navigateWorkspaceChooser find]
    ttk::button .workspaceChooser.findNext -text "Find next" -command [list navigateWorkspaceChooser find-next]
    ttk::label .workspaceChooser.rowLabel -text "Go to displayed row"
    ttk::entry .workspaceChooser.row -textvariable workspaceRowInput -exportselection 0 -width 10
    ttk::button .workspaceChooser.go -text Go -command [list navigateWorkspaceChooser goto]
    ttk::label .workspaceChooser.status -text "Explicit read-only view; file contents are never sent." -wraplength 360
    ttk::button .workspaceChooser.close -text Close -command {destroy .workspaceChooser}
    foreach {child row column span} {
        rootLabel 0 0 2 root 1 0 2 choose 2 0 2
        relativeLabel 3 0 2 relative 4 0 2 list 5 0 1 preview 5 1 1
        searchLabel 6 0 2 search 7 0 2 find 8 0 1 findNext 8 1 1
        rowLabel 9 0 2 row 10 0 1 go 10 1 1 status 11 0 2 close 12 0 2
    } {
        grid .workspaceChooser.$child -row $row -column $column -columnspan $span -sticky ew -padx 8 -pady 3
    }
    grid columnconfigure .workspaceChooser {0 1} -weight 1
    bind .workspaceChooser.search <Return> {navigateWorkspaceChooser find; break}
    bind .workspaceChooser.row <Return> {navigateWorkspaceChooser goto; break}
    bind .workspaceChooser <Escape> {destroy .workspaceChooser; break}
    focus .workspaceChooser.root
}
proc chooseWorkspaceDirectory {} {
    set path [tk_chooseDirectory -parent .workspaceChooser -title "Select read-only workspace root" -mustexist 1]
    if {$path ne {} && [winfo exists .workspaceChooser]} {set ::workspaceRootInput $path}
}
proc applyWorkspaceChooser {operation} {
    if {![winfo exists .workspaceChooser]} {return 0}
    if {[catch {::agent::workspaceSnapshot $::exe $operation $::workspaceRootInput $::workspaceRelativeInput} snapshot]} {
        .workspaceChooser.status configure -text $snapshot
        return 0
    }
    lassign [::agent::contextPreviewPages [dict get $snapshot text]] status pages
    if {$status eq "over"} {.workspaceChooser.status configure -text "Workspace display exceeds 1 MiB"; return 0}
    if {$status eq "empty"} {set pages [list {}]}
    set ::contextPreviewPages $pages
    set ::contextPreviewIndex 0
    set ::contextPreviewScope workspace
    set ::workspaceSearchQuery {}; set ::workspaceSearchHit {}
    set ::contextPreviewFile {}
    set ::contextPreviewResponseBytes 0
    set ::contextPreviewArchiveBytes 0
    incr ::contextPreviewRevision
    .contextPreview.title configure -text [dict get $snapshot title]
    renderContextPreview
    .workspaceChooser.status configure -text [expr {[dict get $snapshot limited] ?
        "Read-only listing limited to 256 entries" : "Workspace view pinned (read-only)"}]
    if {!$::contextPreviewVisible} {toggleContextPreview}
    return 1
}
# A workspace navigation operation consumes only the already pinned pages.
# It never reopens the root or file and never changes the transcript selection.
proc navigateWorkspaceChooser {action} {
    if {![winfo exists .workspaceChooser]} {return 0}
    if {$::contextPreviewScope ne "workspace"} {
        .workspaceChooser.status configure -text "Pin a workspace view first"
        return 0
    }
    set text [join $::contextPreviewPages {}]
    if {$action eq "goto"} {
        set rc [catch {::agent::workspaceGoto $text $::workspaceRowInput} location]
    } else {
        set query $::workspaceSearchInput; set start 0
        if {$action eq "find-next"} {
            if {$::workspaceSearchHit eq {}} {
                .workspaceChooser.status configure -text "Find a literal first"
                return 0
            }
            set query $::workspaceSearchQuery
            set start [expr {[dict get $::workspaceSearchHit index]+[string length $query]}]
        }
        set rc [catch {::agent::workspaceFind $text $query $start} location]
    }
    if {$rc || $location eq {}} {
        .workspaceChooser.status configure -text [expr {$rc ? $location : "No further match in workspace snapshot"}]
        return 0
    }
    lassign [::agent::workspacePageAt $::contextPreviewPages [dict get $location index]] page offset
    if {$action ne "goto"} {
        set ::workspaceSearchQuery $query; set ::workspaceSearchHit $location
    }
    set ::contextPreviewIndex $page
    renderContextPreview
    # Show the start in the bounded page; a match spanning two display
    # pages remains available through the normal Previous/Next controls.
    .contextPreview.body see "1.0 + $offset chars"
    .workspaceChooser.status configure -text "Workspace row [expr {[dict get $location row]+1}] | page [expr {$page+1}]"
    if {!$::contextPreviewVisible} {toggleContextPreview}
    return 1
}
proc refreshContextFile {} {
    if {$::contextPreviewScope ne "file"} {return 0}
    return [pinContextFile [dict get $::contextPreviewFile path]]
}
# Latest completed response is a bounded local snapshot. Pinned pages
# keep their own Tcl value when a new response completes; only explicit
# Follow mode replaces the dock, without changing its visibility or focus.
proc displayResponsePreview {scope snapshot} {
    set ::contextPreviewScope $scope
    set ::contextPreviewFile {}
    set ::contextPreviewIndex 0
    set ::contextPreviewPages {}
    set ::contextPreviewResponseBytes 0
    if {$snapshot ne {}} {
        set ::contextPreviewPages [dict get $snapshot pages]
        set ::contextPreviewResponseBytes [dict get $snapshot bytes]
    }
    incr ::contextPreviewRevision
    .contextPreview.title configure -text [expr {$scope eq "response" ? "Response (pinned)" : "Completed responses (follow)"}]
    renderContextPreview
}
proc selectResponsePreview {scope} {
    if {$scope ni {response follow-response}} {return 0}
    if {$scope eq "response" && $::latestResponseSnapshot eq {}} {
        .transcriptFeedback configure -text "No completed response available"
        return 0
    }
    displayResponsePreview $scope $::latestResponseSnapshot
    if {!$::contextPreviewVisible} {toggleContextPreview}
    return 1
}
proc observeCompletedResponse {text} {
    set snapshot [::agent::completedResponsePreview $text]
    if {$snapshot eq {}} {return}
    set ::latestResponseSnapshot $snapshot
    if {$::contextPreviewScope eq "follow-response"} {
        displayResponsePreview follow-response $snapshot
    }
}
# F6 compacts the reading/search chrome independently of the F5 dock
# and F8 optional tools. Re-grid existing widgets: no text, selection,
# unread counter, font, or user preference is reconstructed.
proc updateCompactReadingLayout {} {
    global compactLayout compactSearchShown showTranscriptTools followTranscript
    set plan [::agent::readingLayoutPlan $compactLayout $compactSearchShown $showTranscriptTools]
    set top [.log index @0,0]
    set focused [focus]
    set returnFocus {}
    if {[dict get $plan compactStatus]} {
        if {$focused in {.wrap .follow}} {set returnFocus .log}
        grid remove .reading
        grid .compactStatus
        grid .status -in .compactStatus -row 0 -column 0 -sticky w
        grid .latest -in .compactStatus -row 0 -column 1 -sticky e
        grid configure .search.query -columnspan 3
        grid .search.hide
    } else {
        if {$focused eq ".search.hide"} {set returnFocus .search.query}
        grid remove .compactStatus
        grid .status -in . -row 3 -column 0 -sticky w
        grid .latest -in .reading -row 0 -column 2 -sticky e
        grid .reading
        grid remove .search.hide
        grid configure .search.query -columnspan 4
    }
    if {[dict get $plan search]} {
        grid .search
    } else {
        if {[string match .search.* $focused]} {set returnFocus .log}
        grid remove .search
    }
    # Moving the still-visible Latest button between its grid containers
    # should never strand keyboard focus on an unmapped widget.
    if {$focused eq ".latest"} {set returnFocus .latest}
    update idletasks
    if {![winfo exists .log]} {return}
    if {$returnFocus ne {}} {focus $returnFocus}
    if {$followTranscript} {
        scrollFollowingTranscript
    } else {
        if {[package vcompare [package provide Tk] 8.6.5] >= 0} {.log sync}
        .log yview $top
    }
}
proc compactLayoutChanged {} {
    set ::compactSearchShown 0
    updateCompactReadingLayout
}
proc toggleCompactReadingLayout {} {
    set ::compactLayout [expr {!$::compactLayout}]
    compactLayoutChanged
}
proc showCompactSearch {} {
    if {$::compactLayout && !$::compactSearchShown} {
        set ::compactSearchShown 1
        updateCompactReadingLayout
    }
}
proc hideCompactSearch {} {
    if {$::compactLayout && $::compactSearchShown} {
        set ::compactSearchShown 0
        updateCompactReadingLayout
    }
}
# Leave the composer, search, scrollbars, retention and follow available
# when the optional export/navigation/font controls are collapsed. Grid
# remembers each panel's layout without destroying widget state.
proc updateTranscriptTools {} {
    global showTranscriptTools followTranscript compactLayout compactSearchShown
    set plan [::agent::readingLayoutPlan $compactLayout $compactSearchShown $showTranscriptTools]
    set focused [focus]
    set top [.log index @0,0]
    foreach panel {.export .nav .fontbar} {
        if {[dict get $plan tools]} {
            grid $panel
        } else {
            if {$focused eq $panel || [string first "${panel}." $focused] == 0} {
                focus .log
            }
            grid remove $panel
        }
    }
    update idletasks
    if {![winfo exists .log]} return
    if {$followTranscript} {
        scrollFollowingTranscript
    } else {
        # Keep the retained line being read at the top when the text
        # widget gains or loses space (Tk clamps near the bottom).
        if {[package vcompare [package provide Tk] 8.6.5] >= 0} {.log sync}
        .log yview $top
    }
}
proc toggleTranscriptTools {} {
    set ::showTranscriptTools [expr {!$::showTranscriptTools}]
    updateTranscriptTools
}
# A manual vertical reading action pauses automatic scrolling. Keep
# direct widget calls (used by rendering and explicit navigation) separate
# from the user-facing scrollbar command.
proc pauseTranscriptFollow {} {
    set ::followTranscript 0
}
proc scrollTranscript {args} {
    pauseTranscriptFollow
    .log yview {*}$args
}
# Explicit navigation also synchronizes the Follow new output preference.
proc navigateTranscript {destination} {
    global followTranscript
    switch -- $destination {
        oldest {
            set followTranscript 0
            .log yview moveto 0.0
        }
        latest {
            set followTranscript 1
            scrollFollowingTranscript
        }
    }
}
proc retainedTranscriptLines {} {
    return [::agent::transcriptLineCount [.log get 1.0 end-1c]]
}
proc currentTranscriptBookmarkLine {} {
    set total [retainedTranscriptLines]
    return [expr {min($total, [lindex [split [.log index @0,0] .] 0])}]
}
proc transcriptLineSnapshot {} {
    return [list $::transcriptEpoch $::discardedTranscriptLines [retainedTranscriptLines]]
}
proc showTranscriptReadingPosition {} {
    set total [retainedTranscriptLines]
    if {!$total} {
        .transcriptFeedback configure -text "No retained transcript"
    } else {
        .transcriptFeedback configure -text "Reading line [currentTranscriptBookmarkLine] of $total; older lines discarded: $::discardedTranscriptLines"
    }
}
proc refreshTranscriptLineChooser {} {
    if {![winfo exists .gotoTranscript]} {return}
    set ::transcriptLineSnapshot [transcriptLineSnapshot]
    if {$::transcriptLineMode eq "range"} {
        set ::transcriptRangeCaptured [.log get 1.0 end-1c]
    }
    set total [lindex $::transcriptLineSnapshot 2]
    set ::transcriptLineInput [expr {$total ? [currentTranscriptBookmarkLine] : ""}]
    set ::transcriptLastLineInput $::transcriptLineInput
    .gotoTranscript.range configure -text [expr {$total ? "Captured retained lines 1\u2013$total" : "No retained lines; refresh after output arrives"}]
    .gotoTranscript.status configure -text ""
}
proc openTranscriptLineChooser {{mode goto}} {
    if {$mode ni {goto range}} {error "Unknown transcript line chooser mode"}
    if {[winfo exists .gotoTranscript]} {destroy .gotoTranscript}
    set ::transcriptLineMode $mode
    set ::transcriptRangeCaptured ""
    toplevel .gotoTranscript
    wm title .gotoTranscript [expr {$mode eq "range" ? "Select retained transcript lines" : "Go to retained transcript line"}]
    wm transient .gotoTranscript .
    ttk::label .gotoTranscript.range -text ""
    ttk::entry .gotoTranscript.line -textvariable transcriptLineInput -exportselection 0
    ttk::label .gotoTranscript.status -text "" -wraplength 340
    ttk::button .gotoTranscript.go -text [expr {$mode eq "range" ? "Select" : "Go"}] -command applyTranscriptLineChooser
    ttk::button .gotoTranscript.refresh -text Refresh -command refreshTranscriptLineChooser
    ttk::button .gotoTranscript.cancel -text Cancel -command {destroy .gotoTranscript}
    set children {range line status go refresh cancel}
    if {$mode eq "range"} {
        ttk::label .gotoTranscript.firstLabel -text "First retained line"
        ttk::label .gotoTranscript.lastLabel -text "Last retained line (inclusive)"
        ttk::entry .gotoTranscript.last -textvariable transcriptLastLineInput -exportselection 0
        set children {range firstLabel line lastLabel last status go refresh cancel}
        bind .gotoTranscript.last <Return> {applyTranscriptLineChooser; break}
    }
    foreach child $children {
        pack .gotoTranscript.$child -fill x -padx 8 -pady 3
    }
    # Release the bounded snapshot when the modeless chooser is closed.
    bind .gotoTranscript <Destroy> {if {[string equal %W .gotoTranscript]} {set ::transcriptRangeCaptured ""}}
    bind .gotoTranscript.line <Return> {applyTranscriptLineChooser; break}
    bind .gotoTranscript <Escape> {destroy .gotoTranscript; break}
    refreshTranscriptLineChooser
    .gotoTranscript.line selection range 0 end
    focus .gotoTranscript.line
}
proc applyTranscriptLineChooser {} {
    if {![winfo exists .gotoTranscript]} {return 0}
    if {$::transcriptLineMode eq "range"} {
        if {[catch {::agent::transcriptSnapshotRange $::transcriptLineInput $::transcriptLastLineInput \
            $::transcriptLineSnapshot [transcriptLineSnapshot] $::transcriptRangeCaptured [.log get 1.0 end-1c]} range]} {
            .gotoTranscript.status configure -text $range
            return 0
        }
        lassign $range first last
        set end [expr {$last+1}].0
        if {[.log compare $end > end-1c]} {set end end-1c}
        clearTranscriptSelection
        .log tag add sel $first.0 $end
        pauseTranscriptFollow
        .log see $first.0
        .transcriptFeedback configure -text "Selected retained lines $first-$last"
        destroy .gotoTranscript
        return 1
    }
    if {[catch {::agent::transcriptSnapshotLine $::transcriptLineInput $::transcriptLineSnapshot [transcriptLineSnapshot]} line]} {
        .gotoTranscript.status configure -text $line
        return 0
    }
    pauseTranscriptFollow
    .log yview $line.0
    .transcriptFeedback configure -text "Moved to retained line $line"
    destroy .gotoTranscript
    return 1
}
proc closeTranscriptOutline {} {
    set ::transcriptOutlineRows {}
    if {[winfo exists .outline]} {destroy .outline}
}
proc refreshTranscriptOutline {} {
    if {![winfo exists .outline]} {return}
    lassign [::agent::transcriptOutlineRows $::transcriptSections $::transcriptEpoch \
        $::discardedTranscriptLines [retainedTranscriptLines] $::transcriptOutlineFilter] ::transcriptOutlineRows total
    .outline.rows delete 0 end
    foreach row $::transcriptOutlineRows {
        lassign $row epoch role start end first last partial
        set label "$role: line $first"
        if {$first != $last} {append label "\u2013$last"}
        if {$partial} {append label " (partly discarded)"}
        .outline.rows insert end $label
    }
    if {!$total} {
        .outline.status configure -text "No retained sections"
    } else {
        .outline.status configure -text "Showing [llength $::transcriptOutlineRows] of $total retained sections (newest, in order)"
    }
}
proc applyTranscriptOutline {} {
    if {![winfo exists .outline]} {return 0}
    set sel [.outline.rows curselection]
    if {$sel eq {}} {
        .outline.status configure -text "Select an outline entry"
        return 0
    }
    set row [lindex $::transcriptOutlineRows [lindex $sel 0]]
    if {[catch {::agent::transcriptOutlineTarget $row $::transcriptSections $::transcriptEpoch \
        $::discardedTranscriptLines [retainedTranscriptLines]} target]} {
        .outline.status configure -text $target
        return 0
    }
    lassign $target line partial
    pauseTranscriptFollow
    .log yview $line.0
    set message "Moved to outline line $line"
    if {$partial} {append message " (first retained line of partly discarded section)"}
    .outline.status configure -text $message
    .transcriptFeedback configure -text $message
    return 1
}
proc openTranscriptOutline {} {
    closeTranscriptOutline
    set ::transcriptOutlineFilter All
    toplevel .outline
    wm title .outline "Conversation outline"
    wm transient .outline .
    wm protocol .outline WM_DELETE_WINDOW closeTranscriptOutline
    ttk::label .outline.label -text "Show"
    ttk::combobox .outline.filter -values {All Prompt Response} -state readonly \
        -textvariable transcriptOutlineFilter
    listbox .outline.rows -height 12 -width 42 -exportselection 0 -yscrollcommand [list .outline.scroll set]
    ttk::scrollbar .outline.scroll -orient vertical -command [list .outline.rows yview]
    ttk::label .outline.status -text "" -wraplength 360
    ttk::button .outline.go -text Go -command applyTranscriptOutline
    ttk::button .outline.refresh -text Refresh -command refreshTranscriptOutline
    ttk::button .outline.close -text Close -command closeTranscriptOutline
    grid .outline.label -row 0 -column 0 -sticky w
    grid .outline.filter -row 0 -column 1 -columnspan 2 -sticky ew
    grid .outline.rows -row 1 -column 0 -columnspan 3 -sticky nsew
    grid .outline.scroll -row 1 -column 3 -sticky ns
    grid .outline.status -row 2 -column 0 -columnspan 4 -sticky ew
    grid .outline.go -row 3 -column 0 -sticky ew
    grid .outline.refresh -row 3 -column 1 -sticky ew
    grid .outline.close -row 3 -column 2 -sticky ew
    grid rowconfigure .outline 1 -weight 1
    grid columnconfigure .outline 1 -weight 1
    bind .outline.filter <<ComboboxSelected>> {refreshTranscriptOutline}
    bind .outline.rows <Double-Button-1> {applyTranscriptOutline; break}
    bind .outline.rows <Return> {applyTranscriptOutline; break}
    bind .outline <Escape> {closeTranscriptOutline; break}
    refreshTranscriptOutline
    focus .outline.rows
}
proc editTranscriptBookmark {action} {
    global transcriptBookmarks discardedTranscriptLines
    lassign [::agent::transcriptBookmarkEdit $transcriptBookmarks $discardedTranscriptLines \
        [retainedTranscriptLines] [currentTranscriptBookmarkLine] $action] transcriptBookmarks result
    switch -- $result {
        added {set message "Reading position bookmarked"}
        exists {set message "Reading position already bookmarked"}
        full {set message "Bookmark limit reached (32)"}
        removed {set message "Bookmark removed"}
        missing {set message "No bookmark here"}
        empty {set message "No retained transcript line"}
    }
    .transcriptFeedback configure -text $message
}
proc rebuildTranscriptBookmarkMenu {} {
    global transcriptBookmarks discardedTranscriptLines
    set total [retainedTranscriptLines]
    set transcriptBookmarks [::agent::transcriptBookmarkPositions $transcriptBookmarks $discardedTranscriptLines $total]
    set menu .transcriptActions.menu.bookmarks
    $menu delete 0 end
    if {![llength $transcriptBookmarks]} {
        $menu add command -label "No retained bookmarks" -state disabled
        return
    }
    foreach anchor $transcriptBookmarks {
        set line [expr {$anchor - $discardedTranscriptLines}]
        $menu add command -label "Line $line" -command [list gotoTranscriptBookmark $anchor]
    }
}
proc gotoTranscriptBookmark {anchor} {
    global transcriptBookmarks discardedTranscriptLines
    set line [::agent::transcriptBookmarkLine $transcriptBookmarks $discardedTranscriptLines [retainedTranscriptLines] $anchor]
    if {!$line} {
        .transcriptFeedback configure -text "Bookmark no longer retained"
        return
    }
    pauseTranscriptFollow
    .log yview $line.0
    .transcriptFeedback configure -text "Moved to bookmark: line $line"
}
proc clearTranscriptBookmarks {} {
    set ::transcriptBookmarks {}
    .transcriptFeedback configure -text "Bookmarks cleared"
}
proc clearTranscriptSelection {} {
    .log tag remove sel 1.0 end
    .transcriptFeedback configure -text ""
}
proc selectTranscript {} {
    clearTranscriptSelection
    if {[.log compare 1.0 < end-1c]} {.log tag add sel 1.0 end-1c}
}
proc selectedTranscriptText {} {
    set text ""
    # Even a Tk-native selection that includes end must exclude the
    # widget's implicit LF, just like exporting the whole transcript.
    foreach {first last} [.log tag ranges sel] {
        if {[.log compare $last > end-1c]} {set last end-1c}
        if {[.log compare $first < $last]} {append text [.log get $first $last]}
    }
    return $text
}
# Copy only the retained visible transcript, and only on explicit request.
# Empty text must not replace the user's clipboard contents.
proc copyTranscript {scope} {
    switch -- $scope {
        selection {
            set text [selectedTranscriptText]
            set empty "No transcript selection"
            set success "Selection copied"
        }
        all {
            set text [.log get 1.0 end-1c]
            set empty "No transcript text"
            set success "Transcript copied"
        }
        default {error "Unknown transcript copy scope"}
    }
    if {$text eq ""} {
        .transcriptFeedback configure -text $empty
        return
    }
    if {[catch {
        clipboard clear -displayof .log
        clipboard append -displayof .log -- $text
    }]} {
        .transcriptFeedback configure -text "Unable to copy transcript"
        return
    }
    .transcriptFeedback configure -text $success
}
# Explicitly stage only the selected retained text. The user must review
# and separately press Send; an existing prompt/editor is never replaced.
proc stageTranscriptSelection {} {
    if {$::channel ne "" || [winfo exists .draftEditor]} {
        .transcriptFeedback configure -text "Finish the active request or close the draft editor first"
        return 0
    }
    set before [promptSnapshot]
    lassign [::agent::transcriptDraftPlan [selectedTranscriptText] [lindex $before 0]] state text
    switch -- $state {
        occupied {.transcriptFeedback configure -text "Current prompt occupied; park or clear it first"; return 0}
        empty {.transcriptFeedback configure -text "No transcript selection"; return 0}
        ready {}
        default {.transcriptFeedback configure -text "Invalid or oversized transcript selection"; return 0}
    }
    # The native entry may not preserve some multiline representations.
    # Roll back rather than silently changing the selected excerpt.
    if {[catch {showPromptSnapshot [list $text end {} {}]}] || $::composerText ne $text} {
        showPromptSnapshot $before
        .transcriptFeedback configure -text "Composer cannot preserve this selection"
        return 0
    }
    .transcriptFeedback configure -text "Selection staged locally; review before Send"
    return 1
}
proc showTranscriptSelectionInfo {} {
    .transcriptFeedback configure -text [::agent::transcriptSelectionSummary [selectedTranscriptText]]
}
proc findSelectedTranscript {} {
    global transcriptQuery
    set query [::agent::transcriptSelectionQuery [selectedTranscriptText]]
    if {$query eq ""} {
        .transcriptFeedback configure -text "Select text on one transcript line"
        return
    }
    set transcriptQuery $query
    .transcriptFeedback configure -text ""
    findTranscript
}
proc zoomTranscript {action} {
    global transcriptBaseSize
    set current [font configure AgentTranscriptFont -size]
    font configure AgentTranscriptFont -size [::agent::transcriptFontSize $current $transcriptBaseSize $action]
    # A named font change may alter the text widget's requested geometry.
    # Let Tk finish that relayout first; text sync alone does not settle
    # a subsequent geometry change (especially when shrinking the font).
    # Do not reposition a paused transcript.
    if {$::followTranscript} {
        update idletasks
        if {[winfo exists .log]} {scrollFollowingTranscript}
    }
}
proc updateTranscriptWrap {} {
    global wrapTranscript
    if {$wrapTranscript} {
        .log configure -wrap word
        .log xview moveto 0
        grid remove .hscroll
    } else {
        .log configure -wrap none
        grid .hscroll
    }
    # Wrapping and scrollbar geometry both change the visible pixel height.
    # Preserve the latest view when following, without jumping a paused view.
    if {$::followTranscript} {
        update idletasks
        if {[winfo exists .log]} {scrollFollowingTranscript}
    }
}
# Count display updates, not unread requests, tokens or lines. Retention
# can discard text independently, and empty appends do not count.
proc updatePendingTranscriptUpdates {} {
    global pendingTranscriptUpdates
    if {$pendingTranscriptUpdates > 0} {
        .latest configure -text "Latest ($pendingTranscriptUpdates [expr {$pendingTranscriptUpdates == 1 ? {update} : {updates}}])"
    } else {
        .latest configure -text Latest
    }
}
proc resetPendingTranscriptUpdates {} {
    set ::pendingTranscriptUpdates 0
    updatePendingTranscriptUpdates
}
# Tk text line heights are calculated asynchronously; yview can otherwise
# use stale pixel fractions even after update idletasks (Tk TIP 438).
proc scrollFollowingTranscript {} {
    global followTranscript
    if {!$followTranscript} return
    resetPendingTranscriptUpdates
    if {[package vcompare [package provide Tk] 8.6.5] >= 0} {
        .log sync
    }
    .log yview moveto 1.0
}
proc updateTranscriptFollow {} {
    scrollFollowingTranscript
}
# The optional all-match view describes a snapshot of the retained text.
# It is independent of the current directional match and native selection.
proc clearTranscriptMarks {} {
    .log tag remove allMatches 1.0 end
    .search.summary configure -text ""
}
proc highlightTranscriptMatches {} {
    global matchTranscriptCase
    clearTranscriptMarks
    set query [.search.query get]
    if {$query eq ""} return
    if {[catch {
        lassign [::agent::transcriptMatchRanges .log $query $matchTranscriptCase 500] ranges more
    }]} {
        .search.summary configure -text "Unable to enumerate matches"
        return
    }
    foreach {first last} $ranges {
        .log tag add allMatches $first $last
    }
    set n [expr {[llength $ranges] / 2}]
    if {$more} {
        .search.summary configure -text "First $n matches marked"
    } else {
        .search.summary configure -text "$n matches marked"
    }
}
# Editing the query invalidates its old highlight and result immediately.
proc resetTranscriptSearch {} {
    global lastTranscriptQuery
    set lastTranscriptQuery ""
    clearTranscriptMarks
    .log tag remove searchMatch 1.0 end
    .search.result configure -text ""
}
proc transcriptQueryChanged {args} {
    global transcriptQuery lastTranscriptQuery
    clearTranscriptMarks
    if {$transcriptQuery ne $lastTranscriptQuery} {resetTranscriptSearch}
}
proc focusTranscriptSearch {} {
    showCompactSearch
    focus .search.query
    .search.query selection range 0 end
    .search.query icursor end
}
proc findTranscript {{direction next}} {
    showCompactSearch
    global lastTranscriptQuery matchTranscriptCase
    set query [.search.query get]
    set ranges [.log tag ranges searchMatch]
    lassign [::agent::transcriptSearchPlan $direction $query $lastTranscriptQuery $ranges $matchTranscriptCase] options start
    .log tag remove searchMatch 1.0 end
    set lastTranscriptQuery $query
    if {$query eq ""} {
        .search.result configure -text ""
        return
    }
    # Tk searches wrap by default without a stop index. Its count need not
    # use the same units as text index arithmetic for supplementary text.
    set match [.log search {*}$options -count chars -- $query $start]
    if {$match eq ""} {
        .search.result configure -text "Not found"
        return
    }
    set end [::agent::transcriptMatchEnd .log $match $chars $query $matchTranscriptCase]
    if {$end eq ""} {
        .search.result configure -text "Not found"
        return
    }
    .log tag add searchMatch $match $end
    # Reading an explicit match should not be interrupted by new output.
    pauseTranscriptFollow
    .log see $match
    .search.result configure -text "Found"
}
proc showTranscriptInfo {} {
    .transcriptFeedback configure -text [::agent::transcriptSummary [.log get 1.0 end-1c]]
}
proc saveTranscript {{scope all}} {
    switch -- $scope {
        selection {
            # Snapshot exactly what was selected before the modal chooser.
            # New output or a changed selection cannot widen the export.
            set text [selectedTranscriptText]
            if {$text eq ""} {
                .transcriptFeedback configure -text "No transcript selection"
                return
            }
            set title "Save selection"
            set success "Selection saved"
        }
        all {
            set title "Save transcript"
            set success "Transcript saved"
        }
        default {error "Unknown transcript export scope"}
    }
    set path [tk_getSaveFile -parent . -title $title \
        -defaultextension .txt -filetypes {{{Text files} {.txt}} {{All files} {*}}}]
    if {$path eq ""} return
    # Retain the existing full-transcript behavior after the chooser.
    if {$scope eq "all"} {set text [.log get 1.0 end-1c]}
    if {[catch {::agent::writeTranscript $path $text}]} {
        .transcriptFeedback configure -text "Unable to save transcript"
        return
    }
    .transcriptFeedback configure -text $success
}
proc clearTranscript {} {
    global channel discardedTranscriptLines transcriptBookmarks
    if {$channel ne ""} return
    set ::latestResponseSnapshot {}
    if {$::contextPreviewScope in {selection response follow-response archive}} {clearContextPreview}
    .log configure -state normal
    .log delete 1.0 end
    .log configure -state disabled
    resetTranscriptSearch
    .transcriptFeedback configure -text ""
    set discardedTranscriptLines 0
    incr ::transcriptEpoch
    set transcriptBookmarks {}
    set ::transcriptSections {}
    .retention configure -text ""
    resetPendingTranscriptUpdates
}
# Retention only changes the visible transcript, not the current request.
proc trimTranscriptBefore {cutoff} {
    global discardedTranscriptLines transcriptBookmarks
    # The widget has an implicit final LF that is not retained user text.
    if {[.log compare $cutoff > end-1c]} {set cutoff end-1c}
    set removed [::agent::transcriptLineCount [.log get 1.0 $cutoff]]
    if {!$removed} return
    clearTranscriptMarks
    set ranges [.log tag ranges searchMatch]
    if {[llength $ranges] == 2 && [.log compare [lindex $ranges 0] < $cutoff]} {
        resetTranscriptSearch
    }
    .log configure -state normal
    .log delete 1.0 $cutoff
    .log configure -state disabled
    incr discardedTranscriptLines $removed
    set transcriptBookmarks [::agent::transcriptBookmarkPositions $transcriptBookmarks $discardedTranscriptLines [retainedTranscriptLines]]
    set ::transcriptSections [::agent::transcriptOutlineRetained $::transcriptSections $discardedTranscriptLines [retainedTranscriptLines]]
    .retention configure -text [::agent::transcriptRetentionNotice $discardedTranscriptLines]
}
proc logText {s {role {}}} {
    global transcriptByteLimit
    set sectionStart [lindex [split [.log index end-1c] .] 0]
    .log configure -state normal
    .log insert end $s
    .log configure -state disabled
    # Only actual nonempty, terminated display events record a section.
    if {$role in {Prompt Response} && $s ne "" && [string index $s end] eq "\n"} {
        set sectionEnd [retainedTranscriptLines]
        if {$sectionEnd >= $sectionStart} {
            lappend ::transcriptSections [list $role [expr {$::discardedTranscriptLines+$sectionStart}] \
                [expr {$::discardedTranscriptLines+$sectionEnd}]]
        }
    }
    # Bound retained text independently of the size of individual responses.
    if {[lindex [split [.log index end] .] 0] > 2000} {
        trimTranscriptBefore [.log index end-2000lines]
    }
    set drop [::agent::transcriptLinesToTrim [.log get 1.0 end-1c] $transcriptByteLimit]
    if {$drop > 0} {
        trimTranscriptBefore [.log index "1.0 + $drop lines"]
    }
    if {$s ne ""} {
        if {!$::followTranscript} {
            incr ::pendingTranscriptUpdates
            updatePendingTranscriptUpdates
        }
        clearTranscriptMarks
        .transcriptFeedback configure -text ""
        # A previous miss may have become a match after new output arrives.
        if {[.search.result cget -text] eq "Not found"} {resetTranscriptSearch}
    }
    scrollFollowingTranscript
}
# Explicit session-only prompt parking: never sends, saves to disk,
# or silently replaces a pending draft. Preserve native cursor/selection.
# The full draft is independent of the bounded native Entry layout.
# Normal drafts still edit the ordinary Entry in one piece. Large drafts
# use editable native pages; no content is truncated, normalized or sent
# by page navigation.
proc composerStore {text} {
    set saved $::composerModelWriting
    set ::composerModelWriting 1
    try {
        if {$::composerText ne $text} {set ::composerText $text}
    } finally {set ::composerModelWriting $saved}
}
proc updateComposerPageControls {} {
    if {[::agent::composerInlineFits $::composerText]} {
        if {[winfo manager .composer.pages] ne ""} {grid remove .composer.pages}
        return
    }
    set n [string length $::composerText]
    set stop [expr {$::composerPageStart+$::composerPageLength}]
    .composer.pages.position configure -text "Large draft: viewing [expr {$::composerPageStart+1}]-$stop of $n positions; full prompt retained"
    .composer.pages.previous configure -state [expr {$::composerPageStart > 0 ? "normal" : "disabled"}]
    .composer.pages.next configure -state [expr {$stop < $n ? "normal" : "disabled"}]
    if {[winfo manager .composer.pages] eq ""} {grid .composer.pages}
}
proc renderComposerPage {start cursor first last} {
    lassign [::agent::composerPageSpan $::composerText $start] start stop
    set ::composerPageStart $start
    set ::composerPageLength [expr {$stop-$start}]
    set page [string range $::composerText $start [expr {$stop-1}]]
    set ::composerRendering 1
    set validation [.prompt cget -validate]
    try {
        .prompt configure -validate none
        set ::composerVisibleText $page
        if {[.prompt get] ne $page} {error "Native composer cannot preserve this page"}
        .prompt selection clear
        .prompt icursor [expr {max(0,min($::composerPageLength,$cursor-$start))}]
        if {$first ne "" && $last ne "" && $last > $start && $first < $stop} {
            .prompt selection range [expr {max(0,$first-$start)}] [expr {min($::composerPageLength,$last-$start)}]
        }
    } finally {
        try {.prompt configure -validate $validation} finally {set ::composerRendering 0}
    }
    updateComposerPageControls
}
proc composerModelChanged {args} {
    if {$::composerModelWriting || $::composerRendering || ![winfo exists .prompt]} {return}
    cancelComposerPending
    set cursor [string length $::composerText]
    lassign [::agent::composerCursorPage $::composerText $cursor] start stop
    renderComposerPage $start $cursor {} {}
}
# ttk Entry key validation runs before its native text layout changes.
# A large proposed edit is retained in the model and diverted into a
# small page. The synchronous execution-leave trace renders that page
# before the widget command returns to the native key/paste binding.
proc validateComposerEdit {proposed action index inserted} {
    if {$::composerRendering || $action ni {0 1}} {return 1}
    if {$::composerPendingRender ne {}} {error "Composer page update pending"}
    # Reject only an edit that would split a supplementary pair. Normal
    # native caret/selection indices remain page-local.
    if {[::agent::composerSafeBoundary $::composerVisibleText $index -1] != $index ||
        (!$action && [::agent::composerSafeBoundary $::composerVisibleText [expr {$index+[string length $inserted]}] -1] != $index+[string length $inserted])} {return 0}
    set text [::agent::composerReplacePage $::composerText $::composerPageStart $::composerPageLength $proposed]
    set cursor [expr {$::composerPageStart+$index+($action ? [string length $inserted] : 0)}]
    composerStore $text
    if {![::agent::composerInlineFits $proposed] || ($text ne "" && $proposed eq "") ||
        ([::agent::composerInlineFits $text] && ($::composerPageStart != 0 || $proposed ne $text))} {
        lassign [::agent::composerCursorPage $text $cursor] start stop
        set ::composerPendingRender [list $start $cursor {} {}]
        # Ordinary widget-command edits flush synchronously on leave.
        # Also service a validation initiated directly by Tk (e.g. IME).
        set ::composerRenderAfter [after idle flushComposerPending]
        return 0
    }
    set ::composerPageLength [string length $proposed]
    return 1
}
proc cancelComposerPending {} {
    if {$::composerRenderAfter ne ""} {
        after cancel $::composerRenderAfter
        set ::composerRenderAfter {}
    }
    set ::composerPendingRender {}
}
proc flushComposerPending {} {
    set page $::composerPendingRender
    cancelComposerPending
    if {$page ne "" && [winfo exists .prompt]} {renderComposerPage {*}$page}
}
proc composerNativeEditLeave {command code result operation} {
    if {$::composerRendering} {return}
    if {$::composerPendingRender ne {}} {
        flushComposerPending
    } elseif {$code == 0 && ([string first [lindex $command 1] insert] == 0 ||
        [string first [lindex $command 1] delete] == 0)} {
        updateComposerPageControls
    }
}
proc composerNavigatePage {direction} {
    set n [string length $::composerText]
    if {$direction eq "previous"} {
        if {$::composerPageStart == 0} {return}
        set start [expr {max(0,$::composerPageStart-1024)}]
    } elseif {$direction eq "next"} {
        set start [expr {$::composerPageStart+$::composerPageLength}]
        if {$start >= $n} {return}
    } else {return}
    set start [::agent::composerSafeBoundary $::composerText $start -1]
    renderComposerPage $start $start {} {}
    focus .prompt
}
proc clearPromptModel {} {
    cancelComposerPending
    composerStore {}
    renderComposerPage 0 0 {} {}
}
proc scheduleComposerBudget {args} {
    global composerBudgetPending
    if {$composerBudgetPending eq {}} {
        set composerBudgetPending [after idle updateComposerBudget]
    }
}
proc updateComposerBudget {} {
    global composerBudgetPending parkedPrompt
    set composerBudgetPending {}
    if {[winfo exists .promptBudget] && [winfo exists .prompt]} {
        .promptBudget configure -text [::agent::composerByteBudget $::composerText $parkedPrompt]
    }
}
# Read-only previews retain the complete native Text, including hidden
# ranges. Only their presentation is bounded, using the same page plan as
# the expanded editor; clipboard and Select All still see logical text.
proc draftPreviewPageUpdate {target} {
    set body .draftPreview.body
    if {$::draftPreviewPagedLines eq {} || ![winfo exists $body]} {return}
    if {[catch {$body index $target} index]} {return}
    set ::draftPreviewPageLocation $index
    lassign [split $index .] line column
    lassign [draftEditorPagePlan $::draftPreviewPagedLines $line $column] ranges active
    if {[$body tag ranges draftHidden] ne $ranges} {
        $body tag remove draftHidden 1.0 end
        if {$ranges ne {}} {$body tag add draftHidden {*}$ranges}
    }
    if {$active eq {}} {
        .draftPreview.pages.label configure -text "Long lines are paged; move to a long line to navigate its chunks."
        .draftPreview.pages.prev state disabled
        .draftPreview.pages.next state disabled
    } else {
        lassign $active page total first last length
        .draftPreview.pages.label configure -text "Line $line: characters [expr {$first+1}]\u2013$last of $length (part [expr {$page+1}] of $total)"
        .draftPreview.pages.prev state [expr {$page>0 ? "!disabled" : "disabled"}]
        .draftPreview.pages.next state [expr {$page+1<$total ? "!disabled" : "disabled"}]
    }
}
proc stepDraftPreviewPage {direction} {
    set body .draftPreview.body
    lassign [split $::draftPreviewPageLocation .] line column
    if {![dict exists $::draftPreviewPagedLines $line]} {return}
    lassign [lindex [draftEditorPagePlan $::draftPreviewPagedLines $line $column] 1] page total
    set next [expr {$page+$direction}]
    if {$next<0 || $next>=$total} {return}
    $body mark set insert "$line.[expr {$next*2048}]"
    $body see insert
    focus $body
}
proc draftPreviewPageEnter {command operation} {
    if {[lindex $command 1] eq "see"} {
        draftPreviewPageUpdate [lindex $command 2]
    }
}
proc draftPreviewPageLeave {command code result operation} {
    if {$code==0 && [lrange $command 1 3] eq {mark set insert}} {
        draftPreviewPageUpdate insert
    }
}
proc closeDraftPreview {} {
    global draftPreviewScope
    set draftPreviewScope {}
    set ::draftPreviewPagedLines {}
    set ::draftPreviewPageLocation 1.0
    if {[winfo exists .draftPreview]} {destroy .draftPreview}
}
proc invalidateDraftPreview {scope args} {
    global draftPreviewScope
    if {$scope eq $draftPreviewScope} {closeDraftPreview}
}
proc openDraftPreview {scope} {
    global parkedPrompt draftPreviewScope
    lassign [::agent::draftPreview $scope $::composerText $parkedPrompt] state title text bytes
    if {$state ne "ready"} {
        closeDraftPreview
        .draftFeedback configure -text [expr {$state eq "empty" ? "$title is empty" : "$title exceeds preview limit ($bytes UTF-8 bytes)"}]
        return 0
    }
    closeDraftPreview
    toplevel .draftPreview
    # Prepare the display policy before a native long-line layout can
    # run. Map only after the actual text and initial page are ready.
    wm withdraw .draftPreview
    wm title .draftPreview "$title ($bytes UTF-8 bytes)"
    wm transient .draftPreview .
    wm protocol .draftPreview WM_DELETE_WINDOW closeDraftPreview
    set horizontal [expr {[draftEditorLongLineFallback] && [draftEditorNeedsHorizontal $text]}]
    if {$horizontal && [draftEditorPageFallback]} {
        set ::draftPreviewPagedLines [draftEditorLongLines $text]
    }
    set wrap [expr {$horizontal ? "none" : "word"}]
    text .draftPreview.body -wrap $wrap -width 70 -height 18 -yscrollcommand [list .draftPreview.scroll set]
    ttk::scrollbar .draftPreview.scroll -orient vertical -command [list .draftPreview.body yview]
    ttk::button .draftPreview.close -text Close -command closeDraftPreview
    global previewNativePalette
    set previewNativePalette [captureReadingWidget .draftPreview.body]
    applyReadingPalette
    .draftPreview.body insert 1.0 $text
    .draftPreview.body configure -state disabled
    grid .draftPreview.body -row 0 -column 0 -sticky nsew
    grid .draftPreview.scroll -row 0 -column 1 -sticky ns
    if {$horizontal} {
        ttk::scrollbar .draftPreview.hscroll -orient horizontal -command [list .draftPreview.body xview]
        .draftPreview.body configure -xscrollcommand [list .draftPreview.hscroll set]
        grid .draftPreview.hscroll -row 1 -column 0 -sticky ew
    }
    if {$::draftPreviewPagedLines ne {}} {
        ttk::frame .draftPreview.pages
        ttk::button .draftPreview.pages.prev -text Previous -command [list stepDraftPreviewPage -1]
        ttk::label .draftPreview.pages.label
        ttk::button .draftPreview.pages.next -text Next -command [list stepDraftPreviewPage 1]
        pack .draftPreview.pages.prev .draftPreview.pages.next -side left
        pack .draftPreview.pages.label -side left -fill x -expand 1
        grid .draftPreview.pages -row 2 -column 0 -columnspan 2 -sticky ew
        .draftPreview.body tag configure draftHidden -elide 1
        .draftPreview.body mark set insert 1.0
        draftPreviewPageUpdate 1.0
        trace add execution .draftPreview.body enter draftPreviewPageEnter
        trace add execution .draftPreview.body leave draftPreviewPageLeave
        foreach {event direction unit select} {
            <<PrevChar>> previous char 0
            <<NextChar>> next char 0
            <<SelectPrevChar>> previous char 1
            <<SelectNextChar>> next char 1
            <<PrevWord>> previous word 0
            <<NextWord>> next word 0
            <<SelectPrevWord>> previous word 1
            <<SelectNextWord>> next word 1
        } {
            bind .draftPreview.body $event "[list draftPagedTextMove .draftPreview.body $direction $unit $select]; break"
        }
    }
    grid .draftPreview.close -row 3 -column 0 -columnspan 2 -sticky e
    grid rowconfigure .draftPreview 0 -weight 1
    grid columnconfigure .draftPreview 0 -weight 1
    bind .draftPreview <Escape> {closeDraftPreview; break}
    set draftPreviewScope $scope
    wm deiconify .draftPreview
    focus .draftPreview.body
    return 1
}

proc noteComposerRevision {args} {incr ::composerRevision}
proc noteParkedRevision {args} {incr ::parkedRevision}
proc closeDraftEditor {} {
    set ::draftEditorRevision {}
    set ::draftEditorScope {}
    set ::draftEditorOriginal {}
    if {[winfo exists .draftEditor]} {destroy .draftEditor}
}
proc draftEditorDirty {} {
    return [expr {[winfo exists .draftEditor.body] &&
        [.draftEditor.body get 1.0 end-1c] ne $::draftEditorOriginal}]
}
proc updateDraftEditorDirty {} {
    if {![winfo exists .draftEditor.files.dirty]} {return}
    if {[draftEditorDirty]} {
        .draftEditor.files.dirty configure -text "Unapplied edits"
    } else {
        .draftEditor.files.dirty configure -text "No unapplied edits"
        if {[.draftEditor.status cget -text] eq "Unapplied edits; use Apply or Discard edits"} {
            .draftEditor.status configure -text ""
        }
    }
}
# Review the original editor snapshot without changing the text or
# its undo history. Highlight the enclosing changed rows, when present.
proc reviewDraftEditorChanges {} {
    set body .draftEditor.body
    if {![winfo exists $body]} {return 0}
    lassign [::agent::draftComparison $::draftEditorOriginal [$body get 1.0 end-1c]] state oldRange newRange report
    if {$state ne "ready"} {
        .draftEditor.status configure -text "Cannot review invalid or oversized draft"
        return 0
    }
    .draftEditor.status configure -text "Change review:\n$report"
    $body tag remove sel 1.0 end
    if {$newRange ne {}} {
        lassign $newRange first last
        set end [$body index "[expr {$last+1}].0"]
        if {[$body compare $end > end-1c]} {set end [$body index end-1c]}
        $body tag add sel "$first.0" $end
        $body see "$first.0"
        focus $body
    }
    return 1
}
# Restore the snapshot from opening this editor, not the live prompt.
# Leave the real current/parked revision and Apply guard unchanged.
proc restoreDraftEditorOriginal {} {
    set body .draftEditor.body
    if {![winfo exists $body]} {return 0}
    draftEditorModified
    lassign [::agent::draftRestorePlan $::draftEditorOriginal [$body get 1.0 end-1c]] state next
    if {$state ne "ready"} {
        .draftEditor.status configure -text [dict get {invalid "Cannot restore invalid original draft" unchanged "No changes"} $state]
        return 0
    }
    set separators [$body cget -autoseparators]
    $body edit separator
    $body configure -autoseparators 0
    try {
        $body replace 1.0 end-1c $next
    } finally {
        $body configure -autoseparators $separators
        $body edit separator
    }
    $body tag remove sel 1.0 end
    $body mark set insert 1.0
    $body see 1.0
    draftEditorModified
    updateDraftEditorLine
    .draftEditor.status configure -text "Original draft restored (undo available)"
    focus $body
    return 1
}
# Explicit line ending conversion is local to the expanded editor only.
proc convertDraftEditorEol {} {
    set body .draftEditor.body
    if {![winfo exists $body]} {return 0}
    draftEditorModified
    set mode [.draftEditor.range.eolMode get]
    lassign [::agent::draftEolPlan [$body get 1.0 end-1c] $mode] state next
    if {$state ne "ready"} {
        .draftEditor.range.feedback configure -text [dict get {mode "Choose lf or crlf" unchanged "No changes" over "Draft exceeds prompt byte limit" invalid "Invalid draft text" ambiguous "Bare CR; cannot convert line endings"} $state]
        return 0
    }
    set separators [$body cget -autoseparators]
    $body edit separator
    $body configure -autoseparators 0
    try {
        $body replace 1.0 end-1c $next
    } finally {
        $body configure -autoseparators $separators
        $body edit separator
    }
    $body tag remove sel 1.0 end
    $body mark set insert 1.0
    $body see 1.0
    draftEditorModified
    resetDraftEditorFind
    updateDraftEditorLine
    .draftEditor.range.feedback configure -text "Line endings converted to [string toupper $mode]"
    focus $body
    return 1
}
proc requestDraftEditorClose {} {
    if {[draftEditorDirty]} {
        .draftEditor.status configure -text "Unapplied edits; use Apply or Discard edits"
        raise .draftEditor
        focusDraftEditor
        return 0
    }
    closeDraftEditor
    return 1
}
# Tk 9.1 X11 and Aqua use the shared base-chunk layout in tkTextDisp.c.
# It retains the remaining wrapped logical segment for each display
# line during backward measurement (e.g. Text see).
# Do not create thousands of such lines for a huge unbroken draft.
# Windows Tk 8.6.18 also stalls on the ordinary oversized draft test.
# This is a display-only fallback, not an input/byte-budget limit.
proc draftEditorLongLineFallback {} {
    lindex [::agent::draftNativeLayoutPolicy [tk windowingsystem] [package provide Tk]] 0
}
# Aqua's CoreText and Windows native text layout may measure a whole
# unwrapped logical line. Keep the native Text data and undo stack intact,
# but elide all except the visible chunk of each oversized logical line.
# Newlines are never elided.
proc draftEditorPageFallback {} {
    lindex [::agent::draftNativeLayoutPolicy [tk windowingsystem] [package provide Tk]] 1
}
proc draftEditorLongLines {draft} {
    set result {}; set lineNo 0
    foreach line [split $draft \n] {
        incr lineNo
        set length [string length $line]
        if {$length > 2048 && [::agent::utf8Bytes $line] > 8192} {
            dict set result $lineNo $length
        }
    }
    return $result
}
proc draftEditorPagePlan {lines line column} {
    set ranges {}; set active {}; set pageSize 2048
    dict for {number length} $lines {
        set pageCount [expr {($length+$pageSize-1)/$pageSize}]
        set page [expr {$number eq $line ? min($pageCount-1,$column/$pageSize) : 0}]
        set first [expr {$page*$pageSize}]
        set last [expr {min($length,$first+$pageSize)}]
        if {$first > 0} {lappend ranges "$number.0" "$number.$first"}
        if {$last < $length} {lappend ranges "$number.$last" "$number.$length"}
        if {$number eq $line} {set active [list $page $pageCount $first $last $length]}
    }
    return [list $ranges $active]
}
proc updateDraftEditorPages {{target insert} {refresh 1}} {
    set body .draftEditor.body
    if {![draftEditorPageFallback] || ![winfo exists $body] || $::draftEditorUndoActive} {return}
    if {$refresh} {set ::draftEditorPagedLines [draftEditorLongLines [$body get 1.0 end-1c]]}
    if {$::draftEditorPagedLines eq {}} {
        if {[$body tag ranges draftHidden] ne {}} {$body tag remove draftHidden 1.0 end}
        grid remove .draftEditor.pages
        return
    }
    if {[catch {$body index $target} index]} {return}
    set ::draftEditorPageLocation $index
    lassign [split $index .] line column
    lassign [draftEditorPagePlan $::draftEditorPagedLines $line $column] ranges active
    # Native tags are adjusted by edits; compare actual ranges, not a stale
    # cached plan. Neither tag operation edits text or its undo history.
    if {[$body tag ranges draftHidden] ne $ranges} {
        $body tag remove draftHidden 1.0 end
        if {$ranges ne {}} {$body tag add draftHidden {*}$ranges}
    }
    grid .draftEditor.pages
    if {$active eq {}} {
        .draftEditor.pages.label configure -text "Long lines are paged; move to a long line to navigate its chunks."
        .draftEditor.pages.prev state disabled
        .draftEditor.pages.next state disabled
    } else {
        lassign $active page total first last length
        .draftEditor.pages.label configure -text "Line $line: characters [expr {$first+1}]\u2013$last of $length (part [expr {$page+1}] of $total)"
        .draftEditor.pages.prev state [expr {$page>0 ? "!disabled" : "disabled"}]
        .draftEditor.pages.next state [expr {$page+1<$total ? "!disabled" : "disabled"}]
    }
}
proc stepDraftEditorPage {direction} {
    set body .draftEditor.body
    lassign [split $::draftEditorPageLocation .] line column
    if {![dict exists $::draftEditorPagedLines $line]} {return}
    lassign [lindex [draftEditorPagePlan $::draftEditorPagedLines $line $column] 1] page total
    set next [expr {$page+$direction}]
    if {$next<0 || $next>=$total} {return}
    $body mark set insert "$line.[expr {$next*2048}]"
    $body see insert
    focus $body
}
# Native class character/word bindings operate on display indices.
# With long-line elision they could jump over or delete hidden text.
# Tk 9.1 has locale-aware boundary commands; older Tk has logical
# character indices and Tcl's native word-boundary commands.
proc draftEditorBoundaryLocale {body index} {
    if {[llength [info commands ::tk::endOfCluster]] &&
        ![catch {$body locale $index} locale]} {
        # A single argument, even when the locale string is empty.
        return [list $locale]
    }
    return {}
}
proc draftEditorLogicalBoundary {index direction boundary {body .draftEditor.body}} {
    set index [$body index $index]
    set locale [draftEditorBoundaryLocale $body $index]
    if {$locale eq {}} {
        switch -- $boundary {
            tk::startOfCluster {return [$body index "$index - 1 any chars"]}
            tk::endOfCluster {return [$body index "$index + 1 any chars"]}
            tk::startOfPreviousWord {set boundary tcl_startOfPreviousWord}
            tk::startOfNextWord {set boundary tcl_startOfNextWord}
            tk::endOfWord {set boundary tcl_endOfWord}
        }
    }
    if {$direction eq "previous"} {
        if {[$body compare $index <= 1.0]} {return 1.0}
        set data [$body get 1.0 $index]
        set offset [$boundary $data end {*}$locale]
        if {$offset < 0} {return 1.0}
        return [$body index "1.0 + $offset any chars"]
    }
    if {[$body compare $index >= end]} {return [$body index end]}
    set data [$body get $index end]
    set offset [$boundary $data 0 {*}$locale]
    if {$offset < 0} {return [$body index end]}
    return [$body index "$index + $offset any chars"]
}
proc draftEditorLogicalWord {direction {select 0} {body .draftEditor.body}} {
    if {$direction eq "previous"} {
        return [draftEditorLogicalBoundary insert previous tk::startOfPreviousWord $body]
    }
    set end [draftEditorLogicalBoundary insert next tk::endOfWord $body]
    # Tk 8.6's TextNextWord moves/selects to the next start on Windows
    # and to the word end elsewhere. Retain the newer Tk selection rule
    # on the locale-aware path.
    if {[package vcompare [package provide Tk] 8.7a0] < 0} {
        if {[tk windowingsystem] ne "win32"} {return $end}
    } elseif {$select} {
        return $end
    }
    return [draftEditorLogicalBoundary $end next tk::startOfNextWord $body]
}
proc draftEditorPageMove {direction unit select} {
    if {$::draftEditorPagedLines eq {}} {return 0}
    return [draftPagedTextMove .draftEditor.body $direction $unit $select]
}
proc draftPagedTextMove {body direction unit select} {
    if {$unit eq "word"} {
        set target [draftEditorLogicalWord $direction $select $body]
    } else {
        set boundary [expr {$direction eq "previous" ? "tk::startOfCluster" : "tk::endOfCluster"}]
        set target [draftEditorLogicalBoundary insert $direction $boundary $body]
    }
    if {$select} {
        tk::TextKeySelect $body $target
    } else {
        tk::TextSetCursor $body $target
    }
    return 1
}
proc draftEditorPageDelete {direction {unit char}} {
    if {$::draftEditorPagedLines eq {}} {return 0}
    set body .draftEditor.body
    if {$unit eq "word"} {
        if {$::tk_strictMotif} {return 1}
        set boundary [draftEditorLogicalWord $direction]
        if {$direction eq "previous"} {
            $body delete $boundary insert
        } else {
            $body delete insert $boundary
        }
    } elseif {[tk::TextCursorInSelection $body]} {
        $body delete sel.first sel.last
    } elseif {$direction eq "previous"} {
        if {[$body compare insert > 1.0]} {
            $body delete [draftEditorLogicalBoundary insert previous tk::startOfCluster] \
                [draftEditorLogicalBoundary insert-1c next tk::endOfCluster]
        }
    } elseif {[$body compare insert < end-1c]} {
        $body delete [draftEditorLogicalBoundary insert+1c previous tk::startOfCluster] \
            [draftEditorLogicalBoundary insert next tk::endOfCluster]
    }
    $body see insert
    return 1
}
proc draftEditorNeedsHorizontal {draft} {
    foreach line [split $draft \n] {
        # The worst case is a one-character display line. Limit the
        # sum of retained source bytes to about 32 MiB (before allocation
        # overhead) at 8192 UTF-8 bytes.
        if {[string length $line] > 2048 &&
            [::agent::utf8Bytes $line] > 8192} {return 1}
    }
    return 0
}
proc setDraftEditorWrap {horizontal} {
    if {$horizontal} {set ::draftEditorLongHistory 1}
    set body .draftEditor.body
    set wrap [expr {$horizontal ? "none" : "word"}]
    if {[$body cget -wrap] eq $wrap} {return}
    $body configure -wrap $wrap
    if {$horizontal} {
        grid .draftEditor.hscroll
    } else {
        grid remove .draftEditor.hscroll
    }
}
proc updateDraftEditorWrap {} {
    set body .draftEditor.body
    if {![winfo exists $body] || ![draftEditorLongLineFallback] || $::draftEditorUndoActive} {return}
    setDraftEditorWrap [draftEditorNeedsHorizontal [$body get 1.0 end-1c]]
    updateDraftEditorPages
}
# Native key/paste/undo and application insertion both go through the
# Text command. Prepare for a large insert or undo before Tk can lay
# out the result, then restore wrapping synchronously if no long line
# remains, including after a failed edit. The traces disappear with
# the widget command; neither text nor undo/selection is rewritten.
proc draftEditorWrapEnter {command operation} {
    set subcommand [lindex $command 1]
    if {$subcommand eq "see" && [draftEditorPageFallback] && $::draftEditorPagedLines ne {}} {
        updateDraftEditorPages [lindex $command 2] 0
    } elseif {$subcommand eq "edit" && [lindex $command 2] in {undo redo}} {
        # Only an editor that has contained a long logical line can
        # restore one from its undo stack. Ordinary short edits must
        # not reconfigure the native widget while undo is starting.
        if {$::draftEditorLongHistory} {
            setDraftEditorWrap 1
            set ::draftEditorUndoActive 1
        }
    } elseif {!$::draftEditorUndoActive && $subcommand in {insert replace}} {
        set first [expr {$subcommand eq "insert" ? 3 : 4}]
        for {set i $first} {$i < [llength $command]} {incr i 2} {
            if {[draftEditorNeedsHorizontal [lindex $command $i]]} {
                setDraftEditorWrap 1
                break
            }
        }
    }
}
proc draftEditorWrapTrace {command code result operation} {
    set subcommand [lindex $command 1]
    if {$subcommand eq "edit" && [lindex $command 2] in {undo redo}} {
        # Tk's compound undo may invoke nested insert/delete commands.
        # Keep the no-wrap preparation until the outer edit returns,
        # even if an intermediate text snapshot contains no long line.
        set ::draftEditorUndoActive 0
        updateDraftEditorWrap
    } elseif {!$::draftEditorUndoActive && $subcommand in {insert delete replace}} {
        updateDraftEditorWrap
    } elseif {$subcommand eq "mark" && $code==0 && [lrange $command 2 3] eq {set insert} &&
        [draftEditorPageFallback] && $::draftEditorPagedLines ne {}} {
        updateDraftEditorPages insert 0
    }
}
proc updateDraftEditorBudget {} {
    if {![winfo exists .draftEditor.body]} {return}
    set draft [.draftEditor.body get 1.0 end-1c]
    set budget [::agent::composerByteBudget $draft {}]
    if {$::draftEditorScope eq "parked"} {set budget [string replace $budget 0 6 "Parked draft:"]}
    .draftEditor.budget configure -text $budget
    if {[winfo exists .draftEditor.range.rows]} {
        set rows [expr {$draft eq "\ufeff" ? 0 : [::agent::transcriptLineCount $draft]}]
        .draftEditor.range.rows configure -text "Rows: $rows; Before [expr {$rows+1}] = end"
    }
}
proc draftEditorModified {} {
    if {[winfo exists .draftEditor.body] && [.draftEditor.body edit modified]} {
        .draftEditor.body edit modified 0
        updateDraftEditorWrap
        updateDraftEditorBudget
        resetDraftEditorFind
        if {[winfo exists .draftEditor.range.feedback]} {.draftEditor.range.feedback configure -text ""}
        updateDraftEditorLine
        updateDraftEditorDirty
        if {[string match "Change review:*" [.draftEditor.status cget -text]] ||
            [.draftEditor.status cget -text] in {"Cannot review invalid or oversized draft" "Original draft restored (undo available)" "Cannot restore invalid original draft" "No changes"}} {
            .draftEditor.status configure -text ""
        }
    }
}
proc resetDraftEditorFind {args} {
    if {![winfo exists .draftEditor.body]} {return}
    .draftEditor.body tag remove draftMatch 1.0 end
    if {[winfo exists .draftEditor.find.status]} {.draftEditor.find.status configure -text ""}
    resetDraftEditorReplacement
}
proc focusDraftEditorFind {} {
    focus .draftEditor.find.query
    .draftEditor.find.query selection range 0 end
}
proc findDraftEditor {{direction next}} {
    if {![winfo exists .draftEditor.body]} {return 0}
    draftEditorModified
    set query $::draftEditorQuery
    set ranges [.draftEditor.body tag ranges draftMatch]
    resetDraftEditorFind
    set state [::agent::draftFindState $query [.draftEditor.body get 1.0 end-1c]]
    if {$state ne "ready"} {
        .draftEditor.find.status configure -text [dict get {empty "" query "Query too large" draft "Draft too large"} $state]
        return 0
    }
    lassign [::agent::transcriptSearchPlan $direction $query $query $ranges 0] options start
    # Search all native text, not just the visible long-line page.
    if {[draftEditorPageFallback]} {lappend options -elide}
    set match [.draftEditor.body search {*}$options -count count -- $query $start]
    if {$match ne ""} {
        set end [::agent::transcriptMatchEnd .draftEditor.body $match $count $query 0]
        if {$end ne "" && [.draftEditor.body compare $end <= end-1c]} {
            .draftEditor.body tag add draftMatch $match $end
            .draftEditor.body see $match
            .draftEditor.find.status configure -text Found
            return 1
        }
    }
    .draftEditor.find.status configure -text "Not found"
    return 0
}
proc resetDraftEditorReplacement {args} {
    if {[winfo exists .draftEditor.replace.status]} {
        .draftEditor.replace.status configure -text ""
    }
}
proc replaceDraftEditor {scope} {
    set body .draftEditor.body
    if {![winfo exists $body]} {return 0}
    draftEditorModified
    set query $::draftEditorQuery
    set replacement $::draftEditorReplacement
    set draft [$body get 1.0 end-1c]
    # Check query and draft before asking Tk to search and bound the
    # replacement field before assembling any output.
    set state [::agent::draftFindState $query $draft]
    if {$state eq "ready" && [::agent::utf8Bytes $replacement] > 4096} {
        set state replacement
    }
    set messages [dict create empty "Enter a find query" query "Query too large" \
        draft "Draft too large" replacement "Replacement too large" missing "No match" \
        count "More than 1024 matches; narrow the query" stale "Match changed; find again" \
        over "Replacement exceeds prompt byte limit" unchanged "No changes"]
    if {$state ne "ready"} {
        .draftEditor.replace.status configure -text [dict get $messages $state]
        return 0
    }
    if {$scope eq "current"} {
        set ranges [$body tag ranges draftMatch]
        if {[llength $ranges] != 2} {
            .draftEditor.replace.status configure -text "Find a match first"
            return 0
        }
    } elseif {$scope eq "all"} {
        if {[catch {::agent::transcriptMatchRanges $body $query 0 [::agent::draftReplaceLimit]} result]} {
            .draftEditor.replace.status configure -text [dict get $messages stale]
            return 0
        }
        lassign $result ranges truncated
        if {$truncated} {
            .draftEditor.replace.status configure -text [dict get $messages count]
            return 0
        }
    } else {
        return 0
    }
    set matches {}
    foreach {first last} $ranges {
        if {![$body compare $first < $last] || [$body compare $last > end-1c]} {
            .draftEditor.replace.status configure -text [dict get $messages stale]
            return 0
        }
        lappend matches [$body get $first $last]
    }
    lassign [::agent::draftReplacePlan $query $replacement $draft $matches] state count
    if {$state ne "ready"} {
        .draftEditor.replace.status configure -text [dict get $messages $state]
        return 0
    }
    # Rebuild only the span between first and last and commit as ONE Tk
    # replace with explicit undo boundaries. Native ranges are verified
    # before mutation; no search on newly inserted text, no regex/eval.
    set start [lindex $ranges 0]
    set stop [lindex $ranges end]
    set previous $start
    set updated {}
    foreach {first last} $ranges {
        append updated [$body get $previous $first] $replacement
        set previous $last
    }
    set separators [$body cget -autoseparators]
    $body edit separator
    $body configure -autoseparators 0
    try {
        $body replace $start $stop $updated
    } finally {
        $body configure -autoseparators $separators
        $body edit separator
    }
    $body tag remove sel 1.0 end
    $body mark set insert $start
    $body see $start
    draftEditorModified
    resetDraftEditorFind
    updateDraftEditorLine
    .draftEditor.replace.status configure -text "Replaced $count"
    focus $body
    return $count
}
# Range edits reuse the terminal's validated logical-line contract.
# Commit as one native Tk replacement, without touching either real draft.
proc editDraftEditorRange {operation} {
    set body .draftEditor.body
    if {$operation ni {delete move copy replace order indent unindent trim spaces tabs affix reshape filter filter-preview} || ![winfo exists $body]} {return 0}
    draftEditorModified
    set draft [$body get 1.0 end-1c]
    set first [.draftEditor.range.first get]
    set last [.draftEditor.range.last get]
    set before {}
    if {$operation in {move copy}} {set before [.draftEditor.range.before get]}
    if {$operation eq "replace"} {
        lassign [::agent::draftRangeReplace $draft $first $last $::draftEditorQuery $::draftEditorReplacement] result count next
    } elseif {$operation eq "order"} {
        lassign [::agent::draftRangeOrder $draft $first $last [.draftEditor.range.orderMode get]] result count next
    } elseif {$operation in {filter filter-preview}} {
        lassign [::agent::draftRangeFilter $draft $first $last [.draftEditor.range.filterMode get] [.draftEditor.range.filterText get]] result count next
    } elseif {$operation eq "reshape"} {
        lassign [::agent::draftRangeReshape $draft $first $last [.draftEditor.range.reshapeMode get] [.draftEditor.range.reshapeText get]] result count next
    } elseif {$operation eq "affix"} {
        lassign [::agent::draftRangeAffix $draft $first $last [.draftEditor.range.affixMode get] [.draftEditor.range.affixText get]] result count next
    } elseif {$operation in {spaces tabs}} {
        lassign [::agent::draftRangeTabs $draft $first $last $operation [.draftEditor.range.indentWidth get]] result count next
    } elseif {$operation eq "trim"} {
        lassign [::agent::draftRangeTrim $draft $first $last] result count next
    } elseif {$operation in {indent unindent}} {
        lassign [::agent::draftRangeIndent $draft $first $last $operation [.draftEditor.range.indentWidth get]] result count next
    } else {
        lassign [::agent::terminalDraftRangeEdit $draft $operation $first $last $before] result count next
    }
    if {$result ne "ready"} {
        set messages [dict create unchanged "No changes" line "Enter positive row numbers in order (no leading zeroes)" \
            missing "Draft row not found" over "Draft exceeds prompt byte limit" \
            empty-result "Range would empty draft; use explicit editing or discard" \
            ambiguous "Cannot preserve exact row boundaries" invalid "Invalid draft text or multiline query/replacement" \
            empty "Enter a find query" query "Query too large" replacement "Replacement too large" \
            count "More than 1024 matches; narrow the query"]
        if {$operation eq "replace"} {dict set messages missing "No match or draft row not found"}
        if {$operation ne "replace"} {dict set messages invalid "Invalid draft text"}
        if {$operation eq "order"} {
            dict set messages mode "Choose ascending, descending or reverse"
            dict set messages count "More than 16384 rows; narrow the range"
        }
        if {$operation eq "trim"} {dict set messages count "More than 16384 rows; narrow the range"}
        if {$operation in {filter filter-preview}} {
            dict set messages mode "Choose keep, drop, unique or nonblank"
            dict set messages empty "Enter a nonempty literal query"
            dict set messages query "Query exceeds 4096 UTF-8 bytes"
            dict set messages query-unused "Clear the literal for unique or nonblank"
            dict set messages invalid "Invalid draft or query; no CR, LF or NUL"
            dict set messages count "More than 16384 selected rows"
        }
        if {$operation eq "reshape"} {
            dict set messages mode "Choose join, split-lf or split-crlf"
            dict set messages empty "Enter a nonempty split delimiter"
            dict set messages delimiter "Delimiter exceeds 4096 UTF-8 bytes"
            dict set messages invalid "Invalid draft or delimiter; no CR, LF or NUL"
            dict set messages count "More than 16384 selected or resulting rows"
        }
        if {$operation eq "affix"} {
            dict set messages mode "Choose a prefix or suffix operation"
            dict set messages empty "Enter literal affix text"
            dict set messages affix "Affix exceeds 4096 UTF-8 bytes"
            dict set messages invalid "Invalid draft or affix text; no CR, LF or NUL"
            dict set messages count "More than 16384 rows; narrow the range"
        }
        if {$operation in {indent unindent spaces tabs}} {
            dict set messages width [expr {$operation in {spaces tabs} ? "Choose a tab width of 1 to 16" : "Choose 1 to 16 exact spaces"}]
            dict set messages count "More than 16384 rows; narrow the range"
        }
        .draftEditor.range.feedback configure -text [dict get $messages $result]
        return 0
    }
    if {$operation eq "filter-preview"} {
        .draftEditor.range.feedback configure -text "Would remove $count rows; no changes made"
        return $count
    }
    set separators [$body cget -autoseparators]
    $body edit separator
    $body configure -autoseparators 0
    try {
        $body replace 1.0 end-1c $next
    } finally {
        $body configure -autoseparators $separators
        $body edit separator
    }
    if {$operation eq "move"} {
        set target [expr {$before > $last ? $before-$count : $before}]
    } elseif {$operation eq "copy"} {
        set target $before
    } else {
        set target [expr {min($first,[::agent::transcriptLineCount $next])}]
    }
    $body tag remove sel 1.0 end
    $body mark set insert $target.0
    $body see $target.0
    draftEditorModified
    resetDraftEditorFind
    updateDraftEditorLine
    set verb [dict get {move Moved delete Deleted copy Copied replace Replaced order Ordered indent Indented unindent Unindented trim Trimmed spaces Converted tabs Converted affix Changed reshape Changed filter Removed} $operation]
    .draftEditor.range.feedback configure -text "$verb $count [expr {$operation eq "replace" ? "literal matches" : ($operation eq "reshape" ? "row boundaries" : "rows")}]"
    focus $body
    return $count
}
# Use widget logical indices, independent of wrapping and Tcl's
# supplementary Unicode character representation. Never include Tk's
# implicit final newline as an extra logical line.
proc extractDraftEditorRange {operation} {
    set body .draftEditor.body
    if {$operation ni {select save} || ![winfo exists $body]} {return 0}
    draftEditorModified
    set first [.draftEditor.range.first get]
    set last [.draftEditor.range.last get]
    set generation $::draftEditorGeneration
    lassign [::agent::draftRangeExtract [$body get 1.0 end-1c] $first $last] result count content
    if {$result ne "ready"} {
        set messages [dict create line "Enter positive row numbers in order (no leading zeroes)" \
            missing "Draft row not found" over "Draft exceeds prompt byte limit" invalid "Invalid draft text"]
        .draftEditor.range.feedback configure -text [dict get $messages $result]
        return 0
    }
    if {$operation eq "select"} {
        # Logical widget rows, not string offsets; preserve Unicode indices.
        set low $first.0
        set high [expr {$last+1}].0
        if {[$body compare $high > end-1c]} {set high end-1c}
        if {[$body get $low $high] ne $content} {
            .draftEditor.range.feedback configure -text "Cannot preserve exact row boundaries"
            return 0
        }
        $body tag remove sel 1.0 end
        $body tag add sel $low $high
        $body mark set insert $low
        $body see $low
        updateDraftEditorLine
        .draftEditor.range.feedback configure -text "Selected $count rows ([::agent::utf8Bytes $content] bytes)"
        focus $body
        return $count
    }
    set path [tk_getSaveFile -parent .draftEditor -title "Save draft row range to new file" \
        -defaultextension .txt -filetypes {{{Text files} {.txt}} {{All files} {*}}}]
    if {$path eq "" || ![draftEditorFileStillOpen $generation]} {return 0}
    # A chooser can process edits and leave a modified notification queued.
    # Refresh the live editor before publishing the save result so that
    # the pending modification does not immediately clear this feedback.
    draftEditorModified
    # Save the validated snapshot from before the chooser, not later edits.
    if {[catch {::agent::writeNewDraftFile $path $content}]} {
        .draftEditor.range.feedback configure -text "Unable to save draft range to a new file"
        return 0
    }
    .draftEditor.range.feedback configure -text "Draft range saved ($count rows)"
    return $count
}
proc updateDraftEditorLine {} {
    if {![winfo exists .draftEditor.body] || ![winfo exists .draftEditor.line.position]} {return}
    set current [lindex [split [.draftEditor.body index insert] .] 0]
    set total [lindex [split [.draftEditor.body index end-1c] .] 0]
    .draftEditor.line.position configure -text "Line $current of $total"
}
proc focusDraftEditorLine {} {
    set entry .draftEditor.line.number
    $entry delete 0 end
    $entry insert 0 [lindex [split [.draftEditor.body index insert] .] 0]
    focus $entry
    $entry selection range 0 end
}
proc goDraftEditorLine {} {
    set body .draftEditor.body
    set total [lindex [split [$body index end-1c] .] 0]
    set target [::agent::draftLineTarget [.draftEditor.line.number get] $total]
    if {$target eq ""} {
        .draftEditor.line.feedback configure -text "Enter a line from 1 to $total"
        return 0
    }
    $body tag remove sel 1.0 end
    $body mark set insert $target
    $body see $target
    .draftEditor.line.feedback configure -text ""
    updateDraftEditorLine
    focus $body
    return 1
}
# Verify that a parked draft can later be restored into a native entry,
# without changing the current entry, revision, selection, cursor or focus.
proc parkedDraftEntryAccepts {text} {
    set probe .draftEditor.entryProbe
    ttk::entry $probe -exportselection 0
    try {
        $probe insert 0 $text
        return [expr {[$probe get] eq $text}]
    } finally {
        destroy $probe
    }
}
proc applyParkedDraftEditor {text} {
    lassign [::agent::parkedDraftEditPlan $::draftEditorRevision $::parkedRevision $text $::parkedPrompt] result snapshot
    switch -- $result {
        stale {.draftEditor.status configure -text "Parked prompt changed; discard editor and reopen"; return 0}
        empty {.draftEditor.status configure -text "Use Discard parked prompt to remove the parked draft"; return 0}
        over {.draftEditor.status configure -text "Draft exceeds prompt byte limit"; return 0}
        unchanged {closeDraftEditor; return 1}
        apply {
            if {[catch {parkedDraftEntryAccepts $text} accepted] || !$accepted} {
                .draftEditor.status configure -text "Composer cannot preserve this text; draft not applied"
                return 0
            }
            set ::parkedPrompt $snapshot
            closeDraftEditor
            .draftFeedback configure -text "Expanded parked draft applied"
            return 1
        }
    }
}
proc applyDraftEditor {} {
    if {![winfo exists .draftEditor.body]} {return 0}
    set text [.draftEditor.body get 1.0 end-1c]
    if {$::draftEditorScope eq "parked"} {return [applyParkedDraftEditor $text]}
    set before [promptSnapshot]
    lassign [::agent::draftEditPlan $::draftEditorRevision $::composerRevision $text $before] result snapshot
    switch -- $result {
        stale {.draftEditor.status configure -text "Current prompt changed; discard editor and reopen"; return 0}
        over {.draftEditor.status configure -text "Draft exceeds prompt byte limit"; return 0}
        unchanged {closeDraftEditor; return 1}
        apply {
            # Never silently flatten or normalize the native entry value.
            if {[catch {showPromptSnapshot $snapshot}] || $::composerText ne $text} {
                showPromptSnapshot $before
                set ::draftEditorRevision $::composerRevision
                .draftEditor.status configure -text "Composer cannot preserve this text; draft not applied"
                return 0
            }
            closeDraftEditor
            .draftFeedback configure -text "Expanded draft applied"
            return 1
        }
    }
}
# Snapshot the actual local buffer and selection before a modal chooser.
# Generation protects a closed/reopened editor even with identical text.
proc draftEditorFileSnapshot {} {
    set body .draftEditor.body
    return [list $::draftEditorGeneration [$body get 1.0 end-1c] \
        [$body index insert] [$body tag ranges sel]]
}
proc draftEditorFileStillOpen {generation} {
    expr {[winfo exists .draftEditor.body] && $generation == $::draftEditorGeneration}
}
proc insertDraftFile {} {
    set body .draftEditor.body
    if {![winfo exists $body]} {return 0}
    set snapshot [draftEditorFileSnapshot]
    lassign $snapshot generation original caret selected
    set path [tk_getOpenFile -parent .draftEditor -title "Insert UTF-8 text file" \
        -filetypes {{{Text files} {.txt .md}} {{All files} {*}}}]
    if {$path eq "" || ![draftEditorFileStillOpen $generation]} {return 0}
    if {[draftEditorFileSnapshot] ne $snapshot} {
        .draftEditor.status configure -text "Draft or selection changed; choose file again"
        return 0
    }
    if {[catch {::agent::readDraftFile $path} content]} {
        .draftEditor.status configure -text "Unable to insert valid UTF-8 text file within byte limit"
        return 0
    }
    if {[llength $selected] == 2} {
        lassign $selected first last
    } elseif {$selected eq {}} {
        set first $caret
        set last $caret
    } else {
        .draftEditor.status configure -text "Select one contiguous text range"
        return 0
    }
    # The mandatory Tk sentinel newline isn't part of the draft or its
    # byte budget, even if a native Select All includes it.
    if {[$body compare $first > end-1c]} {set first [$body index end-1c]}
    if {[$body compare $last > end-1c]} {set last [$body index end-1c]}
    set state [::agent::draftInsertPlan $original [$body get $first $last] $content]
    if {$state ne "ready"} {
        .draftEditor.status configure -text [dict get {empty "Text file is empty" over "Insertion exceeds prompt byte limit"} $state]
        return 0
    }
    # One native replacement (including insertion with an empty range).
    # All checks are complete before modifying text or undo history.
    set separators [$body cget -autoseparators]
    $body edit separator
    $body configure -autoseparators 0
    try {
        $body mark set draftFileEnd $first
        $body mark gravity draftFileEnd right
        $body replace $first $last $content
        $body mark set insert draftFileEnd
    } finally {
        $body mark unset draftFileEnd
        $body configure -autoseparators $separators
        $body edit separator
    }
    $body tag remove sel 1.0 end
    # Native mark gravity records the insertion endpoint; do not calculate
    # a widget offset using Tcl character counts (supplementary Unicode).
    $body see insert
    draftEditorModified
    .draftEditor.status configure -text "Text file inserted"
    focus $body
    return 1
}
proc saveDraftCopy {} {
    if {![winfo exists .draftEditor.body]} {return 0}
    set generation $::draftEditorGeneration
    set text [.draftEditor.body get 1.0 end-1c]
    # Do not open a chooser for an invalid/oversized snapshot.
    if {[catch {::agent::draftFileBytes $text}]} {
        .draftEditor.status configure -text "Draft is not valid UTF-8 text within byte limit"
        return 0
    }
    set path [tk_getSaveFile -parent .draftEditor -title "Save draft copy to new file" \
        -defaultextension .txt -filetypes {{{Text files} {.txt}} {{All files} {*}}}]
    if {$path eq "" || ![draftEditorFileStillOpen $generation]} {return 0}
    # Explicit snapshot taken before chooser; subsequent local editing
    # cannot silently change what is saved. Never overwrite.
    if {[catch {::agent::writeNewDraftFile $path $text}]} {
        .draftEditor.status configure -text "Unable to save draft to a new file"
        return 0
    }
    .draftEditor.status configure -text "Draft copy saved"
    return 1
}
proc focusDraftEditor {} {
    if {[winfo exists .draftEditor.body]} {focus .draftEditor.body}
}
proc openDraftEditor {{scope current}} {
    if {$scope ni {current parked}} {return 0}
    if {[winfo exists .draftEditor]} {
        raise .draftEditor
        focusDraftEditor
        if {$::draftEditorScope ne $scope} {
            .draftEditor.status configure -text "Apply or discard this draft before opening another"
            return 0
        }
        return 1
    }
    if {$scope eq "parked"} {
        if {$::parkedPrompt eq {}} {
            .draftFeedback configure -text "No parked prompt"
            return 0
        }
        set original [lindex $::parkedPrompt 0]
        set revision $::parkedRevision
        set tooLarge "Parked prompt exceeds draft editor byte limit"
    } else {
        set original $::composerText
        set revision $::composerRevision
        set tooLarge "Current prompt exceeds draft editor byte limit"
    }
    if {[::agent::utf8Bytes $original] > [::agent::promptByteLimit]} {
        .draftFeedback configure -text $tooLarge
        return 0
    }
    incr ::draftEditorGeneration
    set ::draftEditorScope $scope
    set ::draftEditorRevision $revision
    set ::draftEditorOriginal $original
    set ::draftEditorQuery {}
    set ::draftEditorReplacement {}
    set ::draftEditorLongHistory 0
    set ::draftEditorUndoActive 0
    set ::draftEditorPagedLines {}
    set ::draftEditorPageLocation 1.0
    toplevel .draftEditor
    wm title .draftEditor [expr {$scope eq "parked" ? "Expanded parked draft" : "Expanded composer"}]
    wm transient .draftEditor .
    wm protocol .draftEditor WM_DELETE_WINDOW requestDraftEditorClose
    text .draftEditor.body -wrap word -width 70 -height 18 -undo 1 -maxundo 40 -autoseparators 1 \
        -yscrollcommand [list .draftEditor.scroll set] -xscrollcommand [list .draftEditor.hscroll set]
    ttk::scrollbar .draftEditor.scroll -orient vertical -command [list .draftEditor.body yview]
    ttk::scrollbar .draftEditor.hscroll -orient horizontal -command [list .draftEditor.body xview]
    grid .draftEditor.hscroll -row 1 -column 0 -columnspan 2 -sticky ew
    grid remove .draftEditor.hscroll
    ttk::frame .draftEditor.pages
    ttk::button .draftEditor.pages.prev -text "Previous part" -command [list stepDraftEditorPage -1]
    ttk::button .draftEditor.pages.next -text "Next part" -command [list stepDraftEditorPage 1]
    ttk::label .draftEditor.pages.label -text "" -wraplength 450
    grid .draftEditor.pages.prev .draftEditor.pages.next .draftEditor.pages.label -sticky w
    grid .draftEditor.pages -row 10 -column 0 -columnspan 3 -sticky ew
    grid remove .draftEditor.pages
    if {[draftEditorPageFallback]} {
        .draftEditor.body tag configure draftHidden -elide 1
        bind .draftEditor.body <<PrevChar>> {if {[draftEditorPageMove previous char 0]} break}
        bind .draftEditor.body <<NextChar>> {if {[draftEditorPageMove next char 0]} break}
        bind .draftEditor.body <<SelectPrevChar>> {if {[draftEditorPageMove previous char 1]} break}
        bind .draftEditor.body <<SelectNextChar>> {if {[draftEditorPageMove next char 1]} break}
        bind .draftEditor.body <<PrevWord>> {if {[draftEditorPageMove previous word 0]} break}
        bind .draftEditor.body <<NextWord>> {if {[draftEditorPageMove next word 0]} break}
        bind .draftEditor.body <<SelectPrevWord>> {if {[draftEditorPageMove previous word 1]} break}
        bind .draftEditor.body <<SelectNextWord>> {if {[draftEditorPageMove next word 1]} break}
        bind .draftEditor.body <Delete> {if {[draftEditorPageDelete next]} break}
        bind .draftEditor.body <BackSpace> {if {[draftEditorPageDelete previous]} break}
        bind .draftEditor.body <Meta-d> {if {[draftEditorPageDelete next word]} break}
        bind .draftEditor.body <Meta-BackSpace> {if {[draftEditorPageDelete previous word]} break}
        bind .draftEditor.body <Meta-Delete> {if {[draftEditorPageDelete previous word]} break}
    }
    if {[draftEditorLongLineFallback]} {
        trace add execution .draftEditor.body enter draftEditorWrapEnter
        trace add execution .draftEditor.body leave draftEditorWrapTrace
    }
    .draftEditor.body tag configure draftMatch -background #f6db75 -foreground black
    ttk::frame .draftEditor.find
    ttk::label .draftEditor.find.label -text Find
    ttk::entry .draftEditor.find.query -textvariable ::draftEditorQuery
    ttk::button .draftEditor.find.previous -text Previous -command [list findDraftEditor previous]
    ttk::button .draftEditor.find.next -text Next -command findDraftEditor
    ttk::label .draftEditor.find.status -text ""
    grid .draftEditor.find.label .draftEditor.find.query .draftEditor.find.previous .draftEditor.find.next .draftEditor.find.status -sticky ew
    grid columnconfigure .draftEditor.find 1 -weight 1
    ttk::frame .draftEditor.replace
    ttk::label .draftEditor.replace.label -text Replace
    ttk::entry .draftEditor.replace.value -textvariable ::draftEditorReplacement
    ttk::button .draftEditor.replace.current -text "Replace match" -command [list replaceDraftEditor current]
    ttk::button .draftEditor.replace.all -text "Replace all" -command [list replaceDraftEditor all]
    ttk::label .draftEditor.replace.status -text "" -wraplength 200
    grid .draftEditor.replace.label .draftEditor.replace.value .draftEditor.replace.current .draftEditor.replace.all .draftEditor.replace.status -sticky ew
    grid columnconfigure .draftEditor.replace 1 -weight 1
    ttk::frame .draftEditor.line
    ttk::label .draftEditor.line.label -text "Go to line"
    ttk::entry .draftEditor.line.number -width 9
    ttk::button .draftEditor.line.go -text Go -command goDraftEditorLine
    ttk::label .draftEditor.line.position -text ""
    ttk::label .draftEditor.line.feedback -text ""
    grid .draftEditor.line.label .draftEditor.line.number .draftEditor.line.go .draftEditor.line.position .draftEditor.line.feedback -sticky w
    ttk::frame .draftEditor.range
    foreach {field label} {first {Range first} last Last before Before} {
        ttk::label .draftEditor.range.l$field -text $label
        ttk::entry .draftEditor.range.$field -width 7
    }
    ttk::button .draftEditor.range.delete -text {Delete rows} -command [list editDraftEditorRange delete]
    ttk::button .draftEditor.range.move -text {Move rows} -command [list editDraftEditorRange move]
    ttk::button .draftEditor.range.copy -text {Copy rows} -command [list editDraftEditorRange copy]
    ttk::button .draftEditor.range.select -text {Select rows} -command [list extractDraftEditorRange select]
    ttk::button .draftEditor.range.save -text {Save rows...} -command [list extractDraftEditorRange save]
    ttk::button .draftEditor.range.replace -text {Replace in rows (exact)} -command [list editDraftEditorRange replace]
    ttk::combobox .draftEditor.range.orderMode -state readonly -width 12 -values {ascending descending reverse}
    .draftEditor.range.orderMode current 0
    ttk::button .draftEditor.range.order -text {Order rows} -command [list editDraftEditorRange order]
    ttk::combobox .draftEditor.range.eolMode -state readonly -width 6 -values {lf crlf}
    .draftEditor.range.eolMode current 0
    ttk::button .draftEditor.range.eol -text {Convert line endings} -command convertDraftEditorEol
    ttk::label .draftEditor.range.indentLabel -text {Width}
    ttk::combobox .draftEditor.range.indentWidth -state readonly -width 4 -values {1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16}
    .draftEditor.range.indentWidth set 4
    ttk::button .draftEditor.range.indent -text {Indent rows} -command [list editDraftEditorRange indent]
    ttk::button .draftEditor.range.unindent -text {Unindent rows} -command [list editDraftEditorRange unindent]
    ttk::button .draftEditor.range.trim -text {Trim trailing spaces/tabs} -command [list editDraftEditorRange trim]
    ttk::button .draftEditor.range.spaces -text {Leading tabs to spaces} -command [list editDraftEditorRange spaces]
    ttk::button .draftEditor.range.tabs -text {Leading spaces to tabs} -command [list editDraftEditorRange tabs]
    ttk::combobox .draftEditor.range.affixMode -state readonly -width 15 -values {add-prefix remove-prefix add-suffix remove-suffix}
    .draftEditor.range.affixMode current 0
    ttk::entry .draftEditor.range.affixText -width 20
    ttk::button .draftEditor.range.affix -text {Apply affix} -command [list editDraftEditorRange affix]
    ttk::combobox .draftEditor.range.reshapeMode -state readonly -width 15 -values {join split-lf split-crlf}
    .draftEditor.range.reshapeMode current 0
    ttk::entry .draftEditor.range.reshapeText -width 20
    ttk::button .draftEditor.range.reshape -text {Join / split} -command [list editDraftEditorRange reshape]
    ttk::combobox .draftEditor.range.filterMode -state readonly -width 10 -values {keep drop unique nonblank}
    .draftEditor.range.filterMode current 0
    ttk::entry .draftEditor.range.filterText -width 16
    ttk::button .draftEditor.range.filterPreview -text {Preview filter} -command [list editDraftEditorRange filter-preview]
    ttk::button .draftEditor.range.filter -text {Apply filter} -command [list editDraftEditorRange filter]
    ttk::label .draftEditor.range.rows -text ""
    ttk::label .draftEditor.range.feedback -text "" -wraplength 360
    grid .draftEditor.range.lfirst .draftEditor.range.first .draftEditor.range.llast .draftEditor.range.last .draftEditor.range.lbefore .draftEditor.range.before .draftEditor.range.delete .draftEditor.range.move -sticky w
    grid .draftEditor.range.rows -row 1 -column 0 -columnspan 4 -sticky w
    grid .draftEditor.range.copy -row 1 -column 4 -sticky w
    grid .draftEditor.range.feedback -row 1 -column 5 -columnspan 3 -sticky ew
    grid .draftEditor.range.select -row 2 -column 0 -columnspan 2 -sticky w
    grid .draftEditor.range.save -row 2 -column 2 -columnspan 2 -sticky w
    grid .draftEditor.range.replace -row 2 -column 4 -columnspan 4 -sticky w
    grid .draftEditor.range.orderMode -row 3 -column 0 -columnspan 3 -sticky w
    grid .draftEditor.range.order -row 3 -column 3 -columnspan 3 -sticky w
    grid .draftEditor.range.eolMode -row 4 -column 0 -columnspan 2 -sticky w
    grid .draftEditor.range.eol -row 4 -column 2 -columnspan 4 -sticky w
    grid .draftEditor.range.indentLabel -row 5 -column 0 -sticky w
    grid .draftEditor.range.indentWidth -row 5 -column 1 -sticky w
    grid .draftEditor.range.indent -row 5 -column 2 -columnspan 2 -sticky w
    grid .draftEditor.range.unindent -row 5 -column 4 -columnspan 3 -sticky w
    grid .draftEditor.range.trim -row 6 -column 0 -columnspan 4 -sticky w
    grid .draftEditor.range.spaces -row 7 -column 0 -columnspan 4 -sticky w
    grid .draftEditor.range.tabs -row 7 -column 4 -columnspan 4 -sticky w
    grid .draftEditor.range.affixMode -row 8 -column 0 -columnspan 3 -sticky w
    grid .draftEditor.range.affixText -row 8 -column 3 -columnspan 3 -sticky ew
    grid .draftEditor.range.affix -row 8 -column 6 -columnspan 2 -sticky w
    grid .draftEditor.range.reshapeMode -row 9 -column 0 -columnspan 3 -sticky w
    grid .draftEditor.range.reshapeText -row 9 -column 3 -columnspan 3 -sticky ew
    grid .draftEditor.range.reshape -row 9 -column 6 -columnspan 2 -sticky w
    grid .draftEditor.range.filterMode -row 10 -column 0 -columnspan 2 -sticky w
    grid .draftEditor.range.filterText -row 10 -column 2 -columnspan 2 -sticky ew
    grid .draftEditor.range.filterPreview -row 10 -column 4 -columnspan 2 -sticky w
    grid .draftEditor.range.filter -row 10 -column 6 -columnspan 2 -sticky w
    ttk::frame .draftEditor.files
    ttk::button .draftEditor.files.insert -text "Insert text file..." -command insertDraftFile
    ttk::button .draftEditor.files.save -text "Save draft copy..." -command saveDraftCopy
    ttk::button .draftEditor.files.review -text "Review changes" -command reviewDraftEditorChanges
    ttk::button .draftEditor.files.restore -text "Restore original" -command restoreDraftEditorOriginal
    pack .draftEditor.files.insert .draftEditor.files.save .draftEditor.files.review .draftEditor.files.restore -side left
    ttk::label .draftEditor.files.dirty -text ""
    pack .draftEditor.files.dirty -side right -padx 4
    ttk::label .draftEditor.budget -text ""
    ttk::label .draftEditor.status -text "" -wraplength 360
    ttk::button .draftEditor.apply -text [expr {$scope eq "parked" ? "Apply to parked draft" : "Apply"}] -command applyDraftEditor
    ttk::button .draftEditor.cancel -text "Discard edits" -command closeDraftEditor
    .draftEditor.body insert 1.0 $original
    .draftEditor.body edit reset
    .draftEditor.body edit modified 0
    grid .draftEditor.body -row 0 -column 0 -columnspan 2 -sticky nsew
    grid .draftEditor.scroll -row 0 -column 2 -sticky ns
    grid .draftEditor.find -row 2 -column 0 -columnspan 3 -sticky ew
    grid .draftEditor.replace -row 3 -column 0 -columnspan 3 -sticky ew
    grid .draftEditor.line -row 4 -column 0 -columnspan 3 -sticky ew
    grid .draftEditor.range -row 5 -column 0 -columnspan 3 -sticky ew
    grid .draftEditor.files -row 6 -column 0 -columnspan 3 -sticky ew
    grid .draftEditor.budget -row 7 -column 0 -columnspan 3 -sticky w
    grid .draftEditor.status -row 8 -column 0 -columnspan 3 -sticky ew
    grid .draftEditor.apply -row 9 -column 0 -sticky ew
    grid .draftEditor.cancel -row 9 -column 1 -sticky ew
    grid rowconfigure .draftEditor 0 -weight 1
    grid columnconfigure .draftEditor 0 -weight 1
    grid columnconfigure .draftEditor 1 -weight 1
    bind .draftEditor.body <<Modified>> {draftEditorModified}
    # Native class bindings move the insertion mark after widget bindings.
    # An idle update sees the actual post-event logical index.
    bind .draftEditor.body <KeyRelease> {after idle updateDraftEditorLine}
    bind .draftEditor.body <ButtonRelease-1> {after idle updateDraftEditorLine}
    bind .draftEditor.line.number <Return> {goDraftEditorLine; break}
    bind .draftEditor.body <Control-g> {focusDraftEditorLine; break}
    bind .draftEditor.find.query <Control-g> {focusDraftEditorLine; break}
    if {[tk windowingsystem] eq "aqua"} {
        bind .draftEditor.body <Command-g> {focusDraftEditorLine; break}
        bind .draftEditor.find.query <Command-g> {focusDraftEditorLine; break}
    }
    bind .draftEditor.find.query <Return> {findDraftEditor; break}
    bind .draftEditor.find.query <Shift-Return> {findDraftEditor previous; break}
    foreach widget {.draftEditor.body .draftEditor.find.query} {
        bind $widget <Control-f> {focusDraftEditorFind; break}
        if {[tk windowingsystem] eq "aqua"} {
            bind $widget <Command-f> {focusDraftEditorFind; break}
        }
        bind $widget <F3> {findDraftEditor; break}
        bind $widget <Shift-F3> {findDraftEditor previous; break}
    }
    # The body has the editor's close shortcut, not the native Text
    # class's Escape behavior. Widget bindings run before class bindings,
    # where a platform/input method may consume Escape (e.g. selection).
    # Keep the toplevel fallback for the other controls, so comboboxes
    # can still dismiss their own popup before closing the editor.
    bind .draftEditor.body <Escape> {requestDraftEditorClose; break}
    bind .draftEditor <Escape> {requestDraftEditorClose; break}
    bind .draftEditor <Destroy> {if {"%W" eq ".draftEditor"} {set ::draftEditorRevision {}; set ::draftEditorScope {}; set ::draftEditorOriginal {}}}
    updateDraftEditorBudget
    updateDraftEditorDirty
    updateDraftEditorLine
    after idle focusDraftEditor
    return 1
}
proc promptSnapshot {} {
    set first {}
    set last {}
    if {[.prompt selection present]} {
        set first [expr {$::composerPageStart+[.prompt index sel.first]}]
        set last [expr {$::composerPageStart+[.prompt index sel.last]}]
    }
    return [list $::composerText [expr {$::composerPageStart+[.prompt index insert]}] $first $last]
}
proc showPromptSnapshot {snapshot} {
    lassign $snapshot text cursor first last
    if {$cursor eq "end"} {set cursor [string length $text]}
    set cursor [::agent::composerSafeBoundary $text $cursor -1]
    cancelComposerPending
    composerStore $text
    lassign [::agent::composerCursorPage $text $cursor $first $last] start stop
    renderComposerPage $start $cursor $first $last
    focus .prompt
}
# Failed requests have an independent, bounded session-only recovery slot.
# Recovery never starts a request or overwrites either existing composer.
proc failedPromptAction {action} {
    global failedPrompt parkedPrompt
    if {$failedPrompt eq {}} {
        .draftFeedback configure -text "No failed prompt to recover"
        return 0
    }
    switch -- $action {
        restore {
            if {$::composerText ne {}} {
                .draftFeedback configure -text "Current prompt not empty; park failed prompt instead"
                return 0
            }
            showPromptSnapshot $failedPrompt
            set failedPrompt {}
            .draftFeedback configure -text "Failed prompt restored; Send is separate"
        }
        park {
            if {$parkedPrompt ne {}} {
                .draftFeedback configure -text "Parked prompt occupied; failed prompt retained"
                return 0
            }
            set parkedPrompt $failedPrompt
            set failedPrompt {}
            .draftFeedback configure -text "Failed prompt parked; Send is separate"
        }
        discard {
            set failedPrompt {}
            .draftFeedback configure -text "Failed prompt discarded"
        }
        default {return 0}
    }
    return 1
}
proc promptDraft {action} {
    global parkedPrompt
    set current [promptSnapshot]
    set text [lindex $current 0]
    switch -- $action {
        park {
            if {$parkedPrompt ne {}} {
                .draftFeedback configure -text "Already parked; use Swap"
            } elseif {$text eq ""} {
                .draftFeedback configure -text "No current prompt to park"
            } elseif {[::agent::utf8Bytes $text] > [::agent::promptByteLimit]} {
                .draftFeedback configure -text "Current prompt too large to park"
            } else {
                set parkedPrompt $current
                showPromptSnapshot [list {} 0 {} {}]
                .draftFeedback configure -text "Prompt parked"
            }
        }
        restore {
            if {$parkedPrompt eq {}} {
                .draftFeedback configure -text "No parked prompt"
            } elseif {$text ne ""} {
                .draftFeedback configure -text "Current prompt not empty; use Swap"
            } else {
                showPromptSnapshot $parkedPrompt
                set parkedPrompt {}
                .draftFeedback configure -text "Prompt restored"
            }
        }
        swap {
            if {$parkedPrompt eq {} || $text eq ""} {
                .draftFeedback configure -text "Swap needs both prompts"
            } elseif {[::agent::utf8Bytes $text] > [::agent::promptByteLimit]} {
                .draftFeedback configure -text "Current prompt too large to park"
            } else {
                set previous $parkedPrompt
                set parkedPrompt $current
                showPromptSnapshot $previous
                .draftFeedback configure -text "Prompts swapped; one parked"
            }
        }
        discard {
            set parkedPrompt {}
            .draftFeedback configure -text "No parked prompt"
        }
    }
}
# Session controls are explicit and local. The existing Clear transcript
# remains display-only; New session is the context reset.
proc updateGuiSessionStatus {} {
    if {$::sessionEnabled && [winfo exists .sessionBar.summary]} {
        .sessionBar.summary configure -text [::agent::session::summary $::sessionState]
        set label [string range $::model 0 [expr {[::agent::composerSafeBoundary $::model 48 -1]-1}]]
        if {$label ne $::model} {append label "\u2026"}
        wm title . "Agent (session) - $label"
        .sessionBar.discard configure -state [expr {$::channel eq {} ? "disabled" : "normal"}]
    }
}
proc newGuiSession {} {
    if {!$::sessionEnabled || $::channel ne {}} {return 0}
    set revision $::sessionRevision
    if {[dict get $::sessionState turns] &&
        [tk_messageBox -parent . -type yesno -icon question -default no -message "Start a new session? Save the current conversation first if needed."] ne "yes"} {return 0}
    if {![winfo exists .] || $::channel ne {} || $revision!=$::sessionRevision} {return 0}
    set ::sessionState [::agent::session::empty]
    incr ::sessionRevision
    closeGuiArchiveView
    clearTranscript
    updateGuiSessionStatus
    .status configure -text "New session (draft retained)"
    return 1
}
proc saveGuiSession {} {
    if {!$::sessionEnabled || $::channel ne {} || [dict get $::sessionState archive] eq {}} {return 0}
    set revision $::sessionRevision
    set path [tk_getSaveFile -parent . -title "Save private conversation archive" -defaultextension .agsess]
    if {$path eq {} || $::channel ne {} || $revision!=$::sessionRevision} {return 0}
    if {[catch {::agent::session::saveArchive $::sessionState $path}]} {
        .status configure -text "Session save refused or failed (new file only)";return 0
    }
    .status configure -text "Session archive saved (private conversation)"
    return 1
}
proc resumeGuiSession {} {
    if {!$::sessionEnabled || $::channel ne {} || [dict get $::sessionState turns]} {
        .status configure -text "Resume requires an empty session";return 0
    }
    set revision $::sessionRevision
    set path [tk_getOpenFile -parent . -title "Resume private conversation archive"]
    if {$path eq {} || $::channel ne {} || $revision!=$::sessionRevision} {return 0}
    if {[catch {
        set next [::agent::session::readArchive $::exe $::provider $::model $path]
        set rows [::agent::session::archiveTranscriptRows $next]
    }]} {
        .status configure -text "Resume refused (invalid archive or provider/model differs)";return 0
    }
    set ::sessionState $next
    incr ::sessionRevision
    closeGuiArchiveView
    restoreGuiArchiveRows $rows
    logText "Resumed [dict get $next turns] archived turns. Prior messages will be included in the next explicit Send.\n"
    updateGuiSessionStatus
    .status configure -text "Session resumed locally"
    return 1
}
# Restoring the local transcript uses the same bounded reading retention
# and outline metadata as new messages, without sending anything.
proc restoreGuiArchiveRows {rows} {
    clearTranscript
    set follow $::followTranscript
    set ::followTranscript 0
    try {
        foreach row $rows {lassign $row role text;logText $text $role}
    } finally {set ::followTranscript $follow}
    resetPendingTranscriptUpdates
    if {$follow} {scrollFollowingTranscript} else {.log yview moveto 0}
}
proc closeGuiArchiveView {} {
    set ::sessionArchiveView {}
    if {[winfo exists .sessionArchive]} {destroy .sessionArchive}
}
proc showGuiArchiveTurn {} {
    if {$::sessionArchiveView eq {} || ![winfo exists .sessionArchive]} {return 0}
    if {[catch {::agent::session::archiveMessageView $::sessionArchiveView $::sessionArchiveTurn $::sessionArchiveRole} view]} {
        .sessionArchive.feedback configure -text "Choose an existing turn";return 0
    }
    set ::contextPreviewScope archive
    set ::contextPreviewFile {}
    set ::contextPreviewResponseBytes 0
    set ::contextPreviewArchiveBytes [dict get $view bytes]
    set ::contextPreviewPages [dict get $view pages]
    set ::contextPreviewIndex 0
    incr ::contextPreviewRevision
    set kind [expr {[dict get $view kind] eq "escaped" ? " (escaped bytes)" : ""}]
    .contextPreview.title configure -text "Turn [dict get $view turn]: [dict get $view role]$kind"
    renderContextPreview
    if {!$::contextPreviewVisible} {toggleContextPreview}
    .sessionArchive.feedback configure -text "Turn [dict get $view turn] / [dict get $::sessionArchiveView turns]; [dict get $view bytes] bytes$kind"
    return 1
}
proc stepGuiArchiveTurn {delta} {
    if {![regexp {^[1-9][0-9]{0,2}$} $::sessionArchiveTurn]} {return 0}
    set next [expr {$::sessionArchiveTurn+$delta}]
    if {$next<1 || $next>[dict get $::sessionArchiveView turns]} {return 0}
    set ::sessionArchiveTurn $next
    return [showGuiArchiveTurn]
}
proc openGuiArchiveView {source} {
    if {!$::sessionEnabled || $::channel ne {}} {return 0}
    if {$source eq "file"} {
        set revision $::sessionRevision
        set path [tk_getOpenFile -parent . -title "Preview private conversation archive (read-only)"]
        if {$path eq {} || $::channel ne {} || $revision!=$::sessionRevision} {return 0}
        if {[catch {::agent::session::readArchive $::exe $::provider $::model $path} state]} {
            .status configure -text "Archive preview refused (invalid or provider/model differs)";return 0
        }
    } elseif {$source eq "current"} {
        set state $::sessionState
    } else {return 0}
    if {![dict get $state turns] || [catch {::agent::session::archiveIdentity $state} identity]} {
        .status configure -text "No archived turns available";return 0
    }
    set ::sessionArchiveView $state
    set ::sessionArchiveTurn 1
    set ::sessionArchiveRole user
    if {![winfo exists .sessionArchive]} {
        toplevel .sessionArchive
        wm title .sessionArchive "Session history (read-only)"
        wm transient .sessionArchive .
        wm protocol .sessionArchive WM_DELETE_WINDOW closeGuiArchiveView
        ttk::label .sessionArchive.identity -text ""
        ttk::label .sessionArchive.turnLabel -text Turn
        ttk::entry .sessionArchive.turn -textvariable ::sessionArchiveTurn -width 6
        ttk::radiobutton .sessionArchive.user -text User -variable ::sessionArchiveRole -value user -command showGuiArchiveTurn
        ttk::radiobutton .sessionArchive.assistant -text Assistant -variable ::sessionArchiveRole -value assistant -command showGuiArchiveTurn
        ttk::button .sessionArchive.previous -text Previous -command [list stepGuiArchiveTurn -1]
        ttk::button .sessionArchive.next -text Next -command [list stepGuiArchiveTurn 1]
        ttk::button .sessionArchive.show -text "Show in preview" -command showGuiArchiveTurn
        ttk::button .sessionArchive.close -text Close -command closeGuiArchiveView
        ttk::label .sessionArchive.feedback -text ""
        grid .sessionArchive.identity -row 0 -column 0 -columnspan 4 -sticky w
        grid .sessionArchive.turnLabel .sessionArchive.turn .sessionArchive.user .sessionArchive.assistant -row 1 -sticky w
        grid .sessionArchive.previous .sessionArchive.next .sessionArchive.show .sessionArchive.close -row 2 -sticky ew
        grid .sessionArchive.feedback -row 3 -column 0 -columnspan 4 -sticky w
        bind .sessionArchive.turn <Return> {showGuiArchiveTurn; break}
    }
    .sessionArchive.identity configure -text "[dict get $identity provider] / [dict get $identity model] | [dict get $identity turns] turns"
    raise .sessionArchive
    showGuiArchiveTurn
    return 1
}
proc openSessionModel {} {
    if {!$::sessionEnabled || $::channel ne {} || [dict get $::sessionState turns]} {
        .status configure -text "Choose model requires a new empty session";return 0
    }
    if {[winfo exists .sessionModel]} {raise .sessionModel;return 1}
    set ::sessionModelValue $::model
    toplevel .sessionModel
    wm title .sessionModel "Choose model (local)"
    wm transient .sessionModel .
    ttk::label .sessionModel.label -text "Exact model ID (no discovery request)"
    ttk::entry .sessionModel.entry -textvariable ::sessionModelValue
    ttk::button .sessionModel.apply -text Apply -command applyGuiSessionModel
    ttk::button .sessionModel.cancel -text Cancel -command [list destroy .sessionModel]
    ttk::label .sessionModel.feedback -text ""
    grid .sessionModel.label -row 0 -column 0 -columnspan 2 -sticky w
    grid .sessionModel.entry -row 1 -column 0 -columnspan 2 -sticky ew
    grid .sessionModel.feedback -row 2 -column 0 -columnspan 2 -sticky w
    grid .sessionModel.apply .sessionModel.cancel -row 3 -sticky ew
    grid columnconfigure .sessionModel 0 -weight 1
    focus .sessionModel.entry
    return 1
}
proc applyGuiSessionModel {} {
    if {![winfo exists .sessionModel]} {return 0}
    if {$::channel ne {} || [dict get $::sessionState turns]} {
        .sessionModel.feedback configure -text "Choose model requires a new empty session";return 0
    }
    if {![::agent::session::modelValid $::sessionModelValue]} {
        .sessionModel.feedback configure -text "Enter a nonempty model ID (up to 1024 UTF-8 bytes)";return 0
    }
    set ::model $::sessionModelValue
    set ::sessionState [::agent::session::empty]
    incr ::sessionRevision
    destroy .sessionModel
    updateGuiSessionStatus
    .status configure -text "Model selected locally: $::model"
    return 1
}
proc discardSessionResult {} {
    if {!$::sessionEnabled || $::channel eq {}} {return 0}
    # This discards the local pending result; it is not a claim that the
    # already dispatched remote provider request has been cancelled.
    finish 1 $::requestSerial $::channel
    .status configure -text "Pending result discarded; history unchanged"
    return 1
}
proc send {} {
    global exe provider url model channel output completed failedRequests rejected inFlightPrompt requestSerial
    if {$channel ne ""} return
    set prompt $::composerText
    if {$prompt eq ""} return
    if {$prompt eq "/help"} {
        clearPromptModel
        logText "Local commands: /help, /status\n"
        if {$::sessionEnabled} {
            logText "Session mode: explicit Send retains complete turns; use Session menu for New/Save/Resume/model.\n"
        } else {
            logText "Each ordinary prompt starts an independent request; this frontend does not keep conversation history.\n"
        }
        return
    }
    if {$::sessionEnabled && [string match /session-* $prompt]} {
        .status configure -text "Use Session menu for local session controls"
        return
    }
    if {$prompt eq "/status"} {
        clearPromptModel
        logText "[::agent::sessionCounts $completed $failedRequests $rejected]\n"
        if {$::sessionEnabled} {logText "[::agent::session::summary $::sessionState]\n"}
        return
    }
    if {[::agent::utf8Bytes $prompt] > [::agent::promptByteLimit]} {
        incr rejected
        .status configure -text "Prompt too large"
        return
    }
    set snapshot [promptSnapshot]
    if {$::sessionEnabled} {
        if {[catch {::agent::session::openTurn [list $exe $provider $url $model] $::sessionState $prompt} launched]} {
            incr failedRequests
            .status configure -text "Unable to start native session"
            return
        }
        lassign $launched ch ::sessionInputPath
    } elseif {[catch {::agent::openUtf8Pipe [list $exe $provider $url $model] $prompt} ch]} {
        incr failedRequests
        .status configure -text "Unable to start agent"
        return
    }
    set channel $ch
    set inFlightPrompt $snapshot
    incr requestSerial
    set output ""
    if {$::sessionEnabled} {
        fconfigure $ch -blocking 0 -translation binary
        updateGuiSessionStatus
    } else {
        fconfigure $ch -blocking 0 -encoding utf-8 -translation lf
    }
    clearPromptModel
    .send configure -state disabled
    .clear configure -state disabled
    .status configure -text Working
    logText "You: $prompt\n" Prompt
    fileevent $ch readable [list receive $requestSerial $ch]
}
proc receive {serial expected} {
    global channel output outputLimit requestSerial
    if {$channel eq {} || $serial != $requestSerial || $expected ne $channel} return
    if {[catch {read $channel 4096} chunk]} {
        finish 1 $serial $expected
        return
    }
    if {$::sessionEnabled ? [string length $output]+[string length $chunk]>$::agent::session::frameLimit :
        [::agent::utf8Bytes "$output$chunk"] > $outputLimit} {
        finish 1 $serial $expected
        return
    }
    append output $chunk
    if {[eof $channel]} {finish 0 $serial $expected}
}
proc finish {failed {serial {}} {expected {}}} {
    global channel output completed failedRequests inFlightPrompt failedPrompt requestSerial
    # Captured serial and channel distinguish queued callbacks even if Tcl
    # subsequently reuses a channel's name. Argument-free completion is
    # retained only for the existing deterministic test entry point.
    if {$channel eq {} || ($serial ne {} && ($serial != $requestSerial || $expected ne $channel))} return
    set snapshot $inFlightPrompt
    set inFlightPrompt {}
    fileevent $channel readable {}
    # On a read failure do not wait synchronously for the child.
    if {!$failed} {fconfigure $channel -blocking 1}
    if {[catch {close $channel}]} {set failed 1}
    set channel ""
    if {$::sessionEnabled} {
        ::agent::session::cleanupInput $::sessionInputPath
        set ::sessionInputPath {}
        if {!$failed} {
            if {[catch {::agent::session::validateTurn $::sessionState [lindex $snapshot 0] [::agent::session::parse $output]} next]} {
                set failed 1
            } else {
                set ::sessionState $next
                incr ::sessionRevision
                set output [dict get $next reply]
            }
        }
        updateGuiSessionStatus
    }
    if {$failed} {
        incr failedRequests
        .status configure -text "Request failed"
        if {$snapshot ne {}} {
            set replaced [expr {$failedPrompt ne {}}]
            set failedPrompt $snapshot
            .draftFeedback configure -text [expr {$replaced ? "Latest failed prompt saved (replaced older); use Draft menu" : "Failed prompt saved; use Draft menu"}]
        }
    } else {
        incr completed
        logText [::agent::withFinalNewline "Agent: $output"] Response
        observeCompletedResponse $output
        .status configure -text Ready
    }
    set output ""
    .send configure -state normal
    .clear configure -state normal
}
proc quit {} {
    global channel
    if {$channel ne ""} {
        .status configure -text "Wait for active request"
        return
    }
    if {[draftEditorDirty]} {
        requestDraftEditorClose
        .status configure -text "Apply or discard expanded draft before quitting"
        return
    }
    destroy .
}
trace add variable transcriptQuery write transcriptQueryChanged
trace add variable draftEditorQuery write resetDraftEditorFind
trace add variable draftEditorReplacement write resetDraftEditorReplacement
trace add variable composerText write scheduleComposerBudget
trace add variable composerText write noteComposerRevision
trace add variable parkedPrompt write scheduleComposerBudget
trace add variable parkedPrompt write noteParkedRevision
trace add variable composerText write [list invalidateDraftPreview current]
trace add variable composerText write composerModelChanged
.prompt configure -validatecommand [list validateComposerEdit %P %d %i %S] -validate key
trace add execution .prompt leave composerNativeEditLeave
trace add variable parkedPrompt write [list invalidateDraftPreview parked]
scheduleComposerBudget
bind .prompt <Return> {send}
bind .search.query <Return> {findTranscript; break}
bind .search.query <Shift-Return> {findTranscript previous; break}
bind .search.query <Escape> {if {$::compactLayout} {hideCompactSearch; break}}
# Widget-level bindings run before Tk class text editing bindings. These
# shortcuts are local navigation only, not request submission.
foreach widget {.log .prompt .search.query} {
    bind $widget <Control-f> {focusTranscriptSearch; break}
    if {[tk windowingsystem] eq "aqua"} {
        bind $widget <Command-f> {focusTranscriptSearch; break}
    }
    bind $widget <F3> {findTranscript; break}
    bind $widget <Shift-F3> {findTranscript previous; break}
}
# Transcript-only shortcuts do not override the editable prompt or search.
bind .log <Control-a> {selectTranscript; break}
bind .log <Control-c> {copyTranscript selection; break}
bind .log <Escape> {clearTranscriptSelection; break}
# Let Tk itself perform native wheel/page movement; these widget bindings
# only pause following and do not consume the event. Horizontal wheel
# gestures are not a request to stop following vertical output.
foreach event {<MouseWheel> <Prior> <Next>} {
    bind .log $event {pauseTranscriptFollow}
}
foreach event {<Shift-MouseWheel> <Control-Prior> <Control-Next>} {
    bind .log $event {# Horizontal scrolling leaves the follow preference unchanged.}
}
if {[tk windowingsystem] eq "x11"} {
    foreach event {<Button-4> <Button-5>} {
        bind .log $event {pauseTranscriptFollow}
    }
    foreach event {<Shift-Button-4> <Shift-Button-5>} {
        bind .log $event {# Horizontal scrolling leaves the follow preference unchanged.}
    }
}
# Collapse/restore tools from any widget; zoom shortcuts remain available
# while the optional font bar is hidden, and do not edit an entry.
bind . <F5> {toggleContextPreview; break}
bind . <F6> {toggleCompactReadingLayout; break}
bind . <F8> {toggleTranscriptTools; break}
foreach {key action} {plus larger equal larger minus smaller 0 reset} {
    bind .log <Control-KeyPress-$key> "zoomTranscript $action; break"
    if {[tk windowingsystem] eq "aqua"} {
        bind .log <Command-KeyPress-$key> "zoomTranscript $action; break"
    }
}
bind .log <Control-Home> {navigateTranscript oldest; break}
bind .log <Control-End> {navigateTranscript latest; break}
if {[tk windowingsystem] eq "aqua"} {
    bind .log <Command-a> {selectTranscript; break}
    bind .log <Command-c> {copyTranscript selection; break}
}
wm protocol . WM_DELETE_WINDOW quit
bind . <Destroy> +[list ::agent::appearance::window_destroyed %W]
applyReadingPalette
updateGuiSessionStatus
focus .prompt
# tclsh, unlike wish, must keep the GUI open after the script returns.
if {$::agentNativeUiWait && [winfo exists .]} {tkwait window .}
