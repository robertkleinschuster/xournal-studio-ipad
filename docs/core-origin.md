# Where the core comes from

`core/` (`base`, `model`, `io`) and the tests in `tests/core/` with the example notebooks in `tests/examples/` are
**this app's own code**. They started as a copy of the C++ core of
[Xournal Studio for Windows](https://github.com/robertkleinschuster/xournal-studio-windows) (same author), taken at
commit `1594e0ab55976ad4e241ddb162f3c310e7bde97d` (2026-12-05), and evolve independently from here on. The app builds
without the Windows repository; nothing is pulled from it and nothing is pushed to it.

## Decision (2026-12-05)

The two apps share a file format, not a codebase. Earlier the core was a git submodule of the Windows repository
plus a portability patch; that tied this app's builds to the other repository and made the patch a change request
for it. The Windows repository stays as it is, so the core was brought in once and is maintained here. Duplicated
logic is accepted; what keeps the apps compatible is the **file format**, and that is checked by tests (below), not
by sharing source.

## What was taken, and what was changed on the way in

| Part | Taken | Changed |
|---|---|---|
| `core/base` | the headers `Error`, `Log`, `Text`, `Paths`, `Base64`, `Clock`; `Text.cpp` | Windows parts removed (`HRESULT` helpers, `<windows.h>`); `ErrorCode` is errno/OSStatus; `GraphemeCount` in `Text.h`; base64 and local time behind `Base64.h`/`Clock.h` |
| `core/base/src` (Apple) | - | written for this app: `Error`, `Log`, `Paths` (POSIX), `TextApple` (CoreFoundation: case-insensitive compare, graphemes; `wchar_t` is UTF-32 here), `Base64` (Foundation), `Clock`; `Errno.h` |
| `core/model` | all of it (`TodoTxt` in milestone 7) | no platform API: base64, local time, grapheme counting through `base`; `temp_directory_path` instead of `GetTempPath`; `path.wstring()` instead of `native()`; `XoppDocument::Uses` through `Paths::IsAtOrBelow` |
| `core/io` | `Gzip`, `DocumentFile` and the headers | `Files` (POSIX write-then-rename, fsync) and `XmlText` (libxml2 reader, an exact XmlLite-compatible writer) written for this app |
| `tests/core` | the unit tests of the parts above (no PDF, UI or Windows service tests) | `TempFolder` named from `std::random_device`; `.native()` -> `.wstring()`; one expectation dropped: a differently-cased file name is a different file on iOS (case-sensitive file system), so `Uses(dir/"LECTURE.pdf")` is not expected to match `lecture.pdf` |
| `tests/examples` | the two example notebooks with their PDFs | - |

Not taken: `pdf`, `pdftext`, `search`, `import`, `services` and the Windows UI - except `services/tasks` (`TaskFile`,
`TaskRows`), ported in milestone 7 as `core/tasks` with its tests ([tasks.md](tasks.md); `TodoTxt`'s Windows calls
replaced by `base/Text`'s `FromUtf8Strict`, `IsLetter`, `CompareNatural`). `core/search` (milestone 3b) is this
app's own (Core Foundation folding, a persistent index; the Windows module is built on Windows' NLS, InkAnalyzer and
OCR); the PDF export uses Core Graphics instead of the Windows app's qpdf-based `PdfExport` ([documents.md](documents.md)). `core/git` (milestone 2) is a port of
`services/git` at the same commit - `GitSync`, `Upstream`, `SyncStatus`, `LibGit2`, the Credential Manager's target
names - with iPad additions (setup, conflict resolution, per-item state); what was matched, and how, is in
[git-sync.md](git-sync.md). `Discard` was ported in milestone 4. `ShapeRecognizer` (milestone 5) is this app's own
reimplementation of Xournal++'s shape recognizer (GPL-2.0-or-later, as this app): the same measure and procedure and
upstream's thresholds, written anew - no upstream code was copied ([editor.md](editor.md#freehand-shapes-formen-erkennen));
`ShapeQueue` (milestone 6), joining consecutive strokes into one shape, follows upstream's idea (a queue of the last
recognized segments) with its own rules, also written anew.

## Compatibility is tested, not assumed

`tools/core-test` builds `core/` for the Mac and runs `tests/` (GoogleTest, pinned and checksummed): the XML tree
that keeps every element, attribute, comment and whitespace; strokes, pictures, texts, references; and a byte-exact
round trip of both example notebooks. A notebook saved here has the bytes Xournal++ and the Windows app write
(`standalone="no"` declaration, `<x />`, LF), so a shared git repository shows only real changes.

## Licence

GPL-2.0-or-later (`LICENSE`), as Xournal++, whose `.xopp` format this implements. The core's origin is recorded above;
its copyright stays with its author.
