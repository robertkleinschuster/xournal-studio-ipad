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

## Milestone 3a: editor tools (done)

[editor.md](editor.md):
- Measuring on the iPad: signposts (live stroke, tiles, commit, eraser) and a debug overlay with frame times, latency,
  tile render time and memory footprint (three-finger long press, or the Settings app).
- Exact eraser (strokes cut at the eraser's circle, every segment's width kept; whole strokes as an option).
- Lasso selection: strokes, texts, pictures; move, scale, cut, copy, paste (across pages and notes), duplicate, delete.
- Shapes: line, arrow, rectangle, ellipse as ordinary strokes; hold the Pencil still to straighten a stroke.
- Text tool: place, edit, font, size, color; upstream's `<text>`.
- Palette: six tools, each with its own last color and size, options on a second tap; Pencil double tap (2nd gen/Pro).
- To check on the iPad: the measurements themselves, the feel of the eraser and of moving large selections.

## Then

- Freehand shape recognition (drawn rectangles and circles become clean ones, as Xournal++'s recognizer).
- Pencil hover and tilt-shaded pencil tool; palm rejection settings; finger drawing toggle.
- iPhone: light editing (a finger highlighter, quick notes) by enabling the editor in compact width.
- TestFlight/App Store packaging (needs an asset catalog, which needs `actool` - not available without Xcode).
