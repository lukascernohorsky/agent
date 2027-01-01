# Optional defensive qualification

The manual Linux defensive workflow instruments the exact pinned libai SDK
and Agent with ASan, UBSan, leak detection and fail-fast reporting. It runs
existing ordinary C tests and no-provider mock workflows for runtime
context, model catalog and metadata, saved sessions, history, draft and
output capture. It verifies the actual linked sanitizer runtimes. No live
provider, external operation or autonomous tool use is enabled.

A separate optimized, fortified build records production stack frames for
both token-usage configurations. Frame sizes above the compiler warning
thresholds (32 KiB frame, 64 KiB stack usage) are reported for review; the
existing bounded history search uses about 32 KiB of working storage on
AMD64. Actual local GCC Release-style compilation of the exact qualified
three production sources recorded 22 frames with token accounting off and
23 on, both with a maximum reported frame of 32,816 bytes. The compiler
emitted the 32 KiB frame warning for the history search in both profiles.
This first qualification establishes a measured baseline; it does
not enforce an arbitrary new maximum or bound a whole recursive call chain.
Unbounded or missing reports are not accepted. The standard native and GUI
qualification workflows remain required; ordinary loopback and GUI
sanitizer qualification can be added separately after the first lane is
verified. A failure is investigated without suppressing instrumentation.

**Česky:** Ručně spouštěné CI používá instrumentovaný přesný SDK libai,
nativní testy Agenta bez skutečného poskytovatele, ASan/UBSan a kontrolu
úniků. Samostatně měří rámce zásobníku v obou režimech tokenového
účetnictví. Naměřené hodnoty slouží jako výchozí bod; varování 32/64 KiB
se prověřují, ale první běh ještě neurčuje pevný limit. Běžné nativní a
grafické testy se nadále vyžadují.

Follow-up: the bounded KMP prefix table was narrowed from machine-sized
indices to 16-bit values with a compile-time proof of the existing
4,096-byte query bound. In the actual optimized GCC builds, the largest
reported frame after this change is 10,912 bytes with token accounting off
and 11,024 bytes with it on, rather than the historical 32,816 bytes.
The compiler now inlines the history search, so the new maximum includes
the caller's frame. Existing exact byte and role matching behavior is
unchanged. The native history fixture, including the repeated full-length
literal in both roles, passed normally and with UBSan; the manual hosted
ASan/UBSan/leak lane remains pending.

**Česky:** Ohraničená prefixová tabulka vyhledávání používá 16bitové
hodnoty namísto indexů velikosti strojového slova. Skutečná kompilace GCC
naměřila největší rámec 10 912/11 024 B místo 32 816 B; vyhledávání se
nyní vkládá do volající funkce. Výsledky hledání a limit 4 096 B zůstávají
stejné. Lokální regresní test prošel běžně i s UBSan.

The deliberately selected `tests/agent-defensive-qualification-20261231`
ref allows initial qualification before the manual workflow reaches the
default branch. The candidate uses the exact libai #117 revision
`edc407412f21973e9b158b499519dc36e7456bed6a9049c41794d846e0a5372e`;
this is a qualification target, not a new stable SDK claim.

31 December: libai #118 (`8bb5a4c44005720d4872d210a0c3a549f3d91899199c7d9d30f677b616e9c18f`,
tree `ea70c6de82bd78a4f8dc44b97e90d328b5da5eec5d9a0144fbd85a4e2e33983e`)
passed C17, both native make lanes and the instrumented Linux lane. The
Agent candidate pins that exact SDK. Its existing inert CLI catalog
fixture additionally checks ranked local search with original numbers;
older SDKs report unavailability rather than executing a prompt.

The FreeBSD policy update in libai #119 was qualified at exact SDK revision
`68e02706a58247d57a06b2c873a8ad1d263a73985a6837345c9ec702132c52cf` (tree `0066438a0638892ad49a0dc379e4a1db96744500e020b7d3386f0e003d92ec20`): C17 #318, Native #212 and defensive #6 all passed. Agent now pins this exact tested revision in native and defensive workflows and checks both commit and tree. The later main-policy synchronization leaves this SDK tree unchanged.

Česky: Agent používá přesnou kvalifikovanou revizi libai #119. Nativní i instrumentované CI ověřují commit a strom SDK; nová kvalifikace Agenta stále čeká na výsledky.

Defensive CI #3 stopped before compilation because its shell entry point still expected #118, while both workflow checks correctly selected #119. The entry point now validates the same exact #119 commit/tree and prints both expected and observed identity if they differ. No sanitizer or test is disabled. Local shell syntax and selected Git-identity checks passed under sh, dash and Bash; hosted qualification remains required.

Česky: CI #3 zastavilo na neaktuálním pinu SDK ve vstupním skriptu, nikoli na pádu testu. Pin byl sjednocen, kontrola integrity i instrumentace zůstávají povinné.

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

The next coordinated development candidate selects libai at commit
`335920a757d370ff4cbc35929a3d8f5c8ee6dd04d615eed28ebeecf57387dc9b`
(tree `6701a4e9d821a9bdd8a636d61fbd9ed0b0ccdad5348ce26da1e9b826b91df0fb`).
Native, extended-platform and defensive workflow checks and the defensive
shell entry point use the same pair; no identity gate or test is removed.
The SDK's new hosted qualification and Agent's own qualification must pass
before promotion. Earlier results above refer to their historical candidates.

Česky: Nový společný kandidát sjednocuje přesný commit a strom SDK ve
všech kvalifikačních cestách včetně samostatného shellového skriptu.
Před povýšením musí projít kvalifikace SDK i Agenta; výše uvedené
výsledky jsou historické.
