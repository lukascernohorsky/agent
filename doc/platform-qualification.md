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

First qualification: push an explicit group ref only after the SDK and
current normal Agent jobs are green:

- `tests/agent-platform-qualification-unix-*`: Debian, Fedora, FreeBSD 9,
  NetBSD and OpenBSD (5 jobs).
- `tests/agent-platform-qualification-desktop-*`: macOS and Windows (2 jobs).
- `tests/agent-platform-qualification-all-*`: all seven platform jobs.

The dedicated push launches only the requested group in the extended
workflow; ordinary branches and ready PRs keep their existing native/C17
checks. After the workflow is available for manual dispatch, choose
`unix`, `desktop` or `all` as appropriate. A final summary requires success
from all selected and skipped from all unselected groups; only an all-group
qualification can emit the full-platform marker.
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
Skupiny unix (5 úloh), desktop (2 úlohy) a all (7 úloh) se ověřují odděleně;
souhrn vyžaduje úspěch všech zvolených a přeskočení všech nezvolených úloh.
Pouze úplný běh smí zaznamenat full-platform úspěch.
Kvalifikaci jednotlivých systémů lze prohlásit až po skutečných výsledcích CI.

Local initial validation on Debian 13.7 amd64 with GCC 14.2 and Tcl 8.6.16:
strict native SDK plus installed consumers passed (57/57 libai Tcl tests);
Agent native C, 164/164 text, 5/5 FreeBSD policy, 1/1 modeled GUI exit,
actual local mock/loopback and staged installation passed. This host had no
X display, so real Tk GUI qualification remains required in the hosted lanes.
A separate Linux `.exe` suffix build and installed-byte comparison passed;
it deliberately does not count as Windows (the binaries are ELF64).

The Linux container provenance check uses only per-command Git
safe-directory settings for the Agent checkout and its exact `.ci-libai`
checkout, preserving exact commit and tree checks without global or
wildcard trust.

The minimal Fedora container explicitly installs `diffutils`: the shared
libai native Make pipeline uses `cmp` for build-input/output identity checks.
The Fedora libai CI exposed this missing tool before tests; this is a
prerequisite correction, not a claim that Agent Fedora has passed.

Česky: Minimální Fedora musí mít `diffutils`, protože nativní build libai
používá `cmp` ke kontrole totožnosti vstupů a výstupů. Oprava předpokladu
nevypovídá o dokončené kvalifikaci Agenta na Fedoře.

The earlier matrix candidate pinned libai #120 at commit `0b863f79c6a57e73e68f6a45c5e6e3b4ee23b5b02d331af7349a82ef4264379e`,
tree `049f5cc0c8c38ef1372d93a0d0ac57c98cabd2cc8b8c7b52565bca61578d246c` in all native, defensive and extended entrypoints. Its
[Unix qualification CI #3](https://github.com/lukascernohorsky/libai/actions/runs/53025189778)
passed all five native jobs (Debian 13, Fedora 44, FreeBSD 15.2, NetBSD 11.1,
OpenBSD 8.0) and the scope verifier; Windows and macOS were skipped in that
scope. This is SDK evidence for Unix only: Agent and SDK desktop
qualification are not implied and remain separate.

Česky: Aktuální kandidát používá libai #120 s přesně ověřeným commitem i
stromem ve všech třech kvalifikačních cestách. Unix CI #3 libai prošlo
5/5 nativními úlohami i kontrolou rozsahu; Windows a macOS byly přeskočeny.
Výsledky nejsou kvalifikací Agenta ani desktopové části SDK.

First Agent [Unix CI #1](https://github.com/lukascernohorsky/agent/actions/runs/53026140741):
NetBSD 11.1 and OpenBSD 8.0 each passed native Tcl/Tk 8.6.18, text tests
164/164, real X11 GUI tests 147/147 and installed/mock/loopback checks.
The overall scope failed: Fedora 44 did not provide the legacy
`xorg-x11-utils` package; Debian started Tcl in a non-UTF-8 locale
(14 text failures and 28 UTF-8-constrained skips); FreeBSD's package catalogue
no longer contained `tcl90` and `tk90`.
The Fedora lane now requests [xdpyinfo](https://packages.fedoraproject.org/pkgs/xdpyinfo/xdpyinfo/fedora-44.html),
whose display probe is needed when xvfb-run is unavailable. The FreeBSD
ports [rename](https://cgit.freebsd.org/ports/commit/Mk?id=441bc7f0904b21b777c7a8815a10476b5faaa71d)
changed the Tcl/Tk 9 origins to `lang/tcl` and `x11-toolkits/tk`;
select the actual unique Tcl 9 executable and check its major without a
Tcl 8 fallback. Unix qualification keeps a working UTF-8 locale or selects
and verifies a native one before running any Tcl fixture, refusing a
non-UTF-8 result. None of these corrections changes or skips any test.

Česky: První Unix CI Agenta prokázalo skutečný úspěch NetBSD/OpenBSD,
nikoli celého rozsahu. Fedora používá samostatné xdpyinfo, FreeBSD aktuální
porty Tcl/Tk 9 a skutečný zjištěný interpret. Nativní UTF-8 je ověřeno
před testy, aby se Unicode testy tiše nepřeskakovaly. Ostatní opravené
systémy čekají na další skutečnou kvalifikaci.

Second Agent [Unix CI #2](https://github.com/lukascernohorsky/agent/actions/runs/53026928482):
Debian 13, NetBSD and OpenBSD passed all 164 text and 147 real Tk tests,
with zero skips, as well as native SDK and installed consumers. Fedora
(Tcl 9.0.2) and FreeBSD (native Tcl 9.1.0) reached the text suite after
successful SDK and C checks, but both had 25 text failures and zero skips.
Twenty-four failures explicitly reported that the `binary` encoding alias
is no longer supported; the remaining failure observed differing saved
transcript bytes after a caught write error. [Tcl TIP 699](https://core.tcl-lang.org/tips/doc/main/tip/699.md)
removes that alias in Tcl 9; `-translation binary` still configures exact
binary I/O on both Tcl 8.6 and 9. All four active occurrences in the Agent
Tcl source/tests used both options, so only the redundant alias is removed.
No fixture, Unicode/BOM/CRLF wire assertion, expected byte length, exclusive
creation guard or GUI test is weakened. Fedora/FreeBSD remain unqualified
until a subsequent actual native run succeeds.

Česky: Unix CI #2 prošlo na Debianu, NetBSD a OpenBSD se 164/164 textovými
a 147/147 skutečnými Tk testy. Fedora a FreeBSD s Tcl 9 odhalily odstraněný
alias `-encoding binary`; odstranili jsme jen přebytečnou volbu a zachovali
přesný binární režim `-translation binary` i všechny očekávané bajty.
Nové Tcl9 běhy stále čekají na skutečné ověření.

Local confirmation (Debian amd64 Tcl 8.6.16): the exact original and corrected
`tests/text.test` suites both passed 164/164, zero skips or failures, including
actual terminal subprocess BOM/CRLF and exact UTF-8 byte wire assertions.
A native Tcl 9 interpreter was not available locally; Fedora/FreeBSD reruns
must demonstrate the correction in their actual Tcl 9 environments.

Third Agent [Unix CI #3](https://github.com/lukascernohorsky/agent/actions/runs/53027789562):
Debian, NetBSD and OpenBSD passed; the two Tcl 9 lanes passed 164/164 text
tests and 57/57 libai Tcl tests, demonstrating the binary-I/O correction.
Both then failed GUI test 57 because the simulated X11 Button-4 paused
follow but did not move the Text viewport. Fedora finished 146/147 GUI
tests; FreeBSD's GUI interpreter was killed before reporting a total.
Upstream [Tk 8.6 Text bindings](https://github.com/tcltk/tk/blob/core-8-6-16/library/text.tcl)
bind X11 buttons directly; [Tk 9.0.2 Text bindings](https://github.com/tcltk/tk/blob/core-9-0-2/library/text.tcl)
and [Tk 9.1.0 Text bindings](https://github.com/tcltk/tk/blob/core-9-1-0/library/text.tcl)
use MouseWheel instead. On X11 [Tk 9's event handling](https://github.com/tcltk/tk/blob/core-9-0-2/generic/tkEvent.c)
converts physical wheel buttons to MouseWheel. Agent already binds both forms
to pause follow. Test 57 now selects the actual class-supported event and
requires its original exact movement and follow assertions. No production
GUI changes or test skips are involved. FreeBSD reports kernel/memory
diagnostics on qualification failure without changing the failure status.
The cause of its kill signal is not yet established; native reruns remain
required.

Česky: Unix CI #3 potvrdilo opravu binárního I/O (164/164 na Tcl 9).
Test 57 nyní používá konkrétní nativní Tk událost podle skutečné vazby
třídy Text, beze změny očekávaného posunu a stavu follow. FreeBSD po
selhání vypíše paměťovou a kernelovou diagnostiku; příčina SIGKILL není
potvrzena. Fedora a FreeBSD stále čekají na skutečnou GUI kvalifikaci.

Fourth Agent [Unix CI #4](https://github.com/lukascernohorsky/agent/actions/runs/53031171412):
Debian, NetBSD and OpenBSD passed all native tests and staged consumers
again. Fedora (Tcl/Tk 9.0.2) passed all 147/147 real X11 GUI tests,
including the corrected wheel assertion, then failed the archive mode
assertion. [Tcl 9's Unix permissions formatter](https://github.com/tcltk/tcl/blob/core-9-0-2/unix/tclUnixFCmd.c)
uses alternate octal form; [Tcl 9 format](https://github.com/tcltk/tcl/blob/core-9-0-2/doc/format.n)
adds a 0o prefix, while scan %o reads octal digits. The test now obtains
the numeric mode from file stat, preserving the exact 0600 assertion
and unchanged C exclusive/private file creation.

FreeBSD 15.2/Tk 9.1.0 reached the corrected wheel event without a reported
test-57 failure but was killed before the GUI total. Kernel diagnostics
confirmed out-of-swap and failed memory reclaim killed both tclsh9.1 and
Xvfb in the 4 GiB guest with 1 GiB swap. This is not a passed GUI suite.
The FreeBSD lane enables per-test start/pass logs to identify the native
test active at an eventual repeat; it keeps the original suite, limits,
failure status, and memory diagnostics. The cause of the excessive
memory consumption is not yet isolated. No VM memory increase or skipped
test is used to conceal it.

Česky: Unix CI #4 potvrdilo opravu kolečka na Fedoře (147/147 skutečných
GUI testů), ale později selhal test oprávnění archivu kvůli formátu
oktalové hodnoty Tcl 9. Číselný režim ze stat zachovává přesnou kontrolu
0600. FreeBSD kernel prokázal vyčerpání paměti/swapu a ukončení
Tcl/Tk/Xvfb bez celkového výsledku. Sledujeme začátky a úspěchy jednotlivých
testů, abychom určili aktivní test; žádný test ani paměťový limit neměníme.

Fifth Agent Unix CI: Debian, Fedora, NetBSD and OpenBSD succeeded, including
the numeric archive-mode assertion on Tcl 9. The FreeBSD job
`164211939756`
passed GUI tests 1–111, including wheel 57, before kernel memory reclaim killed
Tcl/Tk and Xvfb during test 112. That existing native regression inserts an
exact 1 MiB single-line UTF-8 file and scrolls the caret to the insertion end.

The Tk 9.1.0 [Text layout source](https://github.com/tcltk/tk/blob/core-9-1-0/generic/tkTextDisp.c)
shows a plausible direct cause: CharLayoutProc copies the remaining logical
segment into a DString and then shortens its logical length;
[Tcl 9.1.0 DStringSetLength](https://github.com/tcltk/tcl/blob/core-9-1-0/generic/tclUtil.c)
retains its allocation when shortened. MeasureUp retains a list of the
display lines it builds before freeing them, as reached from Text see.
A very long wrapped logical line can therefore require disproportionately
large temporary storage. This source-based diagnosis is not an isolated
native reproducer of the Tk dependency defect.

On X11 Tk 9.1 the expanded draft switches to native no-wrap with a horizontal
scrollbar only while a logical line exceeds 8192 UTF-8 bytes. The display
threshold does not alter text, caret, selection, undo, or the 1 MiB file and
prompt limits; normal wrapping is restored once all lines are short again.
Widget execution traces prepare the display mode before large inserts and
undo/redo, and restore it synchronously after insert, replace, delete,
undo and redo before subsequent native scrolling. Test 112 remains
unchanged; a further native GUI regression checks exact bytes, caret,
selection, horizontal movement, restored wrapping and undo/redo. Actual
FreeBSD qualification is still required; no increase of VM RAM or swap or
waiver of any existing assertion.

Česky: Unix CI #5 potvrdilo opravu archivu, zbývá FreeBSD Tk 9.1. Test 112
ukončila paměťová chyba při vložení přesného 1 MiB dlouhého řádku.
Zdroj Tk ukazuje neúměrnou dočasnou alokaci při rozvržení zalomeného řádku.
Na zasaženém Tk 9.1/X11 přepíná editor při dlouhém logickém řádku pouze
způsob zobrazení na nativní vodorovný posuv, po zkrácení obnovuje zalamování.
Bajty, pozice, výběr, undo a limity vstupu zůstávají beze změny. Původní
test se zachovává, další ověřuje obnovení režimu a posun. Skutečné ověření
na FreeBSD ještě musí projít.

Sixth Agent [Unix CI #6](https://github.com/lukascernohorsky/agent/actions/runs/53039248881):
Debian, Fedora, NetBSD and OpenBSD succeeded, while FreeBSD Tk 9.1 passed
GUI tests 1–101 (including the direct oversized draft tests 94 and 98).
The job was canceled after test 102, a short Unicode replacement/undo/redo
fixture, remained active for over 37 minutes. No new kernel OOM evidence
or final GUI total was recorded. The source of that hang is not confirmed.

The initial long-line display mitigation unnecessarily prepared no-wrap
for every native undo/redo, even in editors that never held long text.
Now the per-editor long-history flag enables this preparation only after
a long logical line has occurred. The compound undo/redo guard keeps
the display preparation until the outer native edit returns, including
nested Text commands and error paths. A short-only editor does not
reconfigure its wrapping; the original long-line display protection and
all exact bytes, file limits and undo semantics remain unchanged.
The GUI test interpreter alone fails immediately with a diagnostic stack
if an unexpected asynchronous callback raises an error, rather than
waiting for a modal background-error dialog. FreeBSD trace includes phases
of tests 102 and 112, and the long-line regression now checks short-only
undo/redo before the long-line cases.

Local Tcl 8.6 execution-trace fixture: 14/14 controls including short-only
undo/redo without any layout reconfiguration, nested undo/redo after a long
line, restoration after a failed undo, exact mode transitions, UTF-8 byte
boundaries and an unaffected windowing system. An actual scheduled Tcl
callback error in the test-only handler produced the diagnostic stack and
exit status 1. No working local X display or Tk 9.1 is available; native
FreeBSD GUI qualification remains required.

Česky: Unix CI #6 prošlo na Debianu, Fedoře, NetBSD a OpenBSD. FreeBSD
prošlo testy 1–101, ale u krátkého Unicode testu 102 zůstalo viset;
nová příčina OOM není prokázána. Zbytečné přepnutí zalamování při undo
krátkého textu bylo odstraněno, ochrana dlouhých řádků a složeného undo
zůstává. Testovací interpret při nečekané chybě callbacku vypíše
diagnostiku a skončí neúspěchem místo čekání na dialog. Modelové kontroly
14/14 prošly, skutečné FreeBSD GUI nadále čeká na ověření.

The final libai #120 SDK at `48cbe2cbbd5e03b51e60c4b0b9681646933ede6572966855c847998097dddb80`
(tree `7f50e25a38d26213249ebf90b71cdb27936eeb9781ce1e4cf481152327cd8d2b`)
passed [desktop CI #6](https://github.com/lukascernohorsky/libai/actions/runs/53039031609)
(Windows and macOS) and [Unix CI #7](https://github.com/lukascernohorsky/libai/actions/runs/53046008816)
(Debian, Fedora, FreeBSD, NetBSD and OpenBSD); each native platform passed
CTest 73/73 and installed SDK consumer 1/1. This exact commit is now in
libai develop and is pinned by all Agent qualification entrypoints.
Agent [Unix CI #7](https://github.com/lukascernohorsky/agent/actions/runs/53046359475)
passed all five native Unix jobs with the prior SDK, including FreeBSD
Tk 9.1 GUI 148/148 (short Unicode undo/redo and exact 1 MiB insertion).
The merged Agent candidate with the final SDK must pass its own native
Unix and desktop qualification before promotion.

Česky: Finální SDK libai #120 prošlo desktopovým CI #6 a Unix CI #7
na sedmi platformách. Všechny kvalifikační cesty Agenta ověřují přesný
finální commit a strom. Agentův předchozí Unix CI #7 prošel i na FreeBSD
s Tk 9.1 (GUI 148/148); nový společný kandidát musí projít vlastními testy.

Eighth Agent [all-platform CI #8](https://github.com/lukascernohorsky/agent/actions/runs/53053510956):
all five Unix lanes succeeded. The native Windows Tcl 8.6.18 interpreter
reported system encoding cp1252, then completed text tests with 122
passes, 28 skips and 14 failures. The 14 failures were literal Unicode
and byte-budget mismatches; the 28 skips were the former UTF-8 locale
constraint on real terminal subprocess tests.

The executable Tcl scripts containing Unicode literals now explicitly
source UTF-8, including direct launch on a legacy code page, and the CI
entrypoint uses Tcl's startup `-encoding utf-8` option. The frontends'
native agent input/output is UTF-8 protocol data, not the system ANSI
encoding: use anonymous temporary Tcl channels and existing `<@`/
`>@` handle redirection, not a system-encoded here-string. Tcl's
[Windows temporary-channel implementation](https://github.com/tcltk/tcl/blob/core-8-6-18/win/tclWinPipe.c)
uses delete-on-close for unnamed temporary files and does not reopen the
prompt by pathname. Both channels close on every ordinary exit path.
Native Windows Tcl Unicode console channels and POSIX tty channels
retain their encoding; redirected terminal streams use UTF-8. The
noninteractive Windows C input and redirected C output are binary mode
to preserve Unicode/CRLF bytes, without changing interactive line input.
The previous locale constraint is removed only because the subprocess
wire now uses explicit UTF-8. Exact existing file, byte-budget, NUL,
BOM and CRLF assertions remain; additional native fixtures check both
providers' noninteractive raw BOM/UTF-8/CRLF payload.

Local Debian Tcl 8.6.16: original suite under an explicit cp1252 source
environment reproduced Windows exactly (122 passed, 28 skipped, 14
failed); the original UTF-8 suite was 164/164. Corrected suite passed
166/166 with zero skips under both UTF-8 and cp1252, including an actual
terminal subprocess whose system encoding was forced to cp1252 and the
real GUI pipeline launch helper's exact byte and channel-lifetime check.
The pinned libai source and Agent candidate also compiled in strict
native C17 and passed all eight isolated localhost draft-wire scenarios,
including both exact noninteractive BOM/CRLF requests. This is native
Debian evidence, not native UCRT validation. The Windows matrix must
still run the complete suite. Independent local C17 `-Werror` build and
full CLI/installed qualification against the exact final SDK also passed
all 14 stop-sequence wire requests; native GUI was unavailable locally.

Česky: Unix část CI #8 prošla. Windows odhalilo nesprávné dekódování
Tcl zdrojů při cp1252 a 28 přeskočených terminálových testů.
Explicitní UTF-8 načítání a přenos přes anonymní kanály odstraňuje
závislost na systémové kódové stránce; nativní konzole si zachová svůj
režim. Lokální Tcl 8.6.16 přesně reprodukovalo původních 122/164,
28 přeskočení a 14 chyb. Po opravě prošlo 166/166 při UTF-8 i cp1252
bez jediného přeskočení; osm nativních lokálních C/HTTP fixture prošlo,
včetně skutečného BOM/CRLF přenosu. Windows UCRT musí opravu teprve
potvrdit vlastním CI.

The macOS lane of Agent CI #8 (job 164281279010) reached Tcl/Tk 9.1.0 Aqua,
passed its native SDK and 164/164 text tests, then printed two Tcltest
unknown-option warnings containing the GUI launcher arguments. The GUI
process was canceled after 39 minutes without a test total or a specific
failing fixture. It is not a qualified macOS GUI run.

Tcltest 2 lazily processes its command-line options on the first
configurable-option access. The GUI fixture previously replaced argv with
its four application parameters before that access, which explains the
warnings. A local inert Tcl 8.6 reproduction with those arguments emitted
the same warnings but passed its test; the warnings alone do not prove
the Aqua stall. The fixture now initializes Tcltest configuration with
the real runner options, saves and restores argv/argc in a try/finally
around the global GUI source, including source errors. Required native GUI
runs (including checkout and installed cursor GUI tests) all enable
per-test enter/leave and normal start/pass diagnostics; the caller's trace
environment is restored after each subprocess.
Tcltest's start line follows setup, so its execution-enter trace identifies
a stalled setup as well. Aqua additionally reports the entry/return of
native update calls, and all markers flush immediately. Trace output shows
only fixture names, phase and status, never prompt text or command bodies.
No production behavior, timeout, test assertion or platform coverage is
changed.

One plausible native dependency mechanism remains unconfirmed:
[Tk 9.1.0 Text display source](https://github.com/tcltk/tk/blob/core-9-1-0/generic/tkTextDisp.c)
reschedules AsyncUpdateLineMetrics on a 1 ms timer while redraw is pending;
[upstream Tk ticket 1348333](https://core.tcl-lang.org/tk/tktview?name=1348333fffffffffffffffffffffffffffffffff)
describes update not returning when redraw remains pending in native GUI
tests. The canceled Agent log cannot establish whether that, large
widget layout, or another native operation was active. Do not equate
diagnostic improvements with a production fix or passed Aqua suite.

The local real Tcl test entrypoint tests/gui-exit.test passed 2/2,
including actual lazy-option parsing, source success/error restoration,
pre-setup/cleanup/update trace ordering, a deliberate ordinary failed
control counted as a failure and returned exit status 1, with the
original -match preserved. Six local runGui controls also passed for
required/optional trace configuration and success/failure restoration.
Native Aqua is still unavailable locally and
the real macOS matrix must complete.

Česky: macOS CI #8 prošlo nativním SDK a 164/164 textovými testy, ale
GUI Tk 9.1 Aqua bylo po 39 minutách zrušeno bez výsledku. Varování
Tcltest vznikala záměnou argumentů testovacího frameworku a GUI; nyní
jsou oddělené a obnovené také při chybě source. Kvalifikační běhy zapisují
jméno testu před setup i po cleanup, na Aqua také vstup a návrat update,
aniž by měnily GUI události, limity nebo očekávané výsledky. Lokální
harness prošel 2/2 včetně ověření skutečného návratového kódu po chybě.
Přesná příčina původního Aqua zablokování a nativní kvalifikace zůstávají
neověřené.

Ninth Agent all-platform CI (candidate `8faec3f0`) completed all five
Unix lanes. Windows native Tcl 8.6.18 proved 166/166 text tests without
skips/failures and GUI harness 2/2; its native GUI tests 1–3 passed,
but test 4 remained active until cancellation. macOS Tcl/Tk 9.1 Aqua
passed GUI tests 1–10, then test 11 entered an update without returning
before cancellation. The test trace localized both stalls to native
composer operations: tests 4 and 11 put over 1 MiB ASCII or exactly
1 MiB supplementary Unicode into one native ttk Entry and process
focus/display events. The macOS test 4 updates had already taken
36 and 7 seconds. Neither desktop GUI suite is qualified.

The upstream [Tk 8.6.18 Entry implementation](https://github.com/tcltk/tk/blob/core-8-6-18/generic/ttk/ttkEntry.c)
and [Tk 9.1.0 Entry implementation](https://github.com/tcltk/tk/blob/core-9-1-0/generic/ttk/ttkEntry.c)
construct the native text layout from the entire display string, not
just the visible width. This is a concrete common bottleneck in the
active fixtures, not a proven platform font-backend defect. Insertion
validation occurs before EntrySetValue, which updates the layout;
a rejected prevalidation does not install the proposed native value.

The production composer now retains its exact full draft separately
from a bounded native Entry page. Native key/paste/insert validation
applies the complete edit to that model; a large proposed display value
is diverted before native layout and the synchronous widget-command
leave trace renders a small page, with an idle fallback for validation
initiated directly by Tk. Ordinary inline content remains
one native Entry. When the draft exceeds the display bound, the
Previous/Next page controls and explicit Clear full prompt control
appear. Editing and selection use the native page; navigation does not
send or alter draft bytes. The UTF-8 prompt request limit remains exactly
1048576 bytes; oversized drafts remain editable and are rejected only
when sending. Page slicing preserves supplementary surrogate boundaries,
and send, byte-budget, parked/failed snapshots, local previews and the
existing expanded editor use the full draft model rather than a visible
slice. The expanded editor remains available as before; no claim is
made that all native large Text-widget operations are fixed.

The existing GUI tests 4 and 11 still use actual native insertion,
focus/update and keyboard Return for oversized ASCII and exact/oversized
emoji; additional assertions prove the complete model and bounded
native display. The exact-limit editable-tail test 78 still inserts
Unicode with the native command and checks 1048578-byte rejection.
A new GUI regression exercises complete page round-trip, native
selection and clipboard paste, cursor/selection snapshot restoration,
page navigation without dispatch and explicit full clear. All previous
tests remain.

Local Debian Tcl 8.6.16: full text suite 168/168 under UTF-8 and cp1252
with zero skips/failures, including exact 1 MiB/oversize page splicing
and surrogate-safe page coverage. The actual Tcl validation and
execution-leave implementation was exercised against a local inert
native-command model (15 controls): oversized ASCII, exact emoji, tail append,
page round-trip, cursor/selection, native-style selection replacement,
page-only deletion, full clear, external model changes and surrogate
boundary protection all passed. A real Windows or Aqua display was
unavailable locally, so the model is not a native GUI qualification.

Česky: CI #9 potvrdilo opravu textových testů Windows (166/166) a
lokalizovalo zablokování GUI na obou desktopových systémech při
zobrazení obřího nativního jednořádkového Entry. Nový model zachovává
celý text a omezuje pouze viditelnou stránku, nikoli délku vstupu.
Nativní vložení a Return zůstaly v původních regresích; další test
ověřuje stránky, výběr, schránku a úplné vymazání bez odeslání.
Lokálně prošlo 168/168 Tcl testů při UTF-8 i cp1252, bez přeskočení.
Skutečné nativní desktopové GUI a případné další dlouhé Text operace
ještě musí ověřit CI.

Tenth Agent [all-platform CI #10](https://github.com/lukascernohorsky/agent/actions/runs/53073774077),
candidate `aa2d1a3a`: all seven native Tcl text suites passed
168/168. Windows and the five Unix lanes completed their native GUI
suites with 144/149; the first failure was test 68's fixture still
using a page-local Entry get/delete as if it were the entire draft.
The retained oversized draft contaminated four later fixtures. Test 68
now asserts the exact complete model, exercises the actual Clear full
prompt control, checks that the parked draft stays intact, and performs
explicit full cleanup. All original small prompt, no-dispatch and
parked-draft assertions remain. An isolated Tcl native-command model
reproduced the old test 0/1 with 1044482 bytes left after cleanup, and
the corrected exact test 1/1. This is not a native GUI pass.

Aqua made real progress: the former composer stalls in tests 4 and 11
both completed promptly. The last completed test was 93; test 94
entered update at 02:10:06.270528 UTC after native insertion of
524289 two-byte characters into the expanded Text editor, and the job
was canceled at 02:49:14.932806 UTC without returning from update.
This is the existing over-limit expanded-editor fixture, not the
paged Entry. The
[Tk 9.1.0 Aqua platform header](https://github.com/tcltk/tk/blob/core-9-1-0/macosx/tkMacOSXInt.h)
defines TK_LAYOUT_WITH_BASE_CHUNKS and TK_DRAW_IN_CONTEXT, the same
shared Text layout path in tkTextDisp.c that motivated the X11
long-logical-line display fallback. The exact native hang mechanism is
not independently reproduced on Aqua. Apply the existing display-only
no-wrap/horizontal-scroll mitigation to Aqua Tk 9.1 as well as X11;
retain the actual native Text, entire contents, selection, editing and
undo, and restore normal wrapping when the content shrinks. The
8.6/native Windows behavior is unchanged. Test 94 now additionally
checks the entire oversized native Text and the applicable native
display mode. The existing long-line native GUI regression now
independently requires the fallback on both affected window systems
and checks ordinary short undo/redo, long exact content, selection,
caret, horizontal movement and restored wrapping after shrink.

Local actual Tcl text tests remained 168/168 under UTF-8 and cp1252
with zero skips/failures. The existing Tcl trace model passed 20
controls in each simulated X11 and Aqua Tk 9.1 environment, including
the exact 1048578-byte Unicode case and shrink/undo/redo; this proves
the application policy, not Aqua-native rendering. Full native GUI
qualification remains pending; no test, limit or timeout was waived.

Česky: CI #10 prošlo textovými testy 168/168 na všech sedmi systémech.
Windows a pět Unix systémů dokončily GUI 144/149; první chyba byla
záměna viditelné stránky a celého obsahu v testu 68. Opravený test
ověřuje celý model, skutečné úplné vymazání a zachování odloženého
draftu. Mac prošel dříve blokujícími testy 4 a 11, ale u testu 94
visel nativní víceřádkový Text při layoutu obřího řádku. Tk 9.1 Aqua
používá stejnou implementaci rozvržení jako dříve zasažené X11,
proto je využita existující čistě zobrazovací ochrana se
zachováním celého textu a undo. Lokální model prošel, skutečná
nativní Aqua kvalifikace stále čeká na CI.

### CI #11 native desktop follow-up

Agent candidate `6a28a341` completed all five Unix lanes. Windows
native text 168/168, GUI 149/149 and cursor 4/4 passed; its cache-local
fixture failed on the explicitly empty environment value because Tcl's
Windows environment assignment removes an empty value. The native
cache fixture now distinguishes absent/default from present-empty,
using a test-only native launcher and the Windows process environment
API. The nonempty invalid cases, both token modes and both providers
remain required; Windows runtime qualification is pending.

Aqua passed the earlier GUI test 94. In test 125, both the setup and
ordinary copy update returned, but the third update after replacing
the draft with exactly 1 MiB ASCII did not return before cancellation.
No-wrap alone is consequently insufficient. Tk 9.1's
[LayoutDLine implementation](https://github.com/tcltk/tk/blob/core-9-1-0/generic/tkTextDisp.c)
routes elided segments to zero-width non-display chunks without invoking
the native character layout routine. On Aqua Tk 9.1 only, long logical
lines therefore show one bounded 2048-character part at a time, with
explicit previous/next controls and exact position label. The private
display tag does not change native Text data, newlines, undo, selection,
range operations or byte limits. Search includes elided content and
reveals the matched part. Tk 9.1 class character/word movement and
Delete/BackSpace use display characters; the paged editor instead uses
native Unicode cluster/word boundary functions on logical text for
these bindings, so a hidden range is not accidentally skipped or
removed at a page edge. Ordinary short and multiline content is
unchanged. Existing exact 1 MiB ASCII and 1 MiB+2 Unicode native
fixtures remain required and now check the display bound. A new
native GUI regression checks exact full data, navigation, native
clipboard copy across hidden content, actual character navigation and
Delete/BackSpace at a page edge, search, editing and undo/redo.
Aqua rendering still needs actual CI; the source-based mitigation
is not a qualification result.

Česky: CI #11 prošlo na pěti Unix systémech a Windows prošlo GUI
149/149, text 168/168 a kurzorem 4/4. Prázdná proměnná ve Windows
je nyní testována skutečným nativním procesem; chybějící proměnná
zůstává výchozí. Aqua prošlo dřívějším testem 94, ale u testu 125
se zastavilo při zobrazení 1 MiB ASCII. Nativní Text zůstává úplný;
pouze dlouhý řádek na Aqua Tk 9.1 se zobrazuje po částech s jasnými
ovládacími prvky. Vyhledávání, výběr, schránka, undo a limity zůstávají
zachovány. Skutečné nativní ověření obou desktopových systémů čeká.

Independent local verification used the exact installed libai 48cbe2c SDK:
strict C17 `check-cache-details` passed both token modes, both providers,
explicit present-empty and absent cases, and the isolated full cache
fixtures. Actual Tcl text 168/168, GUI-exit 2/2 and cursor 10/10 passed.
The 25 page/key-policy controls cover both long ASCII and Unicode data;
these are inert native-command model controls, not Aqua/Windows GUI
qualification. The existing 149 native GUI tests are retained, plus the
new 150th page-navigation/selection regression.

### CI #12 native option environment qualification

Candidate `44beef60` completed all five Unix lanes and the entire native
macOS lane (150/150 GUI tests). Windows passed text 168/168, GUI 150/150,
cursor 4/4 and both token modes of the native cache-option fixture.
The later interactive generation preflight stopped at an intentionally
empty Tcl environment assignment on Windows. The cache-only correction
has therefore been generalized to all 15 bounded CLI environment options:
cache, context capacity/reserve, three generation settings, four sampling
settings, response format and four stop sequences. Native Win32 reads
distinguish absent/default from explicitly empty/invalid and convert
the actual UTF-16 values to exact UTF-8 rather than a legacy code page.
The existing POSIX byte path, parser bounds, provider restrictions and
unsupported-feature diagnostics are unchanged.

All explicit-empty tests use the same test-only native launcher where
available, setting only an allowlisted option and running the adjacent
built agent with fixed provider and local fixture arguments. Invalid
loopback cases still use their original isolated invalid route and
require exit 2, empty stdout and diagnostic. Context empty/invalid cases
and each empty stop slot are covered; all previous nonempty values,
wire checks and both compile-time modes remain. The installed-binary
test temporarily places the launcher next to the identical staged
agent and removes it even on failure; it is not an installed product.
Local strict C17 builds with token usage off and on passed the actual
cache/interactive/context/response/stop local tests and all three
isolated sampling/response/stop HTTP fixtures for both adapters in both
build modes. The identical staged executable also passed the two local
installed tests, with the temporary fixture removed. Actual Windows
runtime qualification is pending.

Česky: CI #12 prošlo na macOS i pěti Unix systémech. Windows prošlo 150/150
GUI, 168/168 textových testů a nativním testem cache v obou režimech,
ale narazilo na další prázdnou proměnnou prostředí v testu generování.
Oprava nyní sjednocuje všech 15 omezených konfiguračních voleb a přesný
UTF-8 převod nativního prostředí Windows. Původní neplatné i platné
hodnoty, lokální testovací server a oba režimy jsou zachovány;
nativní Windows ověření stále čeká.

Independent local verification against the exact installed SDK also passed
strict C17 `make integration`, `check-cache-details` in both configurations,
and the token-enabled interactive status, response-format and stop-option
local tests. The native Windows UCRT run remains required for every mode;
no empty-variable case is treated as an optional skip.

### Permanent develop qualification lane

The exact libai SDK `bd4a5cddbe056a9a0e861521ce474560739206f80d9d4cc6dae9b7ad2118ca5e`
(tree `1478a940f191ecc3ee01aaa71ba5747c631215900d78d47aaab7a8ec1b00b222`)
passed all seven native libai platform jobs. Agent's native, defensive
and extended workflows now pin and verify this SDK.

An ordinary develop push retains standard native/C17 jobs. After that
exact production cohort qualifies, an explicit `[agent-full]` commit
on develop selects all seven extended native OS lanes and the all-scope
receipt, skipping redundant standard jobs. Routine develop pushes select
no extended runner. Previous explicit test refs and manual dispatch
remain supported; this avoids creating a new test branch for every
candidate.

The full run following combined Agent commit `c508d6fb` includes the
optional native Linux PTY qualification on both Debian and Fedora, against
the exact installed executable. Local Tcl TUI 16/16, text 168/168 and 14
actual PTY controls in each token configuration passed; C17 and native
make CI also passed. Python is a test-only package in these two CI jobs,
not a runtime dependency. Native GUI and all seven platform lanes remain
required and are qualified independently of the local results.

Česky: V plné CI navíc ověřujeme skutečný terminálový vstup F5/F6 na obou
linuxových distribucích s instalovaným binárním souborem; Python zůstává
pouze volitelnou testovací závislostí.

### Windows long-line draft display

Extended CI #25 (run 53203988367) completed six native platform jobs.
Windows built the exact SDK, passed 73 SDK tests, 168 text tests and the
first 93 GUI cases, but stalled at case 94 (an ordinary 1,048,578-byte
unbroken draft in native Tk 8.6.18); qualification was cancelled rather
than passed. The existing display-only no-wrap and bounded 2,048-character
page strategy now also applies on Windows. The original complete logical
text, byte-limit feedback, search, selection, clipboard and undo stay
subject to the same assertions, including the native page navigation
regression. Ordinary short lines still use word wrap. The local pure Tcl
policy and text suite (169/169) and GUI exit fixtures (2/2) passed; native
Windows execution must still qualify in the next run. CLI/headless and
SDK dependencies are unchanged.

Česky: CI25 se na Windows zastavilo při vykreslování obřího řádku, ne při
překladu. Windows nyní používá existující omezené zobrazování dlouhého
logického řádku bez ztráty dat. Nativní testy nadále musí projít úplně.

CI #26 (run 53214588911) reached and passed the previously stalled Windows
long-draft case, then exposed the missing Text `locale` API in Tk 8.6.18.
Paged navigation now detects modern locale boundary support and otherwise
uses logical character indices and Tcl's native word boundaries, including
Windows next-word selection. Local Tcl 8.6 boundary-model controls passed
9/9 and the modern locale model 8/8; actual Windows GUI qualification is
still required. The native regression also checks a Unicode page edge,
selection, clipboard, deletion and undo.

Česky: CI26 prošlo původně zaseknutým případem, ale odhalilo chybějící
Text `locale` API v Tk 8.6. Oprava používá nativní logické znaky a hranice
slov a zachovává výběr, schránku a undo. Nativní ověření Windows stále čeká.

CI #27 completed the previously failing Tk 8.6 locale call without
exception. Six native platforms passed; Windows still reported a failed
aggregate key-motion assertion. The next test reports each of the 12
key controls independently, with the logical cursor, selection, and page
edge on failure. Legacy word-selection behavior is selected by the Tk
8.7/9.0 transition rather than by the availability of the 9.1 locale API.
No native key assertion is removed.

Česky: CI27 již nepadá na `locale`; Windows odhalil neúspěšnou skupinu
klávesových kontrol. Nyní se všech 12 kontrol vyhodnocuje samostatně,
beze změny požadovaného výsledku, s rozlišením chování Tk 8.6 a 9.x.

CI #28 identified the only failed key control as `selectUnicodeWord`.
The actual Windows Tk 8.6.18 cursor and selection were correct:
`1.2050` and `{1.2047 1.2050}`. Tcl's arithmetic expression had
normalized the expected index string to `1.205`. The test now retains
literal text indices, with the same exact cursor and selection comparison.
The production key bindings are unchanged in this correction.

### Long read-only draft preview

The current/parked preview now uses the expanded editor's adaptive
long-line presentation policy, before the window is mapped. The complete
logical text (including up to 1 MiB of UTF-8 data) stays in the read-only
native Text; page navigation and clipboard operations use logical indices.
Short previews retain ordinary wrapping. The local Tcl lifecycle model
passed 18 controls; actual native rendering remains a CI requirement.

Česky: Náhled rozepsaného i odloženého textu používá stejnou politiku
omezeného vykreslení dlouhých řádků jako rozšířený editor. Úplná data
zůstávají zachována, náhled zůstává pouze pro čtení; krátké texty se
zalamují běžným způsobem. Skutečné GUI musí ještě ověřit CI.


### Standalone native session binary channels (CI #35 follow-up)

The session transaction uses `-translation binary` alone for asynchronous
GUI frames, synchronous native turn/archive reads and exclusive archive
writes. Tcl 9 removed the old `-encoding binary` alias; keeping it after
setting binary translation caused the native session fixture to fail on
the Tcl 9 platform lanes even though the earlier GUI suite completed.
This adjustment retains the existing byte protocol, EOF and newline
semantics, and does not change archive validation or provider requests.
The offline native fixtures continue to compare exact UTF-8/length frames,
incremental reads and saved/resumed archives; the portable text suite also
checks all 256 byte values through the temporary archive channel.

**CZ:** Nativní relace používá v GUI i sdíleném adaptéru pouze
`-translation binary`. Odstraněný alias Tcl 9 `-encoding binary`
způsobil chybu testu relace; protokol, délky, přesné bajty archivu a
chování nového/obnoveného požadavku se nemění. Přidán přenositelný test
všech 256 bajtových hodnot (včetně NUL a CRLF).
