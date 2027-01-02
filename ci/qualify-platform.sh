#!/bin/sh
# Native qualification only; use the exact checkout validated by the workflow.
set -eu
[ "$#" -eq 4 ] || { echo "Usage: $0 OS MAKE TCLSH TCL_MAJOR" >&2; exit 2; }
platform=$1
maker=$2
tclsh=$3
major=$4
case "$major" in any|8|9) ;; *) exit 2;; esac
export AGENT_EXPECT_TCL_MAJOR="$major"
case "$platform" in
  Linux|FreeBSD|NetBSD|OpenBSD|Darwin|Windows) ;;
  *) echo "Unexpected platform: $platform" >&2; exit 2 ;;
esac
export AGENT_EXPECT_PLATFORM="$platform"
# A minimal container may start Tcl 8.6 in ISO-8859-1 even though every
# repository fixture is UTF-8. Keep an existing UTF-8 interpreter locale;
# otherwise select a native locale and confirm it with that exact Tcl.
if [ "$platform" != Windows ]; then
    encoding_probe='puts [encoding system]'
    observed="$(printf '%s\n' "$encoding_probe" | "$tclsh")"
    if [ "$observed" != utf-8 ]; then
        selected_locale=
        for candidate in C.UTF-8 C.utf8 en_US.UTF-8 en_US.utf8; do
            codeset="$(LC_ALL="$candidate" LANG="$candidate" locale charmap 2>/dev/null)" || continue
            case "$codeset" in UTF-8|utf-8|UTF8|utf8) ;; *) continue;; esac
            encoding="$(printf '%s\n' "$encoding_probe" | LC_ALL="$candidate" LANG="$candidate" "$tclsh")" || continue
            if [ "$encoding" = utf-8 ]; then selected_locale="$candidate"; break; fi
        done
        [ -n "$selected_locale" ] || { echo "No verified native UTF-8 locale for Tcl" >&2; exit 1; }
        export LANG="$selected_locale" LC_ALL="$selected_locale"
    fi
    echo "Native qualification locale: LANG=${LANG-} LC_ALL=${LC_ALL-}"
fi
"$tclsh" <<'TCL'
set actual $::tcl_platform(os)
if {$::tcl_platform(platform) eq "windows"} {set actual Windows}
puts "Native Tcl [info patchlevel] / $actual / $::tcl_platform(machine) / encoding [encoding system]"
if {$::tcl_platform(platform) ne "windows" && [encoding system] ne "utf-8"} {puts stderr "UTF-8 qualification encoding required"; exit 1}
if {$actual ne $::env(AGENT_EXPECT_PLATFORM)} {puts stderr "Wrong native platform: $actual"; exit 1}
set expected $::env(AGENT_EXPECT_TCL_MAJOR)
if {$expected ne "any" && [lindex [split [info patchlevel] .] 0] ne $expected} {puts stderr "Wrong native Tcl family"; exit 1}
TCL
uname -a
${CC:-cc} --version
"$maker" --version 2>/dev/null || "$maker" -V MAKE_VERSION 2>/dev/null || :
pkg-config --modversion libcurl
export CFLAGS='-O2 -Werror'
stage="$(mktemp -d /tmp/agent-platform.XXXXXX)"
root="$PWD"
case "$platform" in
  Windows)
    # Native Tcl expects Windows paths; do not rely on MSYS argv inference.
    stage="$(cygpath -m "$stage")"
    root="$(cygpath -m "$root")"
    ;;
esac
# The SDK is built from source, tested and installed to a private prefix.
if [ "$platform" = Windows ]; then
    # libai's supported Windows path uses native UCRT CMake/Ninja tests.
    # Never report a source-only or cross-compiled SDK as qualified.
    cmake -S .ci-libai -B "$stage/libai-build" -G Ninja \
        -DCMAKE_BUILD_TYPE=Debug -DLIBAI_BUILD_TESTING=ON -DLIBAI_INSTALL=ON \
        -DCMAKE_PREFIX_PATH="$(cygpath -m /ucrt64)" \
        -DLIBAI_TCLSH="$(cygpath -m "$(command -v "$tclsh")")" \
        -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_INSTALL_PREFIX="$stage/libai/usr/local"
    cmake --build "$stage/libai-build" --parallel 2
    ctest --test-dir "$stage/libai-build" --output-on-failure --no-tests=error
    cmake --install "$stage/libai-build"
    test -f "$stage/libai/usr/local/lib/libai.a"
    test -f "$stage/libai/usr/local/include/libai/libai.h"
else
    "$tclsh" .ci-libai/ci/run.tcl "--make=$maker" "--stage=$stage/libai"
fi
# Desktop Tk on macOS and Windows uses the native window system. For X11,
# the portable Agent driver prefers xvfb-run, otherwise start a real server.
if [ "$platform" != Darwin ] && [ "$platform" != Windows ] && ! command -v xvfb-run >/dev/null 2>&1; then
    export DISPLAY=:99
    Xvfb "$DISPLAY" -screen 0 1024x768x24 -nolisten tcp > "$stage/xvfb.log" 2>&1 &
    xvfb_pid=$!
    trap 'kill "$xvfb_pid" 2>/dev/null || true' 0
    i=0
    until xdpyinfo -display "$DISPLAY" >/dev/null 2>&1; do
        i=$((i + 1))
        if [ "$i" -ge 20 ] || ! kill -0 "$xvfb_pid" 2>/dev/null; then
            cat "$stage/xvfb.log"
            exit 1
        fi
        sleep 1
    done
fi
"$tclsh" ci/run.tcl --require-gui "--make=$maker" "--with-libai=$stage/libai/usr/local" "--fixture=$root/.ci-libai/tests/http_fixture.tcl" "--stage=$stage/agent"
# Linux PTY tests are qualification-only; the application and ordinary
# make/check never need Python. Exercise the exact installed native binary.
if [ "${AGENT_QUALIFY_PTY:-0}" = 1 ]; then
    [ "$platform" = Linux ] || { echo "Linux PTY qualification requested on $platform" >&2; exit 1; }
    python3 tests/tui-pty.py "$stage/agent/usr/local/bin/agent" "$tclsh"
    python3 tests/tui-session-pty.py "$root/build/session-wire-on" "$tclsh"
    echo "AGENT_NATIVE_PTY_QUALIFIED $platform"
fi
echo "AGENT_NATIVE_PLATFORM_QUALIFIED $platform"
