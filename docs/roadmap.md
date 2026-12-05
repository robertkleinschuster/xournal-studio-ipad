# Roadmap

Everything on the device - no item depends on the Mac or the tailnet.

## Milestone 1 (this one)

- The C++ core (`core/`: model, io, base) with its unit tests and the .xopp round-trip tests (`tools/core-test`).
- Library: the app's own file management ([library.md](library.md)).
- Editor: pages with PDF backgrounds, rulings, pictures, texts; Apple Pencil ink (pen, highlighter, whole-stroke
  eraser), pressure when the Pencil has it; undo/redo; append a page; tiled rendering; autosave.
- iPhone (compact width): library + viewer.
- Update notice against the development portal.

## Milestone 2: git sync (next)

The library is already laid out as the Windows app's workspace. Next:
- libgit2 cross-compiled for iOS arm64 with the same toolchain; HTTPS through Apple's Security framework
  (libgit2's `USE_HTTPS=SecureTransport`) - no OpenSSL; SSH not needed for GitHub over HTTPS.
- A git service in `core/` on libgit2 with the semantics of the Windows app's `services/git` (`GitSync`,
  `SyncStatus`, `Discard`), written here; credentials in the Keychain.
- The same semantics as Windows: what is committed when, rebase or fast-forward, conflicts aborted and shown.
- Sync status per item in the library (synced / pending / conflict); sync when a note is opened and closed and in the
  background (`BGTaskScheduler`; `beginBackgroundTask` for the final push) - never blocking the editor.

## Then

- Measuring on the iPad: frame time of the live stroke and of tile rendering, memory of large documents
  (os_signpost + an in-app debug overlay, since Instruments needs Xcode).
- Exact eraser (cut strokes at the eraser's circle, as the Windows app), lasso selection: move, scale, copy, delete.
- Page navigator (thumbnails of the pages, go to page, insert/move/delete pages), full screen without the bars.
- Export without leaving the app: PDF (the Windows app's `PdfExport` once the pdf module is portable - it uses qpdf,
  which builds for iOS), share sheet for .xopp and PDF.
- Import of pictures (a note with the picture, or onto the current page), paste.
- Full-text search: PDF text (PDFKit) and the notes' typed texts; handwriting recognition on the device (Vision).
- Text tool, shapes (lines, rectangles, circles, arrows - the circuit diagrams).
- Pencil hover and tilt-shaded pencil tool; palm rejection settings; finger drawing toggle.
- iPhone: light editing (a finger highlighter, quick notes) by enabling the editor in compact width.
- TestFlight/App Store packaging (needs an asset catalog, which needs `actool` - not available without Xcode).
