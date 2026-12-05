# Sharing the core with Xournal Studio for Windows

Decision (2026-12-05): **one core, one source of truth - the Windows repository.** This app consumes
[xournal-studio-windows](https://github.com/robertkleinschuster/xournal-studio-windows) as a git submodule
(`external/xournal-studio-windows`, pinned to a commit) and compiles its platform-independent modules - `model`
(the .xopp document: XML tree that keeps everything, pages, strokes, pictures, texts, backgrounds and rulings,
references, snapshots) and `io`'s portable parts (`Gzip`, `DocumentFile`) - unchanged for iOS. Nothing of that logic
is rewritten here.

## Why not a fork, why not (yet) a separate core repository

| Option | Verdict |
|---|---|
| Rewrite the model in Objective-C | Two implementations of the .xopp rules (lossless round trip, references, upstream compatibility) that drift apart. Rejected. |
| Copy the core into this repo | The same, one step later. Rejected. |
| Extract `base`/`model`/`io` into a new repo `xournal-core`, consumed by both apps | The ideal end state. It restructures the Windows repo (its CMake, CI, CLAUDE.md, the agents working there) - a decision for that repo, so it is **proposed**, not done (below). |
| **Submodule of the Windows repo + a platform layer + a minimal patch** | Chosen now: zero duplicated logic, and the patch *is* the proposal for the Windows repo. |

## How it is built

- `core.sources` lists the shared files compiled here; `tests/shared-tests.list` the Windows repo's own unit tests
  that run against them on the Mac (`tools/core-test`, GoogleTest pinned and checksummed).
- `platform/` implements the shared **headers** for Apple's platforms - the same interfaces the Windows code
  implements with Windows APIs: `base` (Error, Log, Text: UTF-8 and case-insensitive comparison via CoreFoundation,
  grapheme counting, Paths: POSIX, Base64: Foundation, Clock) and `io` (XmlText: libxml2 reader and an exact writer,
  Files: POSIX write-then-rename).
- `core-patches/0001-portable-core.patch` is applied to a copy of the submodule (`tools/prepare-core` ->
  `build/core`). It is small and mechanical:
  - `base`: `Error.h`/`Log.h` include `<windows.h>` and declare the HRESULT helpers only on Windows; the portable
    `ErrorCode`; new headers `Base64.h` and `Clock.h` with the Windows implementations moved from `model` into
    `base/src/windows/`; `Text.h` gains `GraphemeCount` (ICU moved from `XoppText.cpp`); `Text.cpp` split into the
    portable part and `windows/TextWindows.cpp`.
  - `model`: no Windows API any more - base64, local time and grapheme counting through `base`; `GetTempPath` ->
    `std::filesystem::temp_directory_path`; `path.native()` used as a wide string -> `path.wstring()` (identical on
    Windows); `XoppDocument::Uses` through `Paths::IsAtOrBelow` instead of a hard-coded `\`.
  - `tests`: `TempFolder` names its folder with `std::random_device` instead of `CoCreateGuid`; `.native()` ->
    `.wstring()`.
  It is untested on Windows (no Windows machine here); the Windows repo's CI would tell.

## Proposal for the Windows repository (not pushed)

1. Apply `core-patches/0001-portable-core.patch` (or its equivalent) on `main`: the core becomes portable without
   changing behaviour on Windows. This app then drops the patch and only bumps the submodule.
2. Later, if both apps keep growing: move `base` (portable headers + `src/windows`), `model`, `io` (portable headers,
   `Gzip`, `DocumentFile` + `src/windows`) and their tests into `xournal-core`, consumed by both apps as a submodule.
   The same for `services/git` once the iPad app syncs (next milestone): `GitSync` on libgit2 is portable; only
   `GitCredentials` (Credential Manager vs. Keychain) is platform code.

## Platform differences to keep in mind

- `wchar_t` is UTF-32 on Apple, UTF-16 on Windows. The shared code treats `std::wstring` as text, never as UTF-16 code
  units (grapheme counting moved into `base` for that reason).
- iOS's file system is case-sensitive: `Paths::Same` compares exactly here. The one shared test that expects a
  differently-cased name to match (`FileFormat.ADocumentUsesItsFileItsPdfAndTheFoldersHoldingThem`) keeps that
  expectation for Windows only (`#ifdef _WIN32` in the patch). A reference written on Windows
  (backslashes, `C:` drives) still finds a PDF next to the note (`References`' own fallback).
- The XML writer writes what XmlLite writes (`standalone="no"` declaration, `<x />`, LF) so a notebook saved on either
  platform has the same bytes and git diffs show only real changes.
