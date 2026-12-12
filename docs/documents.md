# Document features: pages, export, pictures, search

Everything happens inside the app ("never leave the app"); the Files app and the system's pickers are only bridges to
other apps, never required. All of it runs on the device.

## Page navigator and full screen

- **Navigator** (`app/Pages`): the open note's pages as thumbnails. Regular width (iPad): a sidebar at the trailing
  edge, the pages make room for it; compact width (iPhone): a sheet (medium/large). Tap goes to a page; the page in
  sight is highlighted and kept in view.
- **Editing** (regular width only - the iPhone is the viewer): a page's menu inserts before/after it - "Leere Seite"
  (the document's ruling: the last ruled page's background as written, graph paper when there is none), "Wie Seite n
  (Hintergrund)" (that page's background exactly, also a PDF page or a picture), "PDF-Seite …" (a page of the note's
  PDF, its size) - or deletes it; **Hintergrund** changes a page's paper (Leer, Kariert, Liniert, Gepunktet - as the
  Windows app's Seite -> Hintergrund only the `style` attribute: color and ruling parameters stay; not offered on PDF
  and picture pages; undoable, unlike on Windows); "+" in the navigator inserts after the page in sight; pages are
  moved by dragging.
  Every edit is one undo step (the editor's undo button, and "Widerrufen" after a delete). "Seite anfügen" in the
  editor's "+" uses the document's ruling too.
- **Model:** `core/model/PageEdits` (tested). A page moves with its element, ink and references; what depends on the
  order is written from the order at save time (only the first PDF page names the file, a picture "clone" names an
  earlier page), so a reordered note is written as upstream writes one. In the app each page has a slot (ink layer,
  render list, identity, revision); undo steps name pages by identity, so stroke undo survives page moves.
  The editor invalidates its frames as soon as the page order changes, removes old page views before resetting zoom,
  and publishes the new frames only after the content size and zoom are restored. UIKit's synchronous scroll
  callbacks therefore cannot render a deleted page through an old index during relayout.
- **Thumbnails** (`XSPageThumbnails`): rendered only for cells in sight, one at a time at utility priority with the
  editor's renderer, in a cache with a hard budget of 16 MB of pixels (`core/base/LruCache`, tested), keyed by page
  identity + revision; a request whose cell left the screen is dropped; a page being written on is re-rendered once
  the writing pauses (1 s), not per stroke; memory warnings empty the cache.
- **Full screen:** hides the navigation bar, the status bar, the home indicator and the page label; the palette
  stays (it is for writing). A "Vollbild beenden" button stays in the top corner.

Page-deletion regression checks: core tests cover deleting the first, middle and final page and restoring their
contents exactly through undo/redo. On an iPad, repeat these with the navigator open at page width, zoomed in and
zoomed out (several pages visible), including deleting page 2 of a two-page note. Check "Widerrufen", undo/redo,
inserting and dragging pages, then rotating or resizing the window: the page shown, its highlight and thumbnails
must agree, with the zoom preserved. These UIKit callback checks require a device; the Mac core tests do not run UIKit.

Background-change regression checks (TestFlight 2026-12-12, "Bei Hintergrundsänderung abgestürzt"):
the editor turns event grouping off, so changing the paper uses the same explicitly grouped undo registration as
the editing tools. Undo/redo uses the manager's existing group; each change remains one step named "Hintergrund".
On an iPad:

- Open a note with handwriting, show the navigator and change its paper through Leer, Kariert, Liniert and Gepunktet,
  including the first edit after opening and after undoing all edits. The page and thumbnail must update without a crash.
- Undo each change separately, then redo each one; handwriting, paper color and ruling parameters must stay intact.
  Choosing the current paper again must not add an undo step. Save and reopen to check the final paper.
- Change the paper, move its page in the navigator, then undo/redo both edits: the background must follow that page.
  PDF and picture backgrounds must still have no paper menu.

These menu and NSUndoManager checks require iOS; `tools/core-test` on OS X 10.9 does not run the app layer.

## Export (`app/Export`)

"Teilen und exportieren" (the editor's share button; a note's context menu in the library):

| | |
|---|---|
| PDF | all pages, the page in sight, or a range ("1–3, 5", "4-"; `core/model/PageRange`, tested) |
| Notiz (.xopp) | the note as saved, with its PDF (and picture backgrounds) copied next to it and referred to by name (`core/model/PortableCopy`, tested) - it opens in Xournal++ and the Windows app as it is |
| Where | "Teilen …" (the share sheet: AirDrop, Mail, other apps, also "In Dateien sichern"), "In Dateien sichern …", and for a PDF "In der Bibliothek sichern …" (the app's own folder picker) |

**PDF: Core Graphics, no qpdf.** The editor's renderer (`XSPageRenderer`) draws each page into a `CGPDFContext`: the
background PDF page is drawn with `CGContextDrawPDFPage` and stays vector (its text stays text), strokes are paths
with their per-segment widths, highlighters keep their transparency, texts are Core Text (embedded fonts,
selectable), pictures embedded. One renderer for screen, thumbnails and export means the PDF looks exactly like the
screen. qpdf (the Windows app's way) would only be needed to copy the source PDF's pages object-for-object
(annotations, links, outlines); that is not needed for a printable, searchable export and would add a dependency.
Memory: one page's render list at a time (`releaseRenderOfPage:`).

**Exports are not part of the library:** they are written to `Caches/Export` (one export at a time; removed at the
next export and at launch), never into the synced workspace - unless the user saves one there with "In der
Bibliothek sichern …", which is then an ordinary file of that folder (and synced like any). The note is saved before
it is exported.

## Pictures (`app/Import`)

- Onto the page in sight: the editor's "+" -> "Bild aus Fotos" (PHPicker: no photo library permission, only the
  chosen photos reach the app), "Bild aus Dateien", "Bild aus Zwischenablage" (also Cmd-V with a keyboard), and drag
  and drop onto a page (placed where it is dropped). Placement as the Windows app places a pasted picture: a pixel is
  72/96 pt, larger than the page -> as large as the page fits, centered, moved inside the page
  (`core/model/PicturePlacement`, tested). One undo step per picture.
- As a new note: the library's "+" -> "Bild als neue Notiz" (Fotos, Dateien, Zwischenablage), or pictures dropped
  from another app into the library. The page has the picture's proportions and fits into A4 (portrait or
  landscape), plain white, the picture covering it - as a PDF import makes pages of the PDF's size. Named after the
  picture.
- **What is written** (`XSPicture`, decided from the source format, never from the content): PNG and JPEG that are
  upright and at most 2480 px on the long edge (A4 width at 300 dpi) are written unchanged; anything else is decoded
  once at most 2480 px with its EXIF turn applied and written as JPEG (photo formats without transparency: JPEG,
  HEIC/HEIF) or PNG (everything else). The data goes into the note's `<image>` element (base64), as upstream writes
  pictures - no extra files in the library, nothing extra for git. Xournal++ 1.2+, the Windows app and this app read
  both formats.
- PDF import is unchanged ("PDF oder Notiz importieren …", share sheet, drag and drop): a PDF becomes a new note next
  to it.

Pictures can be moved directly with one finger while **Auswählen** is active, even with finger drawing off;
two fingers scroll and zoom. Tap a picture to show its selection frame and resize with its corners, including corners outside the white page
([editor.md](editor.md#lasso-selection)).

## In the open note ("In Notiz suchen", `app/Search/XSNoteSearch`)

The magnifier in the editor's bar (and Cmd+F with a keyboard), as the Windows app's search pane: every place a text
stands in the open note - its typed texts and its PDF's text with where they are, its handwriting and the text in its
pictures from the library's index (the page only; what is recognised so far) - listed page by page with the text around
it ("Seite 3 · PDF"). Case, diacritics and width are ignored as in the library's search. A chosen hit's page comes into
view, the hit itself scrolled into sight and marked in yellow for a few seconds; on the iPad the list stays open beside
the note (one hit after the other), on the iPhone the sheet closes. The PDF is searched with its own PDFKit document on
a queue of its own (at most 200 hits a page), so the note stays responsive; a query waits for a short pause in typing.
A changed query empties the list at once (Search or a tap never opens an old query's hit); pages inserted, removed or
moved search again (the page numbers changed). The index is asked for the open note's hits alone
(`SearchIndex::Find(query, limit, note)`, tested), so other notes' hits never use up its limit.

## Full-text search (`core/search`, `app/Search`)

The library's search field shows "Titel" (names, as before) and "Im Inhalt": pages whose typed texts, PDF text,
handwriting or pictures contain the query, with the passage (match in bold), the page and the source ("Text", "PDF",
"Handschrift", "Bild"); a hit opens the note at that page - for a picture, the page the picture is on.

- **Matching** (`TextMatch`, tested): case, diacritics and width ignored, ß = ss (Core Foundation's folding, German
  locale, per character so every match maps back to the original text), whitespace runs and line breaks as one space.
- **Sources:** typed texts (`<text>`, `<link>`) from the file; the PDF's text per page by PDFKit, extracted once per
  PDF (key: its place in the library, size, date); handwriting by Vision (`VNRecognizeTextRequest`, accurate,
  `de-DE` + `en-US`, language correction) on the page's written strokes drawn black on white (2 px per point, at most
  4096 px; highlighters left out - shapes are read, not colors); **pictures** by the same Vision request
  (`XSTextRecognition`, shared) on every `<image>` of the page, bottom to top, decoded as the page draws it (the stored
  pixels, no EXIF turn) at most 2480 px on the long edge (the app's own limit for pictures it writes), one picture at a
  time. `<teximage>`s (typed formulas, copied PDF areas) are not read.
- **Caching:** the index (`SearchIndex`, tested: lookup, staleness, recognise-once, pruning, stored form) lives in
  `Caches/SearchIndex.bin` - never in the library, never synced, rebuilt if lost or unreadable. A note is read again
  only when its size or date changed; handwriting is stored per *key* = hash of the page's written strokes and size
  (`InkKey`), so a page is recognised once, whatever happens around it (other pages edited, the note renamed, moved
  or duplicated); a page's pictures likewise per key = hash of its `<image>` elements' data in drawing order
  (`PictureKey`: moving or scaling a picture does not read it again, changing or adding one does); notes, PDFs and
  recognised texts that are gone are pruned, so the index stays as big as the library. Index format 3 (scanned PDF
  pages, [pdf.md](pdf.md#scanned-pdfs-in-the-search); an index of an older format is simply built again).
- **When it works** (no timers, no idle work): when the search opens (changed notes are read, new PDFs extracted),
  when a note is closed (that note, if there is an index), and after either, pages with new handwriting or new
  pictures are recognised one at a time at background priority (one queue, one Vision request at a time: a page's
  handwriting, then its pictures), loading each note once for its pages; paused while the app is in the background.
  Searching only reads the index in memory and never waits; results update as recognition goes on, and the footer
  says how many pages are left.
- PDF pages without a text layer (scans) are read by Vision once ([pdf.md](pdf.md#scanned-pdfs-in-the-search)).
- Not indexed: PDFs without a note (they become a note when opened); background pictures (`<background
  type="pixmap">`) and `<teximage>`s.
