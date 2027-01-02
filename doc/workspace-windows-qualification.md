# Native Windows read-only workspace qualification

Status: not implemented. The native workspace and its GUI/TUI integration
remain explicitly unavailable on Windows. The existing independently selected
direct-file preview is unchanged. The POSIX descriptor-relative implementation
is not an assertion of Windows filesystem equivalence.

A future Windows implementation must preserve the read-only, explicitly
selected root and bounded snapshot contract. A path spelling alone, canonical
path comparison, or a sequence of pathname attribute checks is not an
equivalent ownership boundary. In particular, Win32 CreateFileW's
FILE_FLAG_OPEN_REPARSE_POINT concerns the object opened by that call; it does
not establish non-reparse traversal of all ancestors. See Microsoft's
[CreateFileW reference](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-createfilew)
and [symbolic-link semantics](https://learn.microsoft.com/en-us/windows/win32/fileio/symbolic-link-effects-on-file-systems-functions).

The documented
[NtCreateFile interface](https://learn.microsoft.com/windows/win32/api/winternl/nf-winternl-ntcreatefile)
defines a directory handle as the root of a relative name.
[OBJECT_ATTRIBUTES](https://learn.microsoft.com/en-us/windows/win32/api/ntdef/ns-ntdef-_object_attributes)
documents OBJ_DONT_REPARSE. These references should not be read as a proven
combined user-mode contract for every supported Windows release and
filesystem. Obtain native evidence before exposing any capability.
[GetFileInformationByHandleEx](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-getfileinformationbyhandleex)
and
[FILE_ID_BOTH_DIR_INFO](https://learn.microsoft.com/en-us/windows/win32/api/winbase/ns-winbase-file_id_both_dir_info)
document directory-handle enumeration; this does not establish root
admission or descendant containment.

## Acceptance plan

Use only private temporary fixture directories on a native Windows host.
Do not enumerate real user directories, contact a provider, or execute fixture
content. Qualify Windows 10 and Windows 11 separately; a Windows Server
runner is useful evidence but not a claim about a Windows 10 desktop.

- Native C17 build, no extra runtime dependencies, and ordinary CLI help
  unchanged. Explicit unsupported status must remain on unqualified versions.
- Explicit local root selection and bounded enumeration: empty directory,
  one entry, Unicode and literal spaced names, nested relative directory,
  exactly 256 entries and capped listing. No automatic recursion.
- Ordinary read-only regular text preview: empty, UTF-8 Unicode, CRLF and
  control escaping, exactly 1 MiB and 20,000 rows, clear refusal for invalid
  text and larger fixtures. Verify original fixture bytes remain unchanged.
- Verify rejection of unsupported entry types, symbolic links and reparse
  entries using native controlled fixtures. The capability must not be
  enabled when its root/descendant admission contract cannot be established.
- Native GUI/TUI use the same validated backend; literal path arguments
  cannot become process syntax; search/goto operate only on the already
  pinned snapshot. Failed selection preserves the view, draft, transcript,
  selection and provider request counters.
- Document actual filesystem/OS builds and limitations. Do not equate
  a cross-compile or modeled test with native qualification. Retain the
  unsupported status until positive and refusal cases both pass.

Česky: Nativní pracovní oblast zůstává na Windows nedostupná, dokud nebude
na skutečných Windows 10/11 doložen bezpečný životní cyklus otevřených
adresářových deskriptorů a odmítnutí nepodporovaných odkazů. Testy mají
používat pouze izolované dočasné soubory; bez poskytovatele, bez spouštění
obsahu a bez tvrzení, že cross-build nahradí nativní kvalifikaci.
