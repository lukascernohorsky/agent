# SPDX-License-Identifier: Apache-2.0
# Agent GUI adapter: monitor never touches transcript content or selection.
source -encoding utf-8 [file join [file dirname [info script]] nativeui appearance.tcl]
namespace eval ::agent::appearance {
    variable current {}
    variable activeProfile {}
    variable lastDesktop {}
    variable settingsValues {}
    variable monitorTimer {}
    variable generation 0
    variable effectiveMode System
}
proc ::agent::appearance::query {args} {::nativeui::appearance::query {*}$args}
proc ::agent::appearance::probe_plan {} {
    ::nativeui::appearance::probe_plan [tk windowingsystem] [ttk::style theme names] [array get ::env] ::nativeui::cursor::executable
}
proc ::agent::appearance::remember_values {plan newValues} {
    variable lastDesktop
    variable settingsValues
    lassign [::nativeui::appearance::remember_values $lastDesktop $settingsValues $plan $newValues] lastDesktop settingsValues next
    # Evidence becoming available is itself a change (a light fallback
    # palette and a successful light reading otherwise compare equally).
    set mode System
    if {[dict exists $settingsValues theme] || [dict exists $settingsValues scheme]} {
        set mode [expr {[lindex [dict get $next palette] 0] eq "#242424" ? "Dark" : "Light"}]
    }
    dict set next readingMode $mode
    return $next
}
proc ::agent::appearance::monitor_enabled {} {
    expr {$::readingPaletteMode eq "System" && [winfo exists .]}
}
proc ::agent::appearance::stop_monitor {} {::nativeui::appearance::stop_monitor ::agent::appearance}
proc ::agent::appearance::schedule_monitor {{delay 8000}} {::nativeui::appearance::schedule_monitor ::agent::appearance $delay}
proc ::agent::appearance::monitor_begin {epoch} {::nativeui::appearance::monitor_begin ::agent::appearance $epoch}
proc ::agent::appearance::monitor_step {epoch plan remaining values} {
    ::nativeui::appearance::monitor_step ::agent::appearance $epoch $plan $remaining $values
}
proc ::agent::appearance::monitor_changed {next} {
    variable activeProfile
    variable effectiveMode
    set previous [expr {$activeProfile eq {} ? {} : [dict get $activeProfile fontSpec]}]
    set fontSpec [dict get $next fontSpec]
    if {[::nativeui::appearance::apply_named_fonts $fontSpec $previous]} {
        # The transcript owns a separate zoomable font. Follow the new
        # family and baseline without resetting the user's zoom.
        if {[info exists ::transcriptBaseSize] && "AgentTranscriptFont" in [font names]} {
            lassign $fontSpec family size
            set currentSize [font configure AgentTranscriptFont -size]
            set zoomed [::nativeui::appearance::rebase_zoom $::transcriptBaseSize $currentSize $size 8 36]
            font configure AgentTranscriptFont -family $family -size $zoomed
            set ::transcriptBaseSize $size
        }
    }
    set activeProfile $next
    # Without successful color evidence keep actual Tk defaults.
    set mode [dict get $next readingMode]
    if {$mode ne $effectiveMode} {
        set effectiveMode $mode
        ::applyReadingPalette
    }
    schedule_monitor
}
proc ::agent::appearance::sync_mode {} {
    variable current
    if {$current eq $::readingPaletteMode} {return}
    stop_monitor
    set current $::readingPaletteMode
    if {$current eq "System"} {schedule_monitor 0}
}
proc ::agent::appearance::window_destroyed {window} {
    if {$window eq "."} {stop_monitor}
}
