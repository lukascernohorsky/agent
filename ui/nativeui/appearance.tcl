# SPDX-License-Identifier: Apache-2.0
# Shared UI-only appearance sampling and lifecycle. Identical source in
# IDE/library/nativeui and Agent/ui/nativeui. No Tk or subprocess on load.
namespace eval ::nativeui::appearance {}
# Read only the current user's application color preference. Tcl's
# optional native registry package needs no process launch; never write
# the registry, and keep the toolkit fallback when it is unavailable.
proc ::nativeui::appearance::windows_scheme_value {value} {
    switch -- $value {
        0 {return prefer-dark}
        1 {return prefer-light}
        default {return {}}
    }
}
proc ::nativeui::appearance::windows_scheme {} {
    if {$::tcl_platform(platform) ne "windows"} {return {}}
    if {[catch {
        package require registry
        ::registry get {HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize} AppsUseLightTheme
    } value]} {return {}}
    return [windows_scheme_value $value]
}
proc ::nativeui::appearance::query {args} {
    if {$args eq {windows-application-color-scheme}} {return [windows_scheme]}
    return [string trim [::nativeui::cursor::query {*}$args] "'\" \n\r"]
}
proc ::nativeui::appearance::probe_plan {ws themes environment executable} {
    set nativeTheme clam
    set desktop generic
    set probes {}
    set hint {}
    foreach key {XDG_CURRENT_DESKTOP DESKTOP_SESSION} {
        if {[dict exists $environment $key]} {append hint " " [string tolower [dict get $environment $key]]}
    }
    set accent #3574c5
    switch -- $ws {
        win32 {
            set desktop windows
            dict set probes scheme {windows-application-color-scheme}
            foreach theme {vista xpnative winnative} {
                if {$theme in $themes} {set nativeTheme $theme; break}
            }
        }
        aqua {set desktop macos; if {"aqua" in $themes} {set nativeTheme aqua}}
        x11 {
            if {[regexp {xfce} $hint]} {
                set desktop xfce
                dict set probes theme {xfconf-query -c xsettings -p /Net/ThemeName}
                dict set probes font {xfconf-query -c xsettings -p /Gtk/FontName}
                set accent #3584e4
            } elseif {[regexp {kde|plasma|lxqt} $hint]} {
                set desktop qt
                foreach version {6 5} {
                    set reader kreadconfig$version
                    if {[{*}$executable $reader] ne {}} {
                        dict set probes scheme$version [list $reader --file kdeglobals --group General --key ColorScheme]
                    }
                }
                set accent #3daee9
            } elseif {[regexp {gnome|cinnamon|mate} $hint]} {
                set desktop gtk
                dict set probes scheme {gsettings get org.gnome.desktop.interface color-scheme}
                dict set probes theme {gsettings get org.gnome.desktop.interface gtk-theme}
                dict set probes font {gsettings get org.gnome.desktop.interface font-name}
                set accent #3584e4
            }
        }
    }
    return [dict create desktop $desktop nativeTheme $nativeTheme accent $accent probes $probes]
}
proc ::nativeui::appearance::profile {plan values} {
    set dark 0
    foreach key {theme scheme} {
        if {[dict exists $values $key] && [string match -nocase *dark* [dict get $values $key]]} {set dark 1}
    }
    set accent [dict get $plan accent]
    if {$dark} {
        set palette [list #242424 #303030 #414141 #eeeeee $accent]
    } else {
        set palette [list #ffffff #f0f0f0 #e0e0e0 #202020 $accent]
    }
    set fontSpec {}
    if {[dict exists $values font] && [regexp {^(.+) ([1-9][0-9]?)$} [dict get $values font] -> family size] && $size >= 6 && $size <= 48} {
        set fontSpec [list $family $size]
    }
    return [dict create desktop [dict get $plan desktop] nativeTheme [dict get $plan nativeTheme] palette $palette fontSpec $fontSpec]
}
proc ::nativeui::appearance::remember_values {lastDesktop settingsValues plan newValues} {
    if {$lastDesktop ne [dict get $plan desktop]} {set settingsValues {}}
    set lastDesktop [dict get $plan desktop]
    # A failed/missing probe is not evidence that a running desktop changed
    # themes; retain the last successful value for each setting.
    # A successful KDE 6 read has precedence; fall back to KDE 5 only
    # when the current 6 read is empty/unavailable.
    foreach key {scheme6 scheme5} {
        if {[dict exists $newValues $key] && [dict get $newValues $key] ne {}} {
            dict set newValues scheme [dict get $newValues $key]
            break
        }
    }
    dict for {key value} $newValues {
        if {$key in {scheme6 scheme5}} {continue}
        if {$value eq {}} {continue}
        if {$key eq "font" && (![regexp {^(.+) ([1-9][0-9]?)$} $value -> family size] || $size < 6 || $size > 48)} {continue}
        dict set settingsValues $key $value
    }
    return [list $lastDesktop $settingsValues [profile $plan $settingsValues]]
}
# Adapter namespace contract: generation, monitorTimer, activeProfile,
# monitor_enabled, probe_plan, query, remember_values and monitor_changed.
# Shared lifecycle keeps exactly one cancellable timer. Adapter callbacks
# own GUI state and rendering, never the common module.
proc ::nativeui::appearance::stop_monitor {adapter} {
    upvar #0 ${adapter}::monitorTimer monitorTimer ${adapter}::generation generation
    incr generation
    if {$monitorTimer ne {}} {after cancel $monitorTimer; set monitorTimer {}}
}
proc ::nativeui::appearance::schedule_monitor {adapter {delay 8000}} {
    upvar #0 ${adapter}::monitorTimer monitorTimer ${adapter}::generation generation
    if {$monitorTimer ne {} || ![${adapter}::monitor_enabled]} {return}
    if {[dict size [dict get [${adapter}::probe_plan] probes]] == 0} {return}
    set monitorTimer [after $delay [list ${adapter}::monitor_begin $generation]]
}
proc ::nativeui::appearance::monitor_begin {adapter epoch} {
    upvar #0 ${adapter}::monitorTimer monitorTimer ${adapter}::generation generation
    if {$epoch != $generation} {return}
    set monitorTimer {}
    if {![${adapter}::monitor_enabled]} {return}
    set plan [${adapter}::probe_plan]
    monitor_step $adapter $epoch $plan [dict keys [dict get $plan probes]] {}
}
proc ::nativeui::appearance::monitor_step {adapter epoch plan remaining values} {
    upvar #0 ${adapter}::monitorTimer monitorTimer ${adapter}::generation generation ${adapter}::activeProfile activeProfile
    if {$epoch != $generation} {return}
    set monitorTimer {}
    if {![${adapter}::monitor_enabled]} {return}
    if {[llength $remaining]} {
        set key [lindex $remaining 0]
        dict set values $key [${adapter}::query {*}[dict get $plan probes $key]]
        set monitorTimer [after 25 [list ${adapter}::monitor_step $epoch $plan [lrange $remaining 1 end] $values]]
        return
    }
    set next [${adapter}::remember_values $plan $values]
    if {$next ne $activeProfile} {${adapter}::monitor_changed $next} else {schedule_monitor $adapter}
}
# Update only Tk's semantic UI font roles, not code/editor or user-owned
# content fonts. A missing setting or unchanged snapshot is not a request
# to reset toolkit defaults or user-specific font choices.
proc ::nativeui::appearance::apply_named_fonts {fontSpec previousFontSpec} {
    if {$fontSpec eq {} || $fontSpec eq $previousFontSpec} {return 0}
    lassign $fontSpec family size
    set names [font names]
    foreach named {TkDefaultFont TkTextFont TkMenuFont TkHeadingFont TkCaptionFont TkSmallCaptionFont TkIconFont TkTooltipFont} {
        if {$named in $names} {font configure $named -family $family -size $size}
    }
    return 1
}
# Preserve a content font's zoom when the system baseline changes. Keep
# the exact signed point/pixel offset within the same unit; if units
# change, preserve the relative scale instead. The caller supplies its
# existing zoom limits, expanded to include the new baseline.
proc ::nativeui::appearance::rebase_zoom {oldBase current newBase lower upper} {
    if {$oldBase == 0 || $current == 0} {return $newBase}
    set base [expr {abs($newBase)}]
    if {($oldBase < 0) == ($newBase < 0)} {
        set size [expr {$base + abs($current) - abs($oldBase)}]
    } else {
        set old [expr {abs($oldBase)}]
        set size [expr {($base * abs($current) + $old/2) / $old}]
    }
    set size [expr {max(min($lower,$base), min(max($upper,$base),$size))}]
    return [expr {$newBase < 0 ? -$size : $size}]
}
# Size fallback vector icons from Tk's measured pixels per typographic
# point. Keep the 96-DPI design at smaller/invalid scales and cap growth
# to four times the original size. No platform settings or Tk state change.
proc ::nativeui::appearance::icon_extent {base scaling} {
    if {![string is integer -strict $base] || $base < 1 || $base > 64} {error "Invalid icon baseline"}
    if {![string is double -strict $scaling] || [catch {expr {$scaling > 0 && $scaling < 1000}} valid] || !$valid} {
        return $base
    }
    return [expr {int(round($base * max(1.0,min(4.0,0.75*$scaling))))}]
}
# Original rectangle coordinates are integer boundaries on a known grid.
# Round boundaries consistently so adjacent rectangles stay adjacent.
proc ::nativeui::appearance::icon_rectangle {base extent rect} {
    return [lmap coordinate $rect {expr {($coordinate*$extent+$base/2)/$base}}]
}
package provide nativeui::appearance 0.1
