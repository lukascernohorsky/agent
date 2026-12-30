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
