# Extended native platform qualification

The existing C17, Native make (Ubuntu GNU/BSD make and FreeBSD 15.2 Tcl/Tk 8.6)
and optional defensive workflows remain required. The additional
`Extended native platform qualification` workflow provides independent,
initially opt-in native jobs for the following environments:

| Platform | Toolchain and test environment |
| --- | --- |
| Debian Trixie | GNU make/GCC, distro Tcl/Tk, X11 in the Linux container |
| Fedora 44 | GNU make/GCC, distro Tcl/Tk, X11 in the Linux container |
| FreeBSD 15.2 | native BSD make/cc, Tcl/Tk 9, real amd64 VM/X11 |
| NetBSD 11.1 | native BSD make/cc, pkgsrc Tcl/Tk, real amd64 VM/X11 |
| OpenBSD 8.0 | native BSD make/cc, Tcl/Tk 8.6, real amd64 VM/X11 |
| macOS | native hosted runner, clang/Homebrew Tcl/Tk 9, native Tk |
| Windows 2025 | MSYS2 UCRT64 build tools; native Windows PE CLI and Tk |

Each job independently checks the exact source revisions and the pinned
libai commit and tree, runs libai's ordinary native SDK suite (Make on Unix,
native CMake/Ninja/CTest on Windows), stages that
SDK, compiles the actual Agent linked against the staged archive, and
requires the existing native Agent C, Tcl, real Tk, both token modes,
local mock and loopback HTTP, and installed executable/frontend tests.
The Tcl/Tk variant and actual OS are recorded; a missing GUI or failed
command is a failed qualification, not permission to skip.
Windows uses UCRT64 for its build environment, not a Linux cross-compile.
The workflow checks actual PE x86-64 linkage and fails on a direct
msys-2.0.dll dependency. Tests execute with installed UCRT64 dependencies
available; this is not yet a standalone redistributable-package check or
actual Windows 10 qualification. The existing Windows 10+ target policy
is not changed.
Native executable names explicitly include `.exe` on Windows for both
staging and byte comparison (direct native Windows Makefile usage:
`make EXEEXT=.exe`); Unix names are unchanged.

First qualification: push an explicit
`tests/agent-platform-qualification-*` ref only after the SDK and current
normal Agent jobs are green. Its dedicated push launches only the extended
workflow; ordinary branches and ready PRs keep their existing native/C17
checks. After the workflow is available for manual dispatch, select a single
OS family to retry a real failure instead of repeating all platforms.
The macOS lane is serialized within this repository; coordinate it with
other repositories before starting a full run. Do not start a duplicate
runner for an unchanged candidate. A workflow definition is not evidence
that a particular OS passed: record actual hosted results first.

## Česky

Dosavadní C17, GNU/BSD make v Ubuntu, skutečný FreeBSD 15.2 s Tcl/Tk 8.6
a instrumentované testy zůstávají. Rozšíření doplňuje Debian, Fedora,
FreeBSD s Tcl/Tk 9, NetBSD, OpenBSD, macOS a Windows (nativní PE z UCRT64).
Každý běh sestaví a otestuje přesně připnutý libai, nainstaluje jej do
odděleného prefixu, sestaví Agent a provede C/Tcl/Tk, oba režimy tokenů,
lokální mock/loopback a skutečné instalační testy. GUI nelze mlčky přeskočit,
skutečný systém a verze Tcl/Tk jsou v logu. Běhy rozšíření se zpočátku
spouštějí pouze výslovným test refem nebo ručně, nikoli každým commitem.
Kvalifikaci jednotlivých systémů lze prohlásit až po skutečných výsledcích CI.

Local initial validation on Debian 13.7 amd64 with GCC 14.2 and Tcl 8.6.16:
strict native SDK plus installed consumers passed (57/57 libai Tcl tests);
Agent native C, 164/164 text, 5/5 FreeBSD policy, 1/1 modeled GUI exit,
actual local mock/loopback and staged installation passed. This host had no
X display, so real Tk GUI qualification remains required in the hosted lanes.
A separate Linux `.exe` suffix build and installed-byte comparison passed;
it deliberately does not count as Windows (the binaries are ELF64).
