# The editor's tools

The palette at the left edge (regular width) holds the tools; below them the current tool's six colors and three
sizes. **Tapping the current tool again opens its options.** Every tool keeps its own last color and size across
launches (`XSToolSettings`, NSUserDefaults). The Apple Pencil uses the tools; fingers scroll and zoom (and place texts).

| Tool | What it does | Options (tap again) | Written as |
|---|---|---|---|
| Stift | ink with pressure (Pencil 1st gen) or constant width (USB-C) | "Halten begradigt den Strich" | `<stroke tool="pen">`, per-segment widths with pressure |
| Textmarker | one width, translucent | the same | `<stroke tool="highlighter">` with alpha 0x7f |
| Radierer | exact: cuts strokes at its circle; or whole strokes | "Genau (an der Kontur)" / "Ganze Striche" | pieces of the stroke (see below) |
| Lasso | draw around things to select them, or tap one | - | moved/scaled elements in place |
| Formen | line, arrow, rectangle, ellipse dragged out | the shape | one pen stroke of even width, as Xournal++'s shape tools |
| Text | tap to write, tap a text to edit it | the font (Sans, Serif, Monospace) | `<text font size x y color>`, as upstream writes it |

Everything is undoable (one step per stroke, eraser drag, move, paste, text) and autosaved; the keyboard's
Cmd+Z / Shift+Cmd+Z, Cmd+C / X / V and Delete work too. Undo steps name their page by its stable identity (as the page
edits do), so they stay right after pages were inserted, moved or deleted in the navigator.

## Exact eraser

As Xournal++'s eraser and the Windows app's ExactEraser: each segment of a stroke is intersected with the eraser's
circle grown by half the segment's drawn width, so the ink's edge ends at the circle. The stroke is replaced by its
pieces (core `StrokeCut`), each a copy of the original element with every attribute (tool, color, audio, unknown
ones) and the part of the points that is left: unchanged points keep their text exactly, a cut point is written as the
file writes numbers, and every segment keeps its width exactly (a piece that starts inside a segment continues that
segment's width; MrWriter's `pressures` become widths in `width`, as upstream reads them). A piece cut again within the
same drag never reaches the file. Pieces go to the end of the top layer, where they are drawn on screen too (the
Windows app does the same). Strokes the app shows from the file without editing them (filled, dashed, damaged) are
never erased. "Ganze Striche" removes every ink stroke the circle touches.

## Lasso selection

Xournal++'s rule: a stroke is selected when all its points are inside the lasso, a text or picture when its whole area
is. A tap selects the topmost thing under the Pencil (texts over strokes over pictures); a tap on an empty place offers
"Einfügen" when the clipboard holds a copy. The selection is lifted above its page: rendered once into a layer while the
tiles leave it out, so moving and scaling is only a layer transform until the Pencil lifts - then the document changes
once. The inside moves, the corners scale around the opposite corner (proportional; strokes keep their widths, texts
scale their size - the core's rules). The bar above the frame cuts, copies, duplicates and deletes. Copies are an
XoppClip (the selected .xopp elements relative to their corner) on the system clipboard (`tools.robs.xournalstudio.clip`)
and paste into any page of any note, centered where tapped (or in the middle of the screen for Cmd+V), kept on the
page; Cmd+V without such a copy pastes the clipboard's pictures (docs/documents.md). When the selection is dropped,
its layer stays until the tiles show it again (no flicker).

## Shapes and straightening

Shapes are previewed while dragging and written as one ordinary stroke without pressure (a rectangle closed in five
points, an ellipse in 73, an arrow as line and head in one polyline whose head grows with the width - core
`ShapeOutline`). Holding the Pencil still for half a second while writing with the pen or highlighter turns the stroke
into a straight line from its start, whose end then follows the Pencil; it is written as a two-point stroke without
pressure. (Xournal++'s freehand shape recognizer - rectangles, circles from drawn ink - is not part of this; the explicit
shape tool covers it.)

## Pencil double tap

`UIPencilInteraction`: the user's system setting is followed - "Zwischen aktuellem Werkzeug und Radierer wechseln" and
"Zwischen aktuellem und letztem Werkzeug wechseln". Only the Apple Pencil 2nd generation and the Pencil Pro have a
double tap; the target device's **Pencil 1st generation and Pencil (USB-C) have none**, so there it simply never fires.

## Measuring on the iPad

Instruments needs Xcode; the app measures itself (`app/Metrics`):

- **Signposts** (os_signpost, subsystem `tools.robs.xournalstudio`, category `Editor`): `LiveStroke` (a frame of the live
  canvas), `Tile` (one 512 px tile), `Commit` (a finished stroke into the tiles), `Erase` (one eraser event).
- **Debug overlay** (bottom right of a note): live stroke draw time and latency (newest Pencil sample to drawn, CPU side),
  frame intervals and missed frames while writing (a CADisplayLink only while the Pencil writes with the overlay
  shown), tile render time, commit and eraser times, and the app's memory footprint (`phys_footprint`, what iOS counts
  against the app's limit). Last value, mean and maximum over the last 120 samples; tapping it resets them.
- **Switching it on:** a **three-finger long press** on a note toggles it (remembered), or Settings app -> Xournal
  Studio -> "Messwerte anzeigen". Off, nothing runs; on, it updates twice a second.

What to look at on the iPad 10th gen (60 Hz, one frame = 16.7 ms): "Strich zeichnen" should stay well below a frame
(a few ms) and "Frames verpasst" at 0 while writing; "Kachel rendern" tells how long a page area takes to appear after
zooming (PDF pages are the slowest); "Speicher" should stay flat while scrolling through a long note (tiles out of sight
are released).
