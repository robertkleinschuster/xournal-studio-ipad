# Roadmap

Everything on the device - no item depends on the Mac or the tailnet.

## Milestone 1 (done)

- The C++ core (`core/`: model, io, base) with its unit tests and the .xopp round-trip tests (`tools/core-test`).
- Library: the app's own file management ([library.md](library.md)).
- Editor: pages with PDF backgrounds, rulings, pictures, texts; Apple Pencil ink (pen, highlighter, whole-stroke
  eraser), pressure when the Pencil has it; undo/redo; append a page; tiled rendering; autosave.
- iPhone (compact width): library + viewer.
- Update notice against the development portal.

## Milestone 2: git sync (done)

[git-sync.md](git-sync.md):
- libgit2 1.9.7 (the Windows app's version) for iOS arm64 with the app's toolchain, HTTPS through Apple's Security
  framework (SecureTransport), no OpenSSL, no SSH (`tools/libgit2`, pinned and checksummed).
- `core/git`: the Windows app's `GitSync`/`SyncStatus` semantics (commit all, rebase or fast-forward, push with retry,
  conflicts aborted), plus setting up (clone / connect), per-item state, conflict resolution with the Windows app's
  three answers; credentials in the Keychain under Git for Windows' target names. Tested against local bare remotes.
- Library: badges (synchronisiert / ausstehend / Konflikt), sync button and menu, details sheet; sync at launch,
  foreground, note closed, background (`beginBackgroundTask` for the final push) and "Jetzt synchronisieren"; offline
  retried with backoff and on network return.
- Open: `BGTaskScheduler` (needs its entitlement/registration), `Discard` ("Änderungen verwerfen"), an end-to-end push
  check against a real GitHub repository with the user's token.

## Milestone 3b: document features (done)

[documents.md](documents.md): page navigator (thumbnails, go to page, insert / move / delete with undo) and full
screen; export without leaving the app (vector PDF of all pages, the page in sight or a range; the note as .xopp with
its PDF; share sheet, "In Dateien sichern", "In der Bibliothek sichern"); pictures onto a page or as a new note
(Photos, Files, clipboard, drag and drop); full-text search across the library (typed texts, PDF text, handwriting
recognised on the device, cached per page). Open: checking the editing side (sidebar, insert/move/delete, pictures,
drag and drop, Cmd-V) and Vision's quality on real handwriting on the iPad; OCR of pictures as a fourth search source.

## Then

- Measuring on the iPad: frame time of the live stroke and of tile rendering, memory of large documents
  (os_signpost + an in-app debug overlay, since Instruments needs Xcode).
- Exact eraser (cut strokes at the eraser's circle, as the Windows app), lasso selection: move, scale, copy, delete.
- Text tool, shapes (lines, rectangles, circles, arrows - the circuit diagrams).
- Pencil hover and tilt-shaded pencil tool; palm rejection settings; finger drawing toggle.
- iPhone: light editing (a finger highlighter, quick notes) by enabling the editor in compact width.
- TestFlight/App Store packaging (needs an asset catalog, which needs `actool` - not available without Xcode).
