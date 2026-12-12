# Architecture

Xournal Studio for iPad is a native UIKit app (Objective-C and Objective-C++, ARC, layout in code) on top of the
its own C++ core (`core/`, which started as Xournal Studio for Windows' core: [core-origin.md](core-origin.md)). It is one universal app (bundle id
`tools.robs.xournalstudio`, iPhone and iPad); the target device is an iPad (10th generation: A14, 4 GB, 2360 x 1640 at
60 Hz) with an Apple Pencil (1st generation: pressure and tilt; USB-C: no pressure).

**Everything runs on the device.** Rendering, storage, search, export, sync: nothing depends on the Mac or the
tailnet. The development portal is only how the app is installed and updated; its update check is optional and
silent ([build.md](build.md)). Portal builds also take feedback: after a screenshot the app asks "Feedback senden?"
and sends a comment and, if wanted, the picture to the portal (`app/Update/XSPortalFeedback.h`), which acts on it like
TestFlight feedback. A tester's sign-in comes from the Portal app's shared Keychain group; the TestFlight build has
neither (TestFlight has its own screenshot feedback).

## Layers

```
app/App        main, app and scene delegate: the window, files handed to the app
app/Library    the file management (XSLibrary), its grid and actions, thumbnails, folder picker, folder watcher
app/Editor     the editor: scroll view of pages, tiled page views, the tools (ink, eraser, lasso, shapes, text: one class
               each behind XSEditorTool), the live ink canvas, the selection's chrome, the tool palette and installation-wide color palette library (docs/editor.md);
               its categories: input (+Input), page navigator + full screen (+Pages), pictures (+Pictures), bars +
               export (+Commands)
app/Metrics    the editor measuring itself: signposts, counters, the debug overlay
app/Pages      the page navigator and its bounded page thumbnails (docs/documents.md)
app/Export     PDF and portable .xopp export, the "Teilen und exportieren" sheet
app/Import     pictures from Photos, Files, the clipboard, drag and drop (decoding and the format written); the document scanner
app/Search     full-text search: the index kept up to date, handwriting, picture and scanned-PDF recognition (Vision), the results
app/Pdf        the background PDF beyond drawing (PDFKit): outline, links, text selection (docs/pdf.md)
app/Render     XSPageRenderer: Core Graphics drawing of a page's render list (shared by editor and thumbnails)
app/Document   XSDocument (open .xopp, ink stores, undo, autosave; the tools' edits in +Editing), XSRenderList
app/Update     the optional update check against the portal and its banner
app/Sync       the git sync: when (XSSyncCenter), the core's calls (XSGitBridge), setup and details sheets
app/Tasks      the tasks of a todo.txt: the list, the form, XSTaskList, the reminders (docs/tasks.md)
core/          the C++ core: base (errors, log, text, paths, a bounded cache), model (the .xopp document, page
               edits, page ranges, portable copies, picture placement; a page's ink layer InkStore and the tools'
               logic: PageEditor, StrokeCut, ToolGeometry, ShapeRecognizer, ShapeQueue), io (gzip, files, XML), search
               (matching, page texts, the full-text index), tasks (todo.txt: file, rows, edits; docs/tasks.md), git
               (the sync on libgit2, docs/git-sync.md)
```

Dependencies point downwards only: Library and Editor use Document and Render; Document uses the core; nothing in the
core knows UIKit. Files stay small (one job each, a few hundred lines at most).

## Ink: lossless by construction

- The **document is the truth**: the .xopp XML tree of the core, which keeps every element, attribute,
  comment and whitespace it read. The app never re-encodes what it did not change.
- A page's strokes that can be ink live in the core's `InkStore` (its `InkView`, as InkPages is on Windows);
  saving writes them back through the core's `PageInk`, which keeps each unchanged stroke's original element.
  Strokes ink cannot hold (filled, dashed, other caps) are drawn from the file and never touched.
- Drawing uses the core's `StrokeShape` - the same description the Windows app's screen and PDF export draw - so a
  stroke looks the same on both. New strokes are written exactly as upstream Xournal++ writes a pen stroke: the
  tool's width at full pressure plus one width per segment (pressure), or one width (no pressure).
- **Tools change the model through the core's `PageEditor`** (erase, select, move/scale, delete, copy/paste, texts):
  every change returns what undoes it as plain data (`PageSwap`, `PagePlacement`), so undo/redo is exact - original
  elements and their places come back - and the logic is unit-tested with snapshot round trips (`tools/core-test`).
- **Why not PencilKit:** `PKStroke` resamples and smooths points, has its own ink models and widths, no per-segment
  widths, dashes or fills, and rewrites strokes it erases. Round-tripping .xopp through it would lose exactly what the
  format stores. A custom layer on Core Graphics keeps the file's data as it is.

## Apple Pencil, latency and memory

- **Samples:** every coalesced touch (the Pencil's 240 Hz) is kept; predicted touches are drawn ahead and replaced by
  the real ones. `preciseLocationInView`.
- **Tilt** (the pencil tool): altitude and azimuth of every sample shape the segment widths, which is how they are
  stored - Xournal++ has no tilt (`core/model/PencilTip`, [editor.md](editor.md#bleistift-tilt-baked-into-widths)).
- **Pressure** when the samples carry force (Pencil 1st gen): per-segment widths, as Xournal++. Without force (Pencil
  USB-C): one even width, what average pressure writes (`InkWidth::EvenWidth`) - a regular Xournal++ stroke without
  pressure; straightened lines and shapes too. Decided per stroke from the samples,
  never from a device model. The highlighter always has one width (as in Xournal++).
- **Live stroke:** a transparent canvas over its page redraws only the area of the new segments
  (`setNeedsDisplayInRect:`). When the Pencil lifts, the stroke goes into the document, is drawn into the page's tiles
  synchronously, and the canvas is removed in the same frame - no flicker.
- **Tiles:** each page is drawn in 512 px tiles at a power-of-two resolution of the zoom, on a background queue (two
  at a time), only for the visible area; tiles that leave the screen are released. A new stroke is drawn into the
  existing tiles instead of re-rendering them; other changes re-render the tiles they touch.
- **Pages:** only the pages in sight (and one beyond each end) have views. PDF pages are drawn by Core Graphics
  straight into tiles; nothing whole-document is held as pixels. A memory warning drops all tiles.
- **Idle:** no timers or display links run while nothing happens (the autosave timer exists only for 2 s after a change;
  the hold-to-straighten timer only while the Pencil is down).
- **Tiles under a stream of changes** (the eraser): a tile being rendered is never cancelled; it finishes and renders
  once more, so erasing shows progress at the render rate instead of waiting for the Pencil to stop.

Measuring (frame time, memory) on the iPad: Instruments is not available here (no Xcode), so the numbers come from the
app itself - signposts and a debug overlay (three-finger long press, [editor.md](editor.md#measuring-on-the-ipad)).

## Saving

Autosave, as iPad apps do: 2 s after a change, when leaving the document and when the app goes to the background (with
a background task to finish). The snapshot is taken on the main thread (it reads the ink), written on a serial queue
by the core's `DocumentFile::Write` - gzip, `<file>~` first, then renamed over the file - so a crash never leaves a
half-written note. Writes are coordinated with `NSFileCoordinator` (the Files app sees the same folder).

## iPhone and narrow windows

Size classes, not device checks (`XSEditorViewController+Modes`): regular width is the full editor (palette, undo,
pages, pictures); compact width (iPhone, narrow Split View, Slide Over) opens the viewer, and "Bearbeiten" turns on
light editing - a bottom palette (pen, highlighter, eraser, color/size, undo, redo) written with one finger. A quick
note opens in it directly. The pages' width depends only on the size class, so changing modes moves nothing; a
rotation or a Split View resize lays the pages out once, keeping the page in sight ([editor.md](editor.md)).

## Input

The selection tool has its own remembered Pencil/finger/both input choice. Other tools accept the Apple Pencil; fingers write by `XSInputPolicy`'s rules (the user's switch, else automatic: not once a
Pencil has written on the device). Palm rejection is by rules too: scrolling is off while the Pencil writes, a writing
finger's stroke is taken back when the Pencil or a second finger comes. Margins always scroll with one finger; paper requires two when fingers edit. Pencil
hover shows where the Pencil would write on iPads that report hover ([editor.md](editor.md#input-pencil-fingers-palm-rejection)).
