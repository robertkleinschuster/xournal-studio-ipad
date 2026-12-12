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
- Open then: `BGTaskScheduler` and `Discard` (both done in milestone 4), an end-to-end push check against a real
  GitHub repository with the user's token.

## Milestone 3b: document features (done)

[documents.md](documents.md): page navigator (thumbnails, go to page, insert / move / delete with undo) and full
screen; export without leaving the app (vector PDF of all pages, the page in sight or a range; the note as .xopp with
its PDF; share sheet, "In Dateien sichern", "In der Bibliothek sichern"); pictures onto a page or as a new note
(Photos, Files, clipboard, drag and drop); full-text search across the library (typed texts, PDF text, handwriting
recognised on the device, cached per page). Open: checking the editing side (sidebar, insert/move/delete, pictures,
drag and drop, Cmd-V) and Vision's quality on real handwriting on the iPad; OCR of pictures (done in milestone 5).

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

## Milestone 4: input, iPhone editing, git gaps, polish (done)

- Input ([editor.md](editor.md#input-pencil-fingers-palm-rejection)): palm rejection by rules, "Mit dem Finger
  zeichnen" (automatic until chosen), Bleistift with tilt baked into per-segment widths (`core/model/PencilTip`,
  tested), Pencil hover where the iPad reports it, two-finger tap undo / three-finger tap redo.
- iPhone light editing: "Bearbeiten" in compact width (pen, highlighter, eraser by finger, color/size, undo, redo),
  "Schnellnotiz" in the library and as the app icon's quick action; the viewer stays the default.
- Git: "Änderungen verwerfen" (the Windows app's Discard, ported with its tests; editor and library) and the
  background sync through `BGTaskScheduler` ([git-sync.md](git-sync.md)).
- Polish: VoiceOver names and values for the palette (color names, sizes, finger drawing on/off), the quick note,
  large content viewer for the bars' symbols, Dynamic Type in toasts, the page label and the confirmation, dark mode
  for the palette's layer colors, a palette that scrolls in short windows, iOS 26's content swipe-back off while writing.
- To check on the iPad: palm rejection and the pencil's tilt feel with the Apple Pencil 1st gen, two/three-finger taps,
  Split View and Slide Over widths, the background sync over a night (iOS decides when it runs).

## Milestone 5: shapes, pictures in search, polish (done)

- Freehand shape recognition ([editor.md](editor.md#freehand-shapes-formen-erkennen)): "Formen erkennen" on the Stift
  (off by default, as in Xournal++); a drawn line, rectangle, triangle, quadrilateral, circle, ellipse or arrow becomes
  a clean stroke. Core `ShapeRecognizer`: Xournal++'s recognizer reimplemented (inertia, polygon fitting, upstream's
  thresholds; the ellipse is this app's addition), every rule documented and tested with hand-drawn strokes and against
  the example notebooks' real handwriting. Undo brings the stroke back as drawn in one step (core
  `PageEditor::ReplaceStroke`); holding the Pencil still to straighten decides first.
- OCR of pictures as the fourth search source ([documents.md](documents.md#full-text-search-coresearch-appsearch)):
  Vision on every `<image>` of a page, cached per page by a key of the pictures' data (`PictureKey`), on the
  handwriting's queue with the same one-at-a-time background scheduling; hits name "Bild" and open the picture's page.
- Polish: toasts stay above the compact (iPhone) palette while light editing shows it (`XSToastPlacement`); before,
  they covered it.
- To check on the iPad: the recognizer's feel with real Pencil strokes (thresholds are upstream's; real recordings
  could be added to the tests), the moment the clean shape replaces the stroke, OCR on photos of text (whiteboards,
  book pages) and how long a note full of photos takes to be read; on the iPhone a toast while light editing.

## Milestone 6: shapes of several strokes (done)

- Multi-stroke shapes ([editor.md](editor.md#shapes-of-several-strokes)): consecutive strokes join into one recognized
  shape, as in Xournal++ - four lines drawn one by one become a rectangle, three a triangle, a shaft and then its head
  (one "V") an arrow. Core `ShapeQueue`: the last three recognized lines are queued and tried with each new stroke by
  the one-stroke rules (each stroke oriented so the gaps between them are smallest); deterministic, documented and
  tested with hand-drawn strokes, and against every real handwritten stroke of the example notebooks drawn right after
  a line. The queue empties on another page, tool or palette change, undo, redo and any stroke not recognized. Undo of
  a joined shape brings back every stroke it replaced, as it was, in one step (core `PageEditor::ReplaceStrokes`).
- iPhone light editing: "Formen erkennen" (and "Halten begradigt den Strich") in the compact palette's Stift options -
  the Stift tapped again, as in the full editor (finger strokes are recognized too); the option names are in the
  button's VoiceOver hint.
- To check on the iPad: a rectangle drawn as four lines in different directions and orders, a triangle in three
  lines, an arrow as shaft then "V"; that one undo brings back all of a joined shape's strokes; that drawing text right
  after a line (on the iPhone too, with a finger) never joins it; on the iPhone the Stift's options while light editing.

## Milestone 7: tasks (done)

- [tasks.md](tasks.md): the repository's `todo.txt` - the Windows app's Aufgaben on the iPad and iPhone. Core: the
  Windows app's `TodoTxt`, `TaskFile` and `TaskRows` ported with their tests (strict UTF-8, UTF-16 with surrogate
  pairs, calendar arithmetic and Finder's order instead of Windows' APIs), plus `TaskEdit` (the form's fields and the
  line they make, archiving) with its own tests.
- App: "Aufgaben" in the library (badge: due today or overdue; todo.txt tapped in the grid opens it too), the list
  (grouping, filters with counts, Erledigte anzeigen/archivieren, swipe and context menu, delete with Widerrufen,
  another list of the library), the form (projects and contexts from the list's names, priority, due date and time,
  the linked page), and in the editor "Aufgabe zu dieser Seite …" and the note's task list as a sheet.
- Sync: changes between syncs on the git queue, one sync 5 s after the last change.
- To check on the iPad: see [tasks.md](tasks.md#to-check-on-the-ipad).

## Milestone 8: the PDF, scans, reminders (done)

- [pdf.md](pdf.md): the background PDF's outline ("Inhaltsverzeichnis"), links (a finger tap: into the PDF or a web
  sheet), text selection and copying (a finger held on a word), scanned PDF pages read by Vision for the search (index
  format 3, tested), pages of another PDF or note inserted with the Windows app's rules (appended to the note's PDF
  between syncs), the document scanner (VisionKit: a new note, or pages of the open one) - the PDF and page gaps to the
  Windows app.
- Reminders for due tasks ([tasks.md](tasks.md#erinnerungen)): local notifications at `time:` or 8:00, off until
  switched on.
- To check on the iPad: [pdf.md](pdf.md#to-check-on-the-ipad); a reminder arriving and opening its list.

## Milestone 9: the rest of the Windows tools, opened folders (done)

- Rectangle selection (Auswählen: Lasso / Rechteck) and "PDF-Bereich als Bild kopieren" (a rectangle that selects
  nothing on a PDF page: the area as a picture of its size, pasted with "Einfügen"; PNG for other apps), the laser
  pointer (a fading red trail, 1/2/4 s, not written), the ruler ("Lineal" in the bar: moved with one finger, turned
  with two, snapping to 45°; strokes started at a long edge follow it) - [editor.md](editor.md).
- Any folder as a project folder ("Ordner öffnen …", [library.md](library.md#opened-folders-any-folder-as-a-project-folder)).
- To check on the iPad: the ruler's feel (moving it while the Pencil rests, an edge stroke at an angle), the laser on
  an AirPlay screen, a PDF area pasted onto graph paper; an iCloud Drive folder and a git client's folder opened, a
  note in it not yet downloaded, sync in an opened repository.

## Milestone 10: recolor, windows, the page a note was left at (done)

- Recoloring the selection's strokes ([editor.md](editor.md#recoloring-a-selection)), several windows (Split View with
  two notes) and notes opening where they were left ([library.md](library.md#windows-ipad)).
- To check on the iPad: two notes side by side in Split View, a window coming back after the app was closed, a note
  opened again from the other window; recolor a mix of pen and highlighter strokes and undo.
- Git by hand (user, 2026-12-10): "Automatisch synchronisieren" per workspace, off unless turned on; Commit (with a
  message), Pull, Push, Fetch, Synchronisieren in the menus and the sheet ([git-sync.md](git-sync.md#manual-or-automatic-user-2026-12-10)).
- Pencil pressure: an average touch writes the nominal width ([editor.md](editor.md)); to check on the iPad whether the
  widths feel right now.

## Milestone 11: iPad markup import/export (done)

- The Windows app's "PDF mit iPad-Anmerkungen importieren" and "Für iPad exportieren" (PencilKit/PaperKit ink in
  `/AAPL:AKExtras`, standard annotations with the original element), ported to `core/markup` on qpdf 12.4.2 (the
  Windows app's library and version, `tools/qpdf`), the same round trip ([ipad-markup.md](ipad-markup.md)).
- To check on the iPad: export "Für iPad", write on it with Markierungen in Files, import it again.

## Queue: feedback (TestFlight and the portal; acted on by the dev-portal's feedback agent - its docs/feedback-agent.md - in order, crashes first)


- 2026-12-12 18:30 UTC, iPad (iPad12,1, iPadOS 27.0.1), TestFlight AHXWTi-mo2XLkXuYDxZelE4:
  "Zusätzliche Radierergröße, quasi null Durchmesser, auf dem Bildschirm gleich groß; beim Hineinzoomen präzise löschen".
  Screenshot: eraser active on a zoomed graph, page 3 of 4. **Done:** remembered Präzise (bildschirmfest) size in
  the eraser options and compact size menu; one-screen-point radius converted with layout scale and zoom for
  erasing, outline and hover. Normal sizes clear precision; toolbar positions stay fixed. Core geometry/cut
  regressions and device checks documented ([editor.md](editor.md#exact-eraser)).

- 2026-12-12 18:21 UTC, iPad (iPad15,7, iPadOS 27.2.1), TestFlight AGre0cwTr2E6-fUXxGmIxMs:
  "Flächenfülltool … fehlt". **Done:** Formen → Fläche füllen draws closed freehand filled contours
  and fills existing single closed strokes by tapping inside. Uses ordinary Xournal++ fill-only strokes,
  undo/redo and autosave; format tests and device checks documented in [editor.md](editor.md).

- 2026-12-12 17:47 UTC, iPad (iPad12,1, iPadOS 27.0.1), TestFlight ADSwShag8UpWV5C0qxLvP04:
  "Werkzeugbuttons springen, wenn beim Werkzeugwechsel Farben und Optionen ein- und ausgeblendet werden".
  Screenshot: eraser selected in the vertical toolbar, page 3 of 3. **Done:** regular toolbar reserves fixed color
  and size slots, hiding unavailable controls inside them without collapsing the layout. Tool changes preserve
  bar height, tool positions and scroll content length, including with custom palettes and in short windows.
  Device regression checks documented ([editor.md](editor.md)); compact editing retains its fixed controls.

- 2026-12-12 16:42 UTC, iPad (iPad15,7, iPadOS 27.2.1), TestFlight AC9ZvytsFBKnfiNLIT3p12w:
  "Markieren nur mit Stift, nur mit Finger oder beides; neben der Seite immer scrollen, auf der Seite scrollen,
  wenn Finger nicht markieren dürfen". Screenshot: rectangle selection with an active selection on page 6.
  **Done:** Auswählen's menu offers remembered Nur Stift / Nur Finger / Stift und Finger (default), independent of
  finger drawing, for selection and transforms alike. One finger always scrolls when starting outside paper;
  on paper it scrolls when finger editing is off, including over selections/pictures. Pencil-only selection also
  suppresses finger PDF text holds. Palm rejection and two-finger scrolling/zoom remain. Shared input-rule regressions
  and device checks documented ([editor.md](editor.md#lasso-selection)).

- 2026-12-12 16:40 UTC, iPad (iPad12,1, iPadOS 27.0.1), TestFlight AFjBb6lLMBBj_8ZhBjEC_-U:
  "Tippen am oberen Bildschirmrand / Navigationsleiste scrollt unabsichtlich zum Dokumentanfang".
  Screenshot: page 3 of 3, with an arrow pointing at the upper bar. **Done:** disabled UIKit's status-bar
  scroll-to-top gesture for the document scroll view, in both editor and compact viewer; accidental taps keep the
  reading/writing position. Page 1 remains reachable through the navigator and "Gehe zu Seite …".
  Device regression checks documented ([editor.md](editor.md#moving-through-the-note-zurück--vorwärts-zoom-keyboard)).

- 2026-12-12 16:36 UTC, iPad (iPad15,7, iPadOS 27.2.1), TestFlight AHAcOwJHENdvoiVEBSRUGQs:
  "Linien als Linien bearbeitbar und nicht als Rechteck". Screenshot: a horizontal arrow selected with four rectangle
  corners. **Done:** individual straight lines and arrows show two endpoint handles; dragging an end changes length
  and direction around the fixed opposite end, dragging the shaft moves it. Existing undo, copy, recolor and .xopp
  persistence retain the stroke's identity and width; groups and other objects retain rectangular selection.
  Core geometry and page-edit regressions plus device checks ([editor.md](editor.md#editing-line-endpoints)).

- 2026-12-12 16:21 UTC, iPad (iPad12,1, iPadOS 27.0.1), portal AP_V_JbG6nvm12dPlACSaqQ:
  "Mehrere anpassbare Farbpaletten, installationsweit, auswählbar und mit Standardpalette für neue Dokumente".
  No screenshots attached. **Done:** palette selector in both editing layouts and a management sheet for creating,
  copying, renaming and deleting palettes, picking, editing, reordering and removing colors, and adding standard
  colors. Installation-wide library and new-note default; original tool colors remain available. The active palette
  travels as three optional .xopp root attributes, never overwriting the receiving installation's library; document
  palettes can be copied into it. Core regressions cover metadata validation and file round trips; editor docs include
  persistence, multi-window and device checks ([editor.md](editor.md#custom-color-palettes)).

- 2026-12-12 16:01 UTC, iPad (iPad15,7, iPadOS 27.2.1): "Bei Hintergrundsänderung abgestürzt".
  Build 56's crash log shows NSUndoManager rejecting an undo registration from a menu action; changing the paper
  registered outside a group while the editor disables event grouping. **Done:** paper changes use the editing tools'
  explicit undo-step registration, including the inverse during undo/redo. Each change stays one "Hintergrund" step,
  following its page identity. Device regression checks cover all paper choices, undo/redo, page moves and reopening
  ([documents.md](documents.md#page-navigator-and-full-screen)).

- 2026-12-12 10:35 UTC, iPad (iPad15,7, iPadOS 27.2.1): "Verschieben von Schrift über Seiten funktioniert nicht. Schrift wird zwar angezeigt aber kann nicht mehr verschoben werden".
  The screenshot shows handwriting moved onto the following page with Auswählen active. **Done:** dragging an existing
  selection across pages transfers its elements into the destination page's coordinates and keeps it selected there;
  the old implementation only moved coordinates on the source page. Undo/redo covers both pages in one step; releasing
  in a gap or outer margin resets the move. Core regressions cover handwriting, text and pictures, further editing,
  save/reopen and exact undo/redo; device checks documented ([editor.md](editor.md#lasso-selection)).

- 2026-12-11 17:50 UTC, iPad (iPad15,7, iPadOS 27.2.1): "Bilder auf Rand snapping".
  The screenshot shows a selected picture near the page's left edge. **Done:** pictures snap their actual edges to
  the four page edges during move and proportional resize, with an 8-screen-point distance independent of zoom.
  Finger and Pencil use the same preview and saved transform; dragging farther releases the snap. Core geometry,
  undo/redo and save/reopen tests and device checks added ([editor.md](editor.md#lasso-selection)).

- 2026-12-11 17:47 UTC, iPad (iPad15,7, iPadOS 27.2.1): "Markieren mit Finger durch langes drücken egal in welchem Modus man sich befindet".
  The screenshot shows a lecture PDF with the pen active. **Done:** long finger press selects PDF text in every tool,
  including Auswählen and finger drawing; unfinished finger edits are taken back. A tap dismisses the selection
  without editing; the Pencil clears it and writes immediately, with palm rejection retained. Tool and finger
  preferences stay unchanged; device regression checks documented ([pdf.md](pdf.md#selecting-and-copying-text)).

- 2026-12-11 15:01 UTC, iPad (iPad15,7, iPadOS 27.2.1): "Bild kann nicht kleiner gemacht werden".
  The screenshot shows a page-wide picture with corner handles outside the page. **Done:** selection frame touches
  reach the editor even outside the page, and the selection's page wins the hit test before ordinary pages.
  All four corners shrink proportionally with finger or Pencil; core regression tests cover corners at different
  zooms, picture shrink/save/reopen and undo/redo; device checks documented ([editor.md](editor.md#lasso-selection)).

- 2026-12-11 14:59 UTC, iPad (iPad15,7, iPadOS 27.2.1): "Bild kann nicht verschoben werden. Am besten wär mit dem Finger verschiebbar".
  The screenshot shows Auswählen active. **Done:** finger selection works independently of finger drawing;
  a picture can be grabbed and moved directly, the selection's corners resize it. Two fingers scroll/zoom and cancel
  an unfinished finger move. Drawing tools retain the user's finger preference; picture move/undo/redo regression
  test and device checks added ([editor.md](editor.md#lasso-selection)).

- 2026-12-11 10:02 UTC, iPad (iPad15,7, iPadOS 27.2.1, build 50): "Beim Seite löschen abgestürzt".
  The crash log shows a C++ exception during a synchronous scroll callback from the relayout's zoom reset:
  the old page frames/views still referred to the document before deletion. **Done:** invalidate frames on page
  changes, remove old views before resetting zoom, and expose the new frames only after relayout is complete;
  deletion/undo/redo snapshot tests and device regression checks added ([documents.md](documents.md)).

- 2026-12-10, iPad (iPadOS 27.2.1): "Gezeichnete Linien automatisch verbinden und Snapping auf horizontal/vertikal,
  alles ein- und ausschaltbar" - the screenshot: axes drawn with the straightened line, the corner and the arrow heads
  not quite meeting. Wanted: a stroke's ends snap to nearby stroke ends (and lines to their corner), straight lines snap
  to horizontal/vertical within a few degrees; each a switch in the pen's options. **Done** (build 36+,
  [editor.md](editor.md#connecting-ends-snapping-to-the-axes)).

- 2026-12-10 12:55 and 12:57, iPad: "Unabsichtliche Löschung von Zeichen, wenn man am Bildschirm ankommt" and "Beim
  Zoomen wird rückgängig gemacht" - the screenshots: the last character gone and redo enabled, i.e. an undo fired.
  Cause: the two-finger undo tap ran alongside pinch and pan and was only blocked while the Pencil was down - a short
  pinch, or the resting hand lifting right after a character, was an undo. **Done:** the undo/redo taps are removed,
  the bar's buttons remain (user: "es reicht der Button"; build 41+).

- 2026-12-10 14:26, iPad: "Kann keine unterordner erstellen" - the screenshot: an empty folder "Neuer Ordner", the
  toast "Die Datei „Neuer Ordner“ existiert nicht.". Cause: a new folder tapped open while its name was still being
  typed - the folder view kept the old path, the rename then moved the folder away from under it, and everything created
  in it failed. **Done:** a tap while naming ends the naming first; a folder shown follows its rename or move; a folder
  that is gone goes back to the nearest one still there (build 42+).

- 2026-12-10 14:10, iPad: "Pfeile auch automatisch erkennen wenn länger gehalten wird" - the screenshot: an arrow drawn
  in one stroke. **Done:** holding still makes the stroke its shape (arrow, rectangle, triangle, circle, ...) when it is
  one, alone or with a shaft drawn before; else a straight line as before ([editor.md](editor.md); build 42+).

- 2026-12-10 15:39, iPad: "Automatisierte Linien gleich dick wie per Hand gezeichnete" - straightened lines and held
  or recognized shapes are drawn at full pressure (1.75 times the pen's nominal width), handwriting at average pressure
  near the nominal width. Wanted: the same width. **Done:** every stroke without pressure - straightened lines,
  shapes, the Formen tool, a finger's or USB-C Pencil's stroke - is as wide as average writing (core
  `InkWidth::EvenWidth`); the highlighter keeps its width (build 44+).

- 2026-12-10 15:05, iPad: "Farbänderung funktioniert nicht" - the screenshot: a lasso selection, the palette without
  colors. Wanted: the colors shown with the lasso; a tap recolors the selection. **Done** (build 44+,
  [editor.md](editor.md#recoloring-a-selection)).

- 2026-12-10 15:01, iPad: "Einrastfunktion bei 90 und 0 Grad und snapping" - the screenshot: arrows and lines of the
  Formen tool slightly tilted, their ends not meeting. Wanted: the shape tool's lines snap to horizontal/vertical and
  their ends to nearby ends, as the pen's straightened lines do. **Done:** line and arrow snap while dragged, the
  pen's two switches also in the Formen menu (build 44+, [editor.md](editor.md#connecting-ends-snapping-to-the-axes)).

- 2026-12-10 16:15, iPad: "Wenn man sich die Seiten anschaut und dieses Fenster dann wieder schließt ist man im
  Vollbildmodus und kommt nicht wieder heraus" - the screenshot: the editor without its bar (no Vollbild button, no exit
  button: not the full screen mode). Cause: the page navigator hid its navigation controller's bar on load - as the
  sidebar child that is the editor's. **Done:** only the sheet's own bar is hidden (build 45+).

- 2026-12-10 16:11, iPad: "Es ist nicht offensichtlich, wie man kopierte Dinge wieder einfügen kann" - pasting was
  only a lasso tap on an empty place (and Cmd+V). **Done:** "Kopiertes einfügen" in the bar's + menu, and a toast after
  copy and cut saying where (build 45+, [editor.md](editor.md#lasso-selection)).

- 2026-12-10 17:35, iPad (9th generation): "Scrolling rastet beim loslassen auf nächste Seite ein anstatt smooth
  auszulaufen" - the screenshot: the page shifted right, cut at the right edge. Cause (build 44's zoom below the
  width): the page width was taken minus the scroll view's adjusted insets, which now include the centring insets that
  depend on that width - the pages were laid out narrower and off-center, and each layout pass that changed the width
  re-laid them out and jumped to the page's top. **Done:** the width is the safe area's only (build 46+).

- 2026-12-11 08:29, iPad (9th generation): "Stift Druck Sensitivität ist zu stark, das führt oft zu inkonsistenten
  Strichstärken und Knubbeln am Anfang und Ende von Linien" - wanted: a gentler pressure curve, or a "Kugelschreiber"
  without pressure, ideally a setting for the sensitivity. The screenshot: handwriting with strongly varying widths. **Done:** "Druck" in the pen's and pencil's options - Aus (wie
  Kugelschreiber), Leicht (default), Stark - and smoothed pressure ([editor.md](editor.md); build 49+).

## Milestone 12: the code review of 2026-12-10

A review of the whole app (git sync, iPad markup, editor, the Windows app's features). Fixed (build 43+):

- Git, manual mode: nothing commits or pushes behind the user any more - a changed sign-in, a conflict's answer
  (`Conflicts::ResolveByPulling`), a retry or timer planned before auto-sync was switched off, a run joined behind
  another all fetch or pull only. Fetch and push no longer hold the open notes; transfers time out (15 s / 60 s); a
  rebase left by a stopped app is aborted by the next step; tokens are stored per repository; a pull over a local change
  names the note; detached HEAD, unborn branch and missing upstream say so ([git-sync.md](git-sync.md)).
- The background PDF's own annotations are drawn on screen and in every export ([pdf.md](pdf.md#its-own-annotations)).
- Export sheet: one export at a time. Markup import: limits against hostile files, one import at a time, the source's
  temporary copy removed, the kept annotations counted ([ipad-markup.md](ipad-markup.md)).
- Notes open off the main thread; an open note notices changes by other apps and asks ([library.md](library.md));
  an error log and iOS's crash reports kept on the device, shared on request ([library.md](library.md#error-log)).
- Editor: see the build 42 entry above (snapping, recolor) plus the measurements gesture never while writing and no
  thick or thin start of a pressure stroke.

Correctness fixes (build 47+): `Workspace::Connect` no longer talks to the server after its first push (the
remote-tracking branch is written from what was pushed) - a failure there left the server's commit and a retry was
refused as "not empty"; renaming, moving, deleting or removing a folder in or around a workspace git works in is refused
with a toast; Zurück / Vorwärts forget their places when pages are inserted, removed or moved; Ganze Seite shows the
page from its top; the note search drops an old query's hits at once, searches again after page changes and asks the
index for the open note's hits only.

Left from the review (smaller, in this order):

- The sync sheet reads a workspace's remote URL and sign-in on the main thread; the workspace state (status, two
  diffs, a predicted rebase) is recomputed on every library change - cache it per HEAD and index.
- libgit2 does not coordinate its writes with file providers (a workspace inside iCloud Drive).
- Markup import: overlapping pictures rewrite the source PDF once per overlap round; the export holds the PDF about
  three times in memory.

## Then: what the Windows app has and the iPad not yet (review 2026-12-10)

In this order:

1. ~~Search inside the open note~~ **done** (build 44: the editor's magnifier, Cmd+F; [documents.md](documents.md)).
2. ~~A page's background changed afterwards~~ **done** (build 43, the page navigator's "Hintergrund").
3. ~~Back and forward after jumps, zoom presets~~ **done** (build 44, [editor.md](editor.md#moving-through-the-note-zurück--vorwärts-zoom-keyboard)).
4. ~~Keyboard shortcuts~~ **done** (build 44).
5. Dark PDF (the PDF's brightness inverted in dark mode, as the Windows app's DarkPdf).
6. Protractor (Winkelmesser) and square eraser: done (build 44). Still open: "PDF-Bereich als Bild kopieren" options (with the notes, backing, frame).
7. Lasso across pages.
8. Manual git: the changes to be committed, the history, restoring an older version, per-file conflict answers.
9. App-layer tests: library naming and trash, input policy, reminders, sync backoff, the PDF export - moved into the
   core where they can be.
10. Localisation (English) and a VoiceOver pass over library, page navigator, task list and sync sheet.

## Then

- A home-screen widget (needs a WidgetKit extension: SwiftUI, so a Swift toolchain this Mac does not have yet).

- An end-to-end push check against a real GitHub repository.
- TestFlight: built and uploaded from the 10.9 Mac ([testflight.md](testflight.md)); App Store release later.
