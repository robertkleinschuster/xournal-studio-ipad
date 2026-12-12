# The background PDF: outline, links, text, scans, pages of other files

A lecture PDF is what most notes are written on. Beyond drawing it (the renderer, [architecture.md](architecture.md)),
the editor reads it with PDFKit (`app/Pdf/XSPdfBackground`), as Xournal Studio for Windows does with PDFium and
Windows.Data.Pdf. Points and rectangles are converted to page units by the same transform the renderer draws through
(`app/Render/XSPdfPlacement.h`: crop box, `/Rotate`, scaled to fit as Xournal++ does), so a link or a selection lies
exactly where it is drawn, also on turned and scaled pages.

## Its own annotations

Core Graphics draws a PDF page's content only, never its annotations - an earlier iPad's Markierungen, stamps,
filled-in form fields were missing on screen and in every export (review 2026-12-10). The note's PDF is therefore
opened for drawing with its annotations drawn into the pages (core `pdf::WithAnnotationsDrawn`, qpdf's
flattenAnnotations, tested; `xs::OpenPdfForDrawing`): only when some page has an annotation with an appearance, only up
to 256 MB (larger ones draw as before), hidden ones left out as viewers leave them out. The PDF file itself is never
changed; PDFKit (outline, links, text) still reads the original. Opening a note reads it off the main thread
(`XSDocument openURL:done:`): the library stays responsive, a note that takes longer says "Wird geöffnet …".

## Outline (Inhaltsverzeichnis)

When the PDF has an outline, the bar shows "Inhaltsverzeichnis" (next to Vollbild; iPad and iPhone): the outline as an
expandable list (a popover on the iPad, a sheet on the iPhone; a short top level opens on its own), each entry with the
note's page it leads to. An entry goes to the **first note page that shows its PDF page**; a heading without a page of
its own opens and closes. PDF pages the note does not show are listed without a number and do nothing.

## Links

A finger tap on a link (a few points of slack: a finger is not a cursor): a link into the PDF scrolls to the note page
that shows that PDF page ("PDF-Seite n ist nicht in der Notiz" when none does); a web address opens in the app's
browser sheet (`SFSafariViewController`: the note stays open behind it); other addresses (mailto:) go to their app.
Only fingers that do not write: while fingers write, or with the text tool, a tap is the tool's; the Pencil always
writes.

## Selecting and copying text

A finger held on a word of the PDF (0.45 s) selects it; moving the finger without lifting extends the selection in
reading order (PDFKit's `selectionFromPoint:toPoint:`); while selecting, the page does not scroll. Lifted: the edit
menu with **Kopieren** (plain text to the clipboard) and **Ganze Seite** (the page's whole text). A tap anywhere ends
the selection without drawing, erasing or placing text. The selection is one page, read-only, and never part of the
note. Long press works in every tool, including Auswählen (unless its **Auswählen mit** option is **Nur Stift**),
with finger drawing both on and off, and in the compact
viewer and light editor. An unfinished finger action is abandoned when the hold recognizes (erased strokes restored,
no undo step); the selected tool and finger drawing preference stay unchanged. A hold away from PDF text keeps the
tool's normal behavior. While the Pencil writes, holds are ignored for palm rejection; putting the Pencil down ends
the finger's selection gesture and clears its selection before writing.

Regression checks on the iPad (also in compact width):

- In each tool (Stift, Bleistift, Textmarker, Radierer, Auswählen in both modes, Formen, Text, Laserpointer), hold a
  PDF word for 0.45 s, drag over several lines, lift and copy. Repeat with finger drawing on and off. The tool stays
  selected; no dot, shape, text box, erased ink or undo step remains from the hold.
- With text selected, tap elsewhere: selection disappears without a tool action. Write with the Pencil: selection
  clears and the Pencil writes immediately. Put a finger down while the Pencil is writing: no PDF selection starts.
- Drag promptly to draw/select or scroll as before; pinch to zoom, then hold a word again. Hold blank paper or a
  scanned PDF without a text layer: no text selection. Check copy and Ganze Seite on a rotated, zoomed PDF page.

## Scanned PDFs in the search

A PDF page whose text layer is empty (a scan: old exams, photographed sheets) is drawn gray at 300 dpi (at most 4096 px)
and read by Vision, like handwriting and pictures (`XSPdfScanText`, after them in the same one-at-a-time background
queue). The result is stored as that page's PDF text (search index format 3, `SearchIndex::ScansToRead` /
`StoreScanText`, tested): hits say "PDF"; a page is read once per PDF (path, size, date); only pages a note shows are
read; nothing legible counts as read.

## Pages of another PDF or note

"Seiten aus PDF oder Notiz …" (the editor's "+": after the page in sight; the page navigator's "Davor/Danach
einfügen"): the library's PDFs and notes (the app's own searchable list, not the system's picker), then the chosen
file's pages as thumbnails to tick ("Alle auswählen"); "n einfügen". The rules are the Windows app's, because upstream
Xournal++ has **one background PDF per note**:

| The pages come from | What happens |
|---|---|
| the note's own PDF | the pages refer to it |
| a note without PDF takes pages of a PDF | the note takes that PDF as its PDF |
| another PDF | the chosen pages are **appended to the end of the note's PDF** (PDFKit, written next to it and swapped in, coordinated with the Files app, between syncs - git may be working on the file); its existing page numbers stay, so other notes using it stay right |
| another note | its pages are copied with everything on them (core `CopyPages`); its PDF pages are appended the same way |

The pages are one undo step; appended PDF pages stay in the PDF (unused after an undo), as on Windows.

## Scanning

"Dokument scannen" (the library's "+") and "Seiten scannen" (the editor's "+"), with VisionKit's document camera
(edges found, perspective corrected; `app/Import/XSScanner`). The scan is a PDF: one page per sheet, the sheet's
proportions at A4 width, each picture JPEG at most 2480 px on the long edge. In the library it is saved as
"Scan <date>.pdf" in the folder and opens as a new note for it, as any PDF does. In the editor, a note without PDF
takes the scan as its PDF ("<note> Scan.pdf" next to it); a note with one gets the scanned pages appended (above) and
the scan itself is not kept. The search reads the scan (above). The camera is asked for once
(`NSCameraUsageDescription`); nothing leaves the device.

## To check on the iPad

The outline of a real lecture script (nesting, entries without pages); links in a script (internal and web) with the
finger, also while zoomed; text selection over several lines and columns, on a turned page; search hits in a scanned
exam; inserting pages of another PDF into a note with a PDF (the note's PDF grows, other notes on it unchanged) and of a
note with its own PDF; a scan of two sheets as a new note and into an open one.
