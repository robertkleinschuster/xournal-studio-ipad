# iPad markup: import and export

The Windows app's "Datei → PDF mit iPad-Anmerkungen importieren" and "Datei → Für iPad exportieren", ported so that both
apps produce and read the same files (user, 2026-12-10: "der iPad Import/Export wäre wichtig"). A PDF goes to an iPad
(Files, Mail, Notes: "Markierungen"), is written on there, and comes back as a note - and back again, without end.

## The port

The code is the Windows app's, taken at commit `3917331` and kept diffable: the same paths, namespaces and file names.

| Windows app | iPad app | Changes |
|---|---|---|
| `import/` (BinaryPlist, BinaryPlistWriter, PencilKitDrawing, AppleMarkup, AppearanceText, PdfMarkupImport, IpadElements, IpadExport) | `core/import/` | base64 (the core's `Base64` instead of wincrypt), errors (errno codes instead of HRESULTs), the PDF date (`std::chrono` instead of `GetSystemTime`), a text annotation's box (`pdf::TextArea` instead of DirectWrite's `TextBoxLayout`) |
| `pdf/` PageFrame, DocumentExport, the types of PdfExport.h | `core/pdf/` | the types unchanged; the drawing is the platform's (below) |
| `pdf/` PdfAreaRenderer (Windows.Data.Pdf) | `core/pdf/src/PdfAreaRenderer.mm` | the same interface: qpdf flattens the annotations (Core Graphics draws none), Core Graphics renders, ImageIO writes the PNG |
| `pdf/` PdfExport (qpdf + DirectWrite + WIC) | `app/Export/XSPdfPages.mm` | `pdf::ExportToMemory` / `Export` / `TextArea` on the editor's renderer (`XSPageRenderer`): the same drawing as the screen and the PDF export |
| `tests/import/ImportTests.cpp` (21 tests) | `tests/import/ImportTests.cpp` | the same tests; the pages drawn by a plain qpdf writer (`TestPdfPages.cpp`), pictures by Core Graphics |

Libraries: qpdf 12.4.2 and libjpeg-turbo 3.2.1 (`tools/qpdf`, static, the Windows app's versions), protozero 1.8.2
(header only). Format facts (PencilKit's two drawing variants, PaperKit's `/PPK`, the NSKeyedArchiver graph iPadOS
writes, what iPadOS keeps of an annotation) are documented in the Windows app's CLAUDE.md, "iPad import" and "iPad
export" - they hold here unchanged.

## Import ("PDF mit iPad-Anmerkungen importieren …", the library's "+" menu)

`app/Import/XSMarkupImport`: the PDF chosen in Files becomes "<name>.pdf" (without the taken markup) and "<name>.xopp"
in the folder shown, then the note opens. Handwriting (PencilKit in `/AAPL:AKExtras`, or PaperKit's `/PPK`) becomes
pen and highlighter strokes, text boxes (`/FreeText`) texts, everything else that shows something (pasted screenshots,
stamps, signatures) pictures of its appearance; elements this app or the Windows app exported come back as they were
(`/XournalStudio`). Links, form fields and annotations without appearance stay in the PDF. Explicit only - opening a
PDF stays as it is; the source is never changed. The summary names what came over and how many annotations stayed in
the PDF.

Limits against damaged or hostile files (review 2026-12-10; each fails only its own part, never the app): a picture is
rendered with at most 16 megapixels (coarser beyond); a drawing's archive unpacks to at most 256 MB; a stroke clipped
by an eraser gains at most 4096 points per segment; a PaperKit document names each item once; stroke simplification
runs without recursion; any failure reading a drawing takes the annotation as a picture, and a picture that cannot be
rendered is left out. Imports run one after another on their own queue: each picks its free names when it starts
(two imports of the same PDF never collide) and a failed one removes only its own files.

## Export ("Für iPad (bearbeitbares PDF)", the export sheet)

Every page: the background (paper and ruling, the background PDF's page, a picture) drawn by the app's renderer; the
pen strokes as one Apple ink annotation per page (a PencilKit drawing in the older gzip variant, which iPadOS reads and
converts when edited, with a vector appearance every viewer shows); highlighters, dashed or filled strokes, texts and
pictures as standard annotations (`/Ink`, `/FreeText`, `/Stamp`) with their appearance and the original element.
Elements without an iPad counterpart are left out, never drawn in as something uneditable - the sheet says how many
first ("Nicht alles hat ein iPad-Gegenstück").

Differences from the Windows export, both only in how the PDF is drawn, not in what the annotations hold: the background
PDF's page is drawn by Core Graphics (as the app's PDF export does; Windows copies it with qpdf) - with the PDF's own
annotations drawn into it first ([pdf.md](pdf.md#its-own-annotations)) - and texts are laid out by Core Text. The sheet
starts one export at a time (taps while one runs, or while the iPad check reads the note, do nothing).

## Checked

- `tools/core-test`: the Windows app's 21 tests - PencilKit/PaperKit/plist formats, the import of a marked-up PDF and
  its pictures, the export's annotations, the round trip over six laps, the example notebook (1562 pens, 61
  highlighters, 5 pictures back exactly).
- The app's own drawing (`XSPdfPages` + `XSPageRenderer`) on this Mac with the example notebook, 2026-12-10: 4 pages,
  1562 pen strokes in 3 ink annotations, 67 standard annotations, nothing left out; imported again: 1629 elements; the
  pages rendered with their annotations look as in the app.
- To check on the iPad: a PDF exported for the iPad opened in Files and written on with "Markierungen", then imported
  again (iPadOS 27 saves PaperKit's `/PPK`; the reader exists, measured on the user's file on Windows).
