# SPDX-License-Identifier: Apache-2.0
# Shared GUI-only cursor bootstrap. This file must remain byte-identical
# in IDE's library/nativeui and Agent's ui/nativeui (version 0.1).
namespace eval ::nativeui::cursor {
    variable moduleDir [file dirname [file normalize [info script]]]
    variable nativeBound
    if {![info exists nativeBound]} {set nativeBound 0}
}
proc ::nativeui::cursor::desktop {environment} {
    foreach key {XDG_CURRENT_DESKTOP DESKTOP_SESSION} {
        if {![dict exists $environment $key]} {continue}
        set hint [string tolower [dict get $environment $key]]
        foreach token [regexp -all -inline {[[:alnum:]_-]+} $hint] {
            if {$token in {xfce xfce4 xubuntu}} {return xfce}
            if {$token in {gnome gnome-classic ubuntu}} {return gnome}
            if {$token in {kde plasma plasma5 plasma6 plasmax11 plasmawayland}} {return kde}
        }
    }
    return {}
}
# Require an ordinary absolute executable and an optional compatible timeout
# utility. No unbounded desktop-settings subprocess or command from data.
proc ::nativeui::cursor::executable {name} {
    set path [auto_execok $name]
    if {[llength $path] != 1 || [file pathtype [lindex $path 0]] ne "absolute"} {return {}}
    return [lindex $path 0]
}
proc ::nativeui::cursor::query {name args} {
    set tool [executable $name]
    if {$tool eq {}} {return {}}
    set timer [executable timeout]
    if {$timer eq {}} {set timer [executable gtimeout]}
    if {$timer eq {}} {return {}}
    # GNU and BSD timeout support decimal seconds and a kill grace period.
    # An incompatible implementation fails closed. Bound the captured
    # value as well; close checks the real status, including timeout.
    if {[catch {
        set fd [open [list | $timer -k 0.1 0.35 $tool {*}$args 2>/dev/null] r]
        try {
            fconfigure $fd -encoding utf-8
            set value [read $fd 257]
        } finally {
            close $fd
        }
    }] || [string length $value] > 256} {return {}}
    return [string trim $value]
}
proc ::nativeui::cursor::validTheme {value quoted} {
    if {$quoted} {
        # gsettings prints a GVariant string literal; accept simple names
        # only, never evaluate or interpret escaped command text.
        if {![regexp {^'(.*)'$} $value -> value]} {return {}}
    }
    if {![regexp {^[[:alnum:]_][[:alnum:]_. +()-]{0,127}$} $value]} {return {}}
    return $value
}
proc ::nativeui::cursor::validSize {value} {
    # Zero is an automatic/default size, not a concrete Xcursor hint.
    if {![regexp {^[1-9][0-9]{0,3}$} $value] || $value > 1024} {return {}}
    return $value
}
# Return only additional, validated process-local Xcursor hints. Do not
# overwrite an explicitly supplied environment value (including empty).
proc ::nativeui::cursor::hints {platform os environment} {
    set result {}
    if {$platform ne "unix" || $os ni {Linux FreeBSD NetBSD OpenBSD DragonFly} ||
        ![dict exists $environment DISPLAY] || [dict get $environment DISPLAY] eq {}} {return $result}
    if {[dict exists $environment XCURSOR_THEME] && [dict exists $environment XCURSOR_SIZE]} {
        return $result
    }
    set desktop [desktop $environment]
    set quoted 0
    switch -- $desktop {
        xfce {
            set theme [list xfconf-query -c xsettings -p /Gtk/CursorThemeName]
            set size [list xfconf-query -c xsettings -p /Gtk/CursorThemeSize]
        }
        gnome {
            set schema org.gnome.desktop.interface
            set theme [list gsettings get $schema cursor-theme]
            set size [list gsettings get $schema cursor-size]
            set quoted 1
        }
        kde {
            set reader {}
            if {[dict exists $environment KDE_SESSION_VERSION]} {
                set version [dict get $environment KDE_SESSION_VERSION]
                if {$version in {5 6} && [executable kreadconfig$version] ne {}} {
                    set reader kreadconfig$version
                }
            }
            if {$reader eq {}} {
                foreach name {kreadconfig6 kreadconfig5} {
                    if {[executable $name] ne {}} {set reader $name; break}
                }
            }
            if {$reader eq {}} {return $result}
            set theme [list $reader --file kcminputrc --group Mouse --key cursorTheme]
            set size [list $reader --file kcminputrc --group Mouse --key cursorSize]
        }
        default {return $result}
    }
    if {![dict exists $environment XCURSOR_THEME]} {
        set value [validTheme [query {*}$theme] $quoted]
        if {$value ne {}} {dict set result XCURSOR_THEME $value}
    }
    if {![dict exists $environment XCURSOR_SIZE]} {
        set value [validSize [query {*}$size]]
        if {$value ne {}} {dict set result XCURSOR_SIZE $value}
    }
    return $result
}
# Call in the GUI entry point before initializing Tk. Direct wish already
# initialized Tk; changing hints at that point would be misleading.
proc ::nativeui::cursor::preflight {} {
    if {[package provide Tk] ne {}} {return {}}
    set result [hints $::tcl_platform(platform) $::tcl_platform(os) [array get ::env]]
    dict for {key value} $result {
        if {![info exists ::env($key)]} {set ::env($key) $value}
    }
    return $result
}
# Call immediately after Tk initialization, before application widgets or
# dialogs map. Default to the inherited system pointer, not a named X11
# glyph. Low database priority preserves user settings, explicit widget
# cursors and native Text/Entry/resize/busy/drag roles. Never set options
# on descendants and never intercept Tk's native dialog implementation.
proc ::nativeui::cursor::initWindows {} {
    option add *Toplevel.cursor {} widgetDefault
    # Tk has already created the root. Only normalize a concrete toolkit
    # default when no user cursor resource or explicit choice is present.
    set spec [. configure -cursor]
    if {[lindex $spec 4] ne {} && [lindex $spec 4] eq [lindex $spec 3] &&
        [option get . cursor Cursor] eq {}} {
        . configure -cursor {}
    }
    init_native
}
# Apply only to an actual inherited root/toplevel cursor. Never touch
# children, concrete cursor resources, explicit roles or busy overlays.
proc ::nativeui::cursor::apply_native {window} {
    if {![llength [info commands ::nativeui::cursor::native_apply_x11]]} {return 0}
    if {[catch {
        if {![winfo exists $window] || [winfo toplevel $window] ne $window ||
            [$window cget -cursor] ne {} || [option get $window cursor Cursor] ne {}} {return 0}
        if {![catch {tk busy status $window} busy] && $busy} {return 0}
        ::nativeui::cursor::native_apply_x11 $window
    } result]} {return 0}
    return $result
}
# An optional module is loaded only from this shipped package directory,
# never through auto_path or a caller-selected library name. Tk native
# dialogs and platforms other than X11 keep their ordinary cursors.
proc ::nativeui::cursor::init_native {} {
    variable moduleDir
    variable nativeBound
    if {[tk windowingsystem] ne "x11"} {return 0}
    if {![llength [info commands ::nativeui::cursor::native_apply_x11]]} {
        set module [file join $moduleDir nativecursor[info sharedlibextension]]
        if {![file isfile $module] || [catch {load $module Nativecursor}]} {return 0}
    }
    if {!$nativeBound} {
        bind all <Map> +[list ::nativeui::cursor::apply_native %W]
        bind all <Enter> +[list ::nativeui::cursor::apply_native %W]
        set nativeBound 1
    }
    # The root already exists; the bridge can set its native client-window
    # cursor before mapping, then apply to later dialogs at Map/Enter.
    return [apply_native .]
}
package provide nativeui::cursor 0.1
