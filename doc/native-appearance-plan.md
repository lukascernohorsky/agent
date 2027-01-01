# Native appearance programme (UI-N01–UI-N09)

Czech summary follows below. This is a joint development plan for
[lukascernohorsky/IDE](https://github.com/lukascernohorsky/IDE) and
[lukascernohorsky/agent](https://github.com/lukascernohorsky/agent).
It is a set of acceptance requirements, not a claim that the features
already exist. Continue in independently testable stages; merge only
qualified changes into each project's main branch.

## Existing work and boundaries

Reviewed baselines:
[IDE `4bc081ebd3fc`](https://github.com/lukascernohorsky/IDE/commit/4bc081ebd3fc958eea4aeeea4ca12da9b49aa6d3)
and [Agent `9129791169d4`](https://github.com/lukascernohorsky/agent/commit/9129791169d4507af2e6c01a735dd8e30227d350e6cfbaeafbfd3c88000acb28).

- IDE's `library/ui/appearance.tcl` already detects Tk's window system,
  has optional XFCE/GTK/Qt settings queries, theme selection, named-font
  updates, palettes and generated toolbar icons. Its System mode is a
  starting point, not fully native: it still assigns a palette, uses
  heuristic dark detection and has no shared appearance-change monitor
  or system cursor lifecycle. Preserve this work. The currently
  separately qualified [launch profiles PR #185](https://github.com/lukascernohorsky/IDE/pull/185)
  is not part of this main baseline; after integration all three profiles
  must use the same infrastructure.
- Agent's `ui/gui.tcl` loads Tk for the optional GUI, builds Tk/ttk
  widgets, has independent reading colors and font zoom, uses Tk file
  choosers and creates its own transcript/composer dialogs. It does not
  yet import a common system appearance package. Preserve the existing
  local transcript and draft behavior and the separately developed GUI/TUI
  layout. An application appearance preference is not a request/provider
  preference.
- Both main snapshots already have meaningful GUI testing, but do not
  claim complete system appearance, cursor size/theme or live OS change
  coverage. Headless checks do not prove visually native behavior.

IDE must support the notepad, editor and full IDE modes after the mode
branch is integrated; no mode is exempt from native appearance. Agent
uses this only in the graphical frontend, including when its panel is
embedded in the IDE. Its CLI, terminal frontend and headless tests must
not load Tk or any appearance adapter. libai remains a standalone C
library: no Tcl/Tk, GUI, platform adapter or appearance-package dependency.

## Work items and acceptance

| ID | Deliverable | Acceptance (both graphical applications) |
| --- | --- | --- |
| UI-N01 | Automatic desktop detection | Identify Tk's actual window system and OS, then desktop/session hints (XFCE, GTK desktops, KDE/Qt desktops, other X11/Wayland/XWayland, Windows, macOS). Validate capabilities, not desktop names alone; report unknown/unsupported/fallback explicitly. No failure when settings tools or environment variables are absent or malformed. |
| UI-N02 | System fonts, DPI and scaling | Use actual named system fonts and font roles, preserve application content fonts and user zoom. Respect Tk/OS scaling and monitor DPI, avoid fixed pixel-size text and clipped controls, and support mixed-DPI where the OS/toolkit permits. Test font and DPI changes, Unicode and geometry. |
| UI-N03 | System colors, light/dark and accessibility preferences | System/default follows verified OS theme; explicit Light or Dark overrides only the requested mode. Protect high-contrast, accessibility preferences and user colors. Semantic palette/selection colors, classic widgets and custom surfaces must remain readable without globally flattening native controls or altering document content. |
| UI-N04 | Adaptive ttk themes and native controls | Select a supported native ttk theme on Windows/Aqua, leave native styles intact, and use platform-appropriate Tk/ttk widgets, keyboard conventions, focus, selection and menus; use a usable toolkit fallback otherwise. Test enabled/disabled/focus/selection states and visible theme differences rather than assuming a theme name proves native behavior. |
| UI-N05 | System icon theme | Use semantic icon names, actual platform icon assets where available and scalable shipped fallback icons; preserve readable labels and contrast in light/dark/high-contrast and DPI changes. Do not fetch icon assets from a network at runtime. |
| UI-N06 | Optional native GTK/Qt dialogs | Keep native Tk file/message dialogs where appropriate (Windows/Aqua); on Linux/BSD use optional native GTK/Qt/desktop dialog adapters only after correctness, parent/modality, filetype, Unicode path and cancellation tests. Tk fallback is usable without adapters; do not describe the fallback as actual GTK/Qt/native portal controls. |
| UI-N07 | Dynamic system changes | React to actual platform notifications where supported, otherwise use bounded, coalesced rechecks (including activation) and compare snapshots before repainting. Preserve focus, selection, scroll, layout, open documents/drafts, zoom and pending work; cancel observers on destruction; no restart or repeated UI flicker. Test change events and fallback/no-change behavior. |
| UI-N08 | Multiplatform GUI regression and evidence | Common Tcltest contract plus real main/document/dialog GUI fixtures for IDE in all three modes and Agent GUI, with Linux/BSD/macOS/Windows as described below, Tcl/Tk 8.6 and 9.x where supported, both source and installed forms. Distinguish genuine native behavior, functional fallback, unsupported capability and untested environment. Require the exact candidate's successful relevant tests before main integration. |
| UI-N09 | **Priority: native cursor integration** | The first visible main window and every modal/modeless dialog use the platform's cursor theme and size, with no transient hard-coded large/small/default-X cursor. Standard pointer, text, resize and link roles follow system semantics where supported. Temporary busy/drag cursors are restored on completion, cancellation, error and window destruction. Test first map, repeated open/close, nested dialog, focus change, and theme/size change while running. No global pointer-setting changes. |

The approved UI-N01–UI-N09 numbering is retained; UI-N09 is the first
implementation item (not a last dependency). Build the minimum reusable
interface alongside it, then UI-N01–06 and UI-N07; UI-N08 is continuous.
Across every item, the reusable pure-Tcl package must remain compatible
with Tcl/Tk 8.6 and 9.x, with optional platform adapters only, and no new
mandatory runtime dependencies. Build/install each application independently
without a sibling checkout, network fetch, optional adapter or the other
app. Test installed artifacts with adapters unavailable and ensure CLI,
headless and Agent TUI run without Tk/display. A bare status of "native"
is not sufficient evidence for any item.

## Shared package architecture

Proposed initial source of truth: an independent pure-Tcl package under
IDE's `shared/nativeui/`, separate from its application UI. Agent carries
a generated, version-pinned snapshot under `ui/nativeui/`; IDE packages the
same source. This does **not** make IDE an Agent runtime/build dependency.
Do not create a third repository without an explicit decision; the source
of truth may later move to a separately maintained shared component,
with the same vendoring contract. Do not fork the common code per app.
Use a package index, stable namespace (for example
`::nativeui`), semantic package version, compatible license/provenance
and a manifest of exact upstream revision and file hashes. The developer
sync target copies a reviewed snapshot from an explicit source path and
checks hashes; the ordinary build/install never downloads code or probes
a sibling checkout. Each release ships all required common package files
inside its normal GUI data location, with staged install/relocation tests.
No CLI/headless dependency on that package. CI checks the common contract
and rejects unintended divergence; coordinate companion PRs and pins on
common package updates rather than independently patching both copies.

Suggested interface (to be implemented/tested, not a presently available API):
`detect` / `snapshot` return normalized platform and capabilities,
font/palette/scale/icon/cursor preferences and provenance; unavailable
values remain unknown. `apply` sets owned styles/options; `attachWindow`
/ `detachWindow` manage per-window appearance and semantic cursor roles;
`subscribe` / `unsubscribe` manage change notifications. A platform
adapter may implement a subset of queries and subscriptions, returning
unsupported capability when it cannot honor a setting. Application code
passes window roles and binds a small theme-change callback; it owns any
syntax/transcript rendering and user overrides. Never replace application
event bindings or intercept ordinary request or file actions.

- At startup select actual platform defaults before the first window maps;
  defer or withdraw newly created main/dialog windows while their required
  settings are initialized and display them without changing modality,
  parent, focus or requested geometry. On platforms where Tk initialization
  itself selects the cursor, review the bootstrap order (IDE's C/Tk entry
  and Agent's wish/Tk entry). Prefer OS/Tk inheritance over forcing an
  arbitrary concrete cursor string; use role-specific choices only where
  needed. Dialogs created later must use the same lifecycle, including
  native Tk file choosers and app-owned toplevels.
- In the first slice, provide a pure-Tcl, GUI-only preflight before Tk initialization where possible. It may read validated optional desktop cursor theme/size preferences and supply missing process-local XCURSOR_THEME/XCURSOR_SIZE hints for the Tk/X11 path; retain explicit user environment choices, never write desktop settings or force a fixed size. IDE can resolve its trusted own package path before Tk_Init and call the preflight only for graphical startup. Agent can support a Tcl launcher that runs preflight before package require Tk; keep existing direct wish invocation compatible, document its already-initialized Toolkit path, and still run first-map handling. If Tk's actual cursor implementation does not honor these hints, use an independently optional native cursor integration or label that capability unqualified; do not claim that just assigning left_ptr, arrow, or an empty Tk cursor fixes system size/theme.
- Windows: use actual system/ttk theme, system colors/fonts/DPI and standard
  OS cursor resources; an optional native adapter may subscribe to settings
  and DPI messages without changing user system settings.
- macOS: prefer Aqua and OS-native defaults, including system cursor and
  accessibility sizing; an optional native adapter may observe appearance
  and screen changes, retaining the native default.
- X11/BSD/Linux: use available desktop/XSettings, platform and session
  capabilities; consider native Xcursor theme/size provider for actual
  cursor inheritance and an optional X11 integration only where Tk doesn't
  expose required behavior. Distinguish native Wayland from XWayland if
  supported by the actual Tk build; do not infer native Wayland from
  `XDG_SESSION_TYPE` alone. XFCE, GTK, KDE and other settings readers are
  optional, with a working toolkit-only fallback.
- Do not use global overrides, change OS configuration or invoke arbitrary
  setting commands. Optional probes have narrowly defined arguments,
  bounded duration and validated results; failed probes keep usable
  defaults. Observe changes on the GUI event loop in a bounded way;
  preserve explicit app preferences.

## First implementation slice and tests

Inventory actual cursor ownership in the startup path and all window
creation paths. In the reviewed IDE baseline, `src/main.c` initializes Tk
before the Tcl bootstrap, `library/ui/main.tcl` already changes the notebook
cursor during tab dragging and clears it afterwards, and custom dialogs
such as `.goto` and `.filecreate` map independently. Agent's `ui/gui.tcl`
creates its main Tk window and multiple custom dialogs directly.
Reproduce the observed startup cursor behavior before selecting a fix;
do not infer the cursor's actual shape or size just from the code or
Tk's `-cursor` string. Add the common window/cursor lifecycle and tests
first without unrelated layout/behavior changes.

1. Common unit fixtures feed controlled platform/theme/scale/cursor values,
   absent tool responses and changed settings into the package. Verify
   normalization, capability reporting, no writes, idempotent application,
   and paired attach/detach/subscription teardown. Fixture success does
   not count as actual OS appearance.
2. Actual GUI Tcltest starts the application binary/GUI script and opens
   real windows. Capture first-map ordering and applicable widget cursor
   settings; test repeated and nested opening, drag/busy restoration,
   text selection/resize and keyboard focus; simulate the platform
   notification through its adapter, then check no data/position loss.
   Use bounded event-loop waits, never fake a pass by replacing the
   widget with a mock or suppressing a failed assertion.
3. Qualification of native cursor size/theme requires actual observed
   platform cursor evidence, not merely `cget -cursor` returning empty.
   Where supported, inspect the real displayed cursor on an isolated
   test desktop (e.g. optional X11 cursor-image inspection or equivalent
   native platform diagnostics) and compare system setting, logical
   role and expected dimensions before/after main/dialog mapping and
   actual theme changes. Native dialog tests exercise open/cancel and
   modal teardown on the real GUI. Where automation cannot inspect the
   cursor or settings notification, use a recorded real platform manual
   check or mark that capability unqualified. Avoid changing the user's
   desktop; controlled preferences belong to disposable test sessions.
4. Retain the current native build matrix and extend its real graphical
   fixtures: Linux (Debian and Fedora; XFCE/GNOME/KDE where a real desktop
   is available), FreeBSD 15.2+ including supported development/release
   branches, NetBSD and OpenBSD, macOS Aqua, Windows native; actual Tcl/Tk
   8.6 and 9.x, preserving exact branch/toolkit versions. Xvfb displays
   qualify widget/event behavior but are not proof of XFCE/GNOME/KDE or
   platform cursor-theme parity. Verify both standalone build and staged
   installed GUI; add native appearance tests to IDE's three launch
   profiles and Agent GUI, and retain CLI/headless/TUI without display
   tests. Optional Android/ChromeOS GUI platform feasibility remains
   separately qualified.
5. Record a per-platform capability matrix with exact commit/build identity,
   actual OS, desktop/window system, Tcl/Tk versions, selected theme,
   adapter, observed cursor/scale/change evidence, skipped and failed
   cases. Do not use a model-only test or missing adapter as a full native
   pass. Run coordinated tests rather than duplicating active jobs,
   preserve stable until the ordinary release gate, and update user docs
   and supported/fallback descriptions with each qualified step.

## Česky – dlouhodobý vývojový plán

UI-N09 má prioritu: opravit skutečný systémový kurzor, jeho motiv a
velikost už při prvním zobrazení hlavního i dialogového okna; zachovat
sémantické tvary kurzoru a obnovit výchozí stav po tažení a při chybě.
Číslování zůstává stejné jako ve schváleném zadání: UI-N01 automaticky
zjišťuje skutečné prostředí a schopnosti Tk, UI-N02 systémová písma,
DPI a škálování, UI-N03 systémové barvy a světlý/tmavý a kontrastní
režim, UI-N04 adaptivní motivy ttk a nativní ovládací prvky,
UI-N05 systémové ikony, UI-N06 volitelné nativní GTK/Qt dialogy s
funkčním Tk fallbackem, UI-N07 živé změny vzhledu bez restartu a bez
ztráty stavu, UI-N08 skutečné multiplatformní GUI regresní testy v IDE
ve všech třech režimech a v grafickém Agentovi, UI-N09 systémový kurzor
včetně motivu a velikosti.

Průřezově vznikne společný verzovaný Tcl balíček s jediným zdrojem pravdy
a ověřovanou kopií v obou projektech; samostatná sestavení a instalace
nesmějí vyžadovat sousední repozitář, síť ani nové povinné runtime
závislosti. Zachovat Tcl/Tk 8.6/9.x, volitelné adaptéry s funkčním
fallbackem, samostatnost aplikací a CLI/headless/TUI Agenta i libai bez
grafických závislostí. Přednost mají doložené výsledky a přesná verze
kandidáta; obyčejný Tk model nebo Xvfb nejsou důkazem kompletního nativního
vzhledu konkrétního desktopu.

Jde o plán doplňující stávající vývoj. Opravy dialogů, kurzoru a vlastního
vzhledu se zavádějí postupně se samostatnou kvalifikací, dokumentací
a kontrolou společného balíčku. Po úspěšném ověření lze změny začleňovat
do main; stable vyžaduje příslušnou kompletní kvalifikaci.

## UI-N09 startup slice (candidate; platform qualification pending)

Version 0.1 of `nativeui::cursor` has the canonical checked-in source
in IDE `library/nativeui/`, copied byte-for-byte to Agent
`ui/nativeui/` together with its package index. Both install locally;
no sibling checkout, network access or automatic package download is
needed. The identical pure Tcltest contract is
`tests/nativeui-cursor.test`. Maintain both copies and test their hashes
when changing the shared API.

Before Tk initialization, IDE's GUI entry point and the direct Agent
GUI launcher (`tclsh ui/gui.tcl AGENT PROVIDER URL MODEL`, or its
installed equivalent) can supplement missing `XCURSOR_THEME` and
`XCURSOR_SIZE` from known XFCE, GNOME and KDE desktop settings when
an X11-compatible DISPLAY and optional bounded settings query are
available. Explicit environment values are never overwritten, even
if empty. Missing/unsupported settings commands or compatible
`timeout`/`gtimeout` utility, malformed settings and errors fall back
without adding any dependency. Existing `wish gui.tcl ...` launches
remain supported, but their display is already initialized, so they
use existing hints and native Tk defaults without late mutation.
Windows and macOS receive no Xcursor environment changes.

The GUI bootstrap asks Tk to inherit the pointer by default at low
option database priority, retaining user resources and explicitly chosen
text, resize, busy and drag cursor roles. The GUI fixture tests actual
main/dialog widget creation, repeated mapping and option preservation;
it does not measure rendered cursor images or dimensions. Real desktop
theme/size and live changes still require native platform-specific
qualification and, if necessary, optional native adapters. No claim is
made that Tk settings hints fix X11 named glyph cursors. CLI/headless
and libai have no appearance package load.

**CZ:** První kandidát UI-N09 čte volitelně XFCE/GNOME/KDE nastavení
kurzoru ještě před inicializací Tk, pokud existuje použitelné X11 DISPLAY
a časově omezený adaptér. Přednost má vždy explicitní prostředí; chybějící
pomocné nástroje nebrání spuštění. Pro Agent lze použít `tclsh ui/gui.tcl ...`;
stávající `wish` zůstává funkční bez pozdních změn Xcursor. Společný balíček
je součástí obou samostatných instalací. GUI test ověřuje dědění kurzoru
a zachování explicitních rolí v hlavním i dialogových oknech, nikoli
skutečný motiv ani velikost vykresleného kurzoru. Ty a dynamické změny
vyžadují kvalifikaci v reálném desktopu.

## UI-N02 named system font follow-up (candidate)

The shared optional desktop probe's validated font family and point size now
use the same named Tk font role updater in IDE and Agent. In Agent System
reading mode, a successful changed desktop font also rebases its separately
owned transcript font, preserving user zoom (same-unit offset or relative
scale across pixel/point units) and content, selection and draft state. A
font-only change does not invent a color preference or repaint reading
colors. An unavailable or unchanged font setting leaves current fonts alone;
explicit reading palettes continue to suspend desktop sampling. IDE's fixed
editor font/zoom remain independent. Native Windows/Aqua and unknown desktop
fallbacks are unchanged. This is not a claim of per-monitor DPI handling,
full native dark mode, platform notification support or actual Xcursor theme
and size parity; real desktop and native Tk qualification remain required.

**CZ:** Změny systémové rodiny a velikosti písma se nyní v režimu System
promítají i do pojmenovaných písem grafického Agenta, při zachování
přiblížení přepisu, textu a výběru. Chybějící adaptér používá stávající Tk
fallback; změna fontu sama o sobě nemění barvy. Nativní DPI, kurzory a další
platformní integrace se kvalifikují samostatně.

## UI-N02/UI-N05 scalable fallback icons (candidate)

IDE's bundled vector rectangles and tab-close glyph now share a bounded
sizing transform based on Tk's actual display scaling (96-DPI design sizes
16 and 12; 144 DPI gives 24 and 18; 192 DPI gives 32 and 24). Invalid or
smaller scales retain baseline size; growth is capped at four times baseline.
Named photos are redrawn in place on appearance application or detected
root configure/focus scale change; production code does not change Tk
scaling. Agent shares the pure helper and test contract but retains its
existing text-button GUI. No optional desktop adapter or mandatory
dependency is added. Real Tk photo/geometry tests across launch modes and
installed variants remain required; the transform model alone does not
establish rendered desktop per-monitor DPI behavior, native icon theme
lookup (including optional SVG decoding) or actual cursor theme/size.

**CZ:** Vestavěné náhradní ikony IDE a zavírací ikona záložky reagují na
škálování hlášené Tk; Agent dál používá stávající textová tlačítka. Jde o
náhradní ikony, nikoli o doloženou integraci nativního motivu ikon. Nativní
GUI a změny DPI mezi monitory vyžadují skutečné platformní ověření.

## UI-N09 optional X11 cursor bridge (candidate)

The shared optional `nativecursor.c` extension loads the operating system's
`libXcursor.so.1` using its fixed library name and documented
`XcursorLibraryLoadCursor` ABI; it uses the display's cursor theme and
nominal size settings, including existing explicit environment preferences.
GUI startup loads only a package-local binary and applies the cursor before
root mapping and on later root/toplevel Map/Enter. It never sets Tk's
`-cursor` option, modifies child widgets or overrides a concrete Tk cursor,
resource, or busy role. Native WM decorations and native Tk dialogs are not
intercepted. X11 errors are scoped, server cursor references are released
and missing library/module simply retains existing Tk behavior. Other
platforms and headless/CLI do not load this module.

Optional explicit developer build in each standalone source checkout:

```sh
# IDE (Agent uses ui/nativeui instead of library/nativeui)
make -C library/nativeui -f nativecursor.mk TCL_PC=tcl8.6 TK_PC=tk8.6
# Use matching Tcl/Tk 9.x pkg-config names for a 9.x build.
# On BSD where dlopen is in libc, additionally use DL_LIBS= if needed.
```

This produces `nativecursor.so` beside cursor.tcl; normal IDE installation
copies its library directory, Agent's install-frontends copies the binary
only if built. No ordinary target automatically builds it. Do not mix Tcl/Tk
major versions; build the extension for the runtime in use. The optional
GUI test checks successful native API application before/after mapping and
role preservation when the binary exists. A native X11 display with known
cursor theme and nominal size, ideally XFixes cursor-image measurement,
remains mandatory to qualify actual rendered cursor theme/size; successful
API return alone is not that proof. For the explicit adapter CI lane, set
`NATIVEUI_REQUIRE_XCURSOR=1` when running the existing cursor GUI fixture;
missing X11 or an unbuilt adapter is then a failure rather than a skip. Dynamic theme/size change while a
window remains open is not yet a qualified feature.

**CZ:** Volitelné rozšíření X11 lze explicitně sestavit pro používanou verzi
Tcl/Tk. Použije systémovou knihovnu Xcursor pouze u zděděného kurzoru hlavního
okna či dialogu, bez změny explicitních rolí. Pokud rozšíření nebo knihovna
není dostupná, Tk funguje jako dříve. Skutečný vykreslený motiv a velikost
kurzoru ještě vyžadují ověření na reálném desktopu.

### Explicit Debian X11 qualification gate

The existing Debian Tcl/Tk 8.6 extended native lane explicitly builds the
optional adapter, selects the installed Adwaita left_ptr at nominal 48,
requires both native API and actual server image tests, and runs its real
Xvfb GUI fixtures for source/build and staged installation. The CI-only
Python helper uses XFixes to capture the actual pointer image while it is
placed over an inherited root child or blank dialog client area; exact
pixel, dimension and hotspot comparison against Xcursor's known theme
image is required. Missing module, display, theme image, helper, extension
or mismatched image fails qualification. All other lanes retain their
ordinary adapter-free fallback; no new product runtime dependency. This
gate is aimed at the tested Debian X11 theme/size, not proof of every
desktop, dynamically changing cursor settings, or Wayland/macOS/Windows.

The existing Fedora 44 extended lane additionally requires a native Tcl/Tk
9.x module build and actual X11 API fixture with the matching headers and
stubs. It does not silently select Tcl/Tk 8.x, and does not request the
Debian-only exact Adwaita pixel measurement. This supplies a separate
native-toolkit compatibility gate for the same shared source. No additional
ordinary runtime dependency or runner is introduced.

## UI-N07/N09 dynamic explicit Xcursor image refresh (candidate)

When the optional X11 bridge is active, it remembers which cursor-theme /
size variables the user actually supplied before startup. Only the
originally-unlocked desktop settings are sampled (bounded optional XFCE,
GNOME or KDE queries, one per event-loop turn, on an eight-second cycle).
An unchanged or unavailable/malformed sample does not redraw; the last
valid snapshot is retained. Changed settings select cursor images using
explicit Xcursor theme and nominal size, using display getters only for
unspecified values. No display-wide Xcursor setters, environment changes,
Tk cursor-option writes, focus changes or widget reconstruction are used.
Only inherited root/toplevel windows are refreshed; concrete cursor roles
and busy overlays are left alone, and new dialogs/enter events see the
latest sample. Root destruction cancels pending probes. A failed explicit
image load leaves the current cursor intact.

The existing Debian XFixes qualification additionally requires a second
CI-only Breeze cursor theme. On a disposable Xvfb display, injected
settings-source snapshots change already-open root and dialog from the
verified Adwaita nominal48 to Adwaita nominal24 and then Breeze nominal24;
server pixels, actual dimensions and hotspot must match each reference,
with the same windows, preserved focus/text/selection and unchanged env.
This is a real rendered-cursor state transition test with injected setting
values, not a claim of a native desktop notification or per-monitor DPI
integration. Actual native qualification remains pending for this change;
Windows/Aqua and ordinary adapter-free builds retain the existing fallback.

The portable timer/provenance model supplies an explicit synthetic Linux/X11
platform and environment snapshot on every host. The actual Windows/Aqua
production planner still reports unsupported for the optional X11 adapter.
The snapshot covers an explicit empty theme without requiring a Windows
process environment to round-trip an empty variable. The actual Debian
XFixes static and dynamic image gates remain unchanged.

**CZ:** Přenositelný model časovače a původu nastavení používá výslovný
syntetický Linux/X11 snapshot. Skutečné Windows/Aqua zachovávají fallback;
případ prázdné proměnné nevyžaduje její zápis do prostředí Windows.
Skutečná grafická kvalifikace XFixes se nemění.

### Windows application color preference

The shared GUI-only appearance adapter optionally reads the current
user's `AppsUseLightTheme` setting through Tcl's native registry
package. It never writes registry settings or starts a process, and
missing or unknown values retain the normal toolkit fallback (or the
last successful observation). The existing cancellable monitor updates
the application's System palette without restarting windows or
resetting content fonts. Native Windows ttk theme selection is unchanged;
this does not claim that classic Tk/ttk renders every Windows dark
dialog natively. CLI/headless and libai remain unchanged. The portable
timer model exercises dark/light transitions; actual Windows CI reads
the registry without changing the user or runner settings.

**CZ:** Volitelný nativní adaptér Tcl pouze čte uživatelské nastavení
`AppsUseLightTheme`. Nemění registr ani systém, nepřidává povinnou
závislost. Režim System průběžně aktualizuje paletu aplikace a zachovává
uživatelské písmo, zoom a výběr nativního ttk motivu. Model testuje
přechod tmavá/světlá, skutečný Windows test čte výchozí hodnotu bez
její změny. Nejde o tvrzení, že každý nativní dialog již má tmavý vzhled.
