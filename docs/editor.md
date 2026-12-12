# The editor's tools

The palette at the left edge (regular width) holds the tools; below them the current tool's colors and three
sizes, and "Mit dem Finger zeichnen". **Tapping the current tool again opens its options.** Every tool keeps its own
last color and size across launches (`XSToolSettings`, NSUserDefaults). The Apple Pencil uses the tools; fingers scroll
and zoom - or write, see [Input](#input-pencil-fingers-palm-rejection). When the window is shorter than the palette
(Split View, Stage Manager), the palette scrolls instead of being cut off.

The regular bar reserves color slots for the largest palette of its tools and always reserves the three size
slots. Unavailable controls (colors for the eraser/laser, sizes for selection/laser) are hidden inside these slots,
including from touch and VoiceOver, without collapsing them. Separators keep their space too. Switching tools thus
keeps the centered bar's height, tool positions and scroll content length unchanged, including Pencil double tap.
Choosing or editing a color palette can change the reserved color count; a tool switch alone cannot.

Device regression checks (TestFlight 2026-12-12, jumping toolbar buttons): cycle through every tool, especially
Stift → Radierer → Lasso → Laserpointer → Stift, and switch with Pencil double tap where supported. The tool buttons
and finger toggle must stay at the same screen positions; hidden options must neither react to taps nor be read by
VoiceOver. Repeat in portrait/landscape, light/dark mode and a short regular-width window with the bar scrolled to
the top, middle and bottom: tool changes must preserve the offset. Repeat with Werkzeugfarben and custom palettes
of one and more than six colors, including a note reopened with Radierer/Laserpointer active. Check colors, size
choices, selection recoloring and the compact editing bar still work. These layout interactions need UIKit on a
device and cannot run in the Mac core-test harness.

| Tool | What it does | Options (tap again) | Written as |
|---|---|---|---|
| Stift | ink with pressure (Pencil 1st gen) or constant width (USB-C) | "Halten macht Linien, Pfeile und Formen", "Druck", "Formen erkennen" | `<stroke tool="pen">`, per-segment widths with pressure |
| Bleistift | graphite colors; tilted, it shades wider (see below) | "Halten macht Linien, Pfeile und Formen" | `<stroke tool="pen">`, per-segment widths carrying pressure and tilt |
| Textmarker | one width, translucent | "Halten macht Linien, Pfeile und Formen" | `<stroke tool="highlighter">` with alpha 0x7f |
| Radierer | exact: cuts strokes at its circle; or whole strokes | "Genau (an der Kontur)" / "Ganze Striche", "Präzise (bildschirmfest)" | pieces of the stroke (see below) |
| Lasso | draw around things to select them, or tap one | Lasso / Rechteck, Auswählen mit | moved/scaled elements in place |
| Formen | line, arrow, rectangle, ellipse dragged out | the shape | one pen stroke of even width, as Xournal++'s shape tools |
| Text | tap to write, tap a text to edit it | the font (Sans, Serif, Monospace) | `<text font size x y color>`, as upstream writes it |

**Pressure.** UIKit reports the Pencil's force with 1 = an average touch (up to about 4.17). Pressure is
`f / (f + 1)` (`InkWidth::PressureOfForce`, tested): average writing is half pressure, the pen's nominal size, as with
Windows ink - harder writing gets wider and saturates softly (4.17 -> 0.81), light writing thinner but never vanishing.
Until 2026-12-10 it was force / maximum force: average writing was a quarter pressure, strokes a third of their width.

**Druck** (Stift and Bleistift options; TestFlight feedback 2026-12-11 "Stift Druck Sensitivität ist zu stark … Knubbel
am Anfang und Ende"): **Leicht** (the default) lets 40 % of the pressure's deviation from average writing reach the
width (`InkWidth::Sensitive`, tested) - average writing keeps the nominal width, the hardest press gets 0.7 instead of
1; **Stark** is the full curve as before; **Aus (wie Kugelschreiber)** writes one even width (`EvenWidth`). Each
sample's pressure also moves only 30 % of the way to the Pencil's (`InkWidth::Smoothed`), so a force spike when the
Pencil lands, presses to stop or lifts no longer leaves a blob or a notch.

Everything is undoable (one step per stroke, eraser drag, move, paste, text) and autosaved; the keyboard's
Cmd+Z / Shift+Cmd+Z, Cmd+C / X / V and Delete work too. Undo steps name their page by its stable identity (as the page
edits do), so they stay right after pages were inserted, moved or deleted in the navigator.

## Custom color palettes

**Farbpalette** (the paint-palette button in both the full and compact editing bars) selects the displayed palette.
**Werkzeugfarben** retains the original six colors per tool. Other palettes apply to Stift, Bleistift, Textmarker,
Formen, Text and selection recoloring alike; the highlighter retains its normal transparency. Standardfarben,
Leuchtfarben and Graphit are supplied initially. Palettes can have any number of colors; the full bar scrolls and
compact editing offers all colors in its menu.

**Paletten bearbeiten …** opens a sheet. Tap a palette to activate it, or its info button to edit it. Create a palette,
copy the active one or duplicate an existing one, rename it, add or edit colors with the system color picker, drag to
reorder, and delete colors (at least one remains). **Standardfarben ergänzen** adds missing standard colors without
replacing existing ones. A palette can be deleted after confirmation. **Standard für neue Dokumente** chooses the
initial palette of new notes, including PDF and picture notes; **Werkzeugfarben als Standard für neue Dokumente**
restores the original behavior. Changing the default does not change existing notes.

The palette library and default live in NSUserDefaults (`XSColorPalettes`, `XSDefaultColorPalette`) for the whole
installation, independently of documents. An editor holds a snapshot: editing the active library palette updates
that editor, while other open or previously saved notes keep their snapshots until a palette is selected there.
Deleting a library palette likewise keeps snapshots already in documents. A document palette which differs from the
local library appears under **Im Dokument**; **Aktive Palette kopieren …** imports it with a new identity, leaving local
palettes untouched.

The active palette is autosaved with the note as three optional attributes on `<xournal>`:
`studio-palette-id`, `studio-palette-name`, `studio-palette-colors` (space-separated `#rrggbb` values in display order).
This stores only the active snapshot, without changing any page, stroke or text encoding. All drawn colors remain
ordinary Xournal++ colors even in readers that ignore or drop the palette attributes. Choosing Werkzeugfarben removes
only these attributes. Existing files without palette metadata keep their original tool palettes and are not changed
by opening them or changing tools. Invalid palette metadata is ignored without altering it. Palette selection is a
preference, separate from drawing undo. Core tests cover metadata validation, arbitrary palette sizes, Unicode names,
exact color order, gzip save/reopen, unchanged page content and preservation of unrelated XML.

Device regression checks:

- Create two palettes, add a system-picked color, edit it, supplement standard colors, reorder and delete colors;
  verify the last color cannot be removed. Close the picker both with its close button and by swiping it down;
  the chosen color must be saved once in either case. Rename, duplicate and delete a palette; cancel deletion once.
- Select a palette with more than six colors; check every color in the scrolling full bar and compact menu,
  including white in light and dark mode, VoiceOver labels, pen, pencil, highlighter, shapes, text and both selection
  recoloring menus. Change the palette while a selection is lifted; the selection menu must update immediately.
- Set a custom default, create ordinary, PDF and picture notes, then reopen the app. Existing notes retain their
  palettes. Restore Werkzeugfarben as the default. Open an older note: its six tool colors remain available.
- Open two different notes in separate windows. Edit or delete a library palette in one; the other retains its
  snapshot, while its palette selector sees the updated library. Reopen both notes after autosave.
- Share a .xopp to a second installation with a conflicting palette identity/name: its document colors appear without
  overwriting the receiving library. Copy the document palette into that library. Verify drawing and undo/redo,
  save/reopen, compact editing and a short Split View window. UIKit sheets and NSUserDefaults persistence need device
  checks; they cannot run in the Mac core-test harness.

## Bleistift: tilt baked into widths

Xournal++ has no pencil and stores no tilt: a stroke is `pen`, `highlighter` or `eraser` with a color, a width and one
width per segment (its `SaveHandler::visitStroke`; the pen's alpha is always written as `ff`). So the pencil writes an
**ordinary pen stroke with pressure** whose per-segment widths carry the tilt - Xournal++, the Windows app and this app
draw it identically, and nothing is lost on a round trip. The model (`core/model/PencilTip`, tested): the lead touches
the paper in an ellipse - upright a circle of the tool's width (scaled by pressure exactly as the pen), tilted
stretched along the azimuth by 1 / sin(altitude), at most 4x; each segment is as wide as that ellipse reaches across its
direction (`w * sqrt(e^2 sin^2 t + cos^2 t)`), so drawing along the Pencil's azimuth stays thin and drawing across it
shades wide. The stroke's size is its widest segment at full pressure; a segment narrower than the reader can hold (about
15 % of the widest) is written at that limit. What is drawn live is what is written. The shading is width only - a
per-segment lightness has no place in .xopp. Without force (Apple Pencil USB-C) tilt still shapes the widths; with a
finger the pencil draws its plain width. A reopened pencil stroke is a pen stroke (Xournal++ cannot tell them apart).

## Input: Pencil, fingers, palm rejection

A long finger press on a PDF word selects text in every tool, independently of **Mit dem Finger zeichnen**
(except Auswählen with **Nur Stift**);
dragging extends it and lifting offers **Kopieren** / **Ganze Seite**. The unfinished finger action is taken back,
the tool stays selected. A tap dismisses the selection without writing. See [PDF text selection](pdf.md#selecting-and-copying-text)
for the gesture and device regression checks.

`XSInputPolicy` decides by rules, never from a touch's size:

- **"Mit dem Finger zeichnen"** (the palette's hand button, regular width): the user's choice, remembered. Until it is
  used (automatic) one finger writes only on a device where no Apple Pencil has written yet and the system's "Nur mit
  Apple Pencil zeichnen" is off; the first Pencil touch turns finger writing off. When fingers write, two fingers
  scroll and zoom.
- **Palm rejection:** while the Pencil writes, the scroll view's pan and pinch are off (a resting palm neither scrolls
  nor zooms); when the Pencil touches while a finger writes, the finger was the palm and its stroke is taken back
  (`XSEditorTool -abandon`: nothing written, an erasing drag reverted without an undo step); a second finger takes a
  writing finger's stroke back (it is a scroll, a zoom or a tap). iOS 26's swipe back from anywhere in the content is
  off while writing is possible (it would turn every stroke to the right into "back"); the edge swipe stays.
- **Undo and redo are the bar's buttons** (and Cmd+Z / Shift+Cmd+Z). The two-finger undo and three-finger redo taps
  were removed (TestFlight feedback 2026-12-10: "Beim Zoomen wird rückgängig gemacht", "Unabsichtliche Löschung von
  Zeichen, wenn man am Bildschirm ankommt" - a short pinch or the resting hand lifting after a character was an undo;
  user: "du kannst das Undo-Feature mit dem Tippen entfernen, es reicht der Button").
- **Pencil hover** (`UIHoverGestureRecognizer`, Pencil only): a ring where the Pencil would write, of the tool's width
  and color (the eraser: its circle). Only iPads with M2 or later report hover; the **iPad 10th generation and the
  iPhone never do**, so there it never shows - no device check, nothing runs.

## iPhone and narrow windows: light editing

Compact width (iPhone, narrow Split View, Slide Over) opens notes in the **viewer**. "Bearbeiten" in the bar switches
to light editing: a palette at the bottom with Stift, Textmarker, Radierer, one button for color and size (a menu), undo
and redo; the current tool tapped again shows its options as in the full editor (the Stift: "Halten begradigt den
Strich" and "Formen erkennen", which works for finger strokes too); one finger writes, two fingers scroll and zoom; "Fertig" goes back to viewing. **"Schnellnotiz"** (the round
button in the library's corner, and the app icon's quick action) makes a new note in the folder shown and opens it
ready to write. The pages' width depends only on the size class, so switching modes never moves them. Page editing,
pictures and pasting stay in regular width (the full editor).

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

**Quadratischer Radierer** (an option in the eraser's menu, as the Windows app has it): the eraser is a square of the
same size, aligned with the page, drawn as a square outline. It cuts exactly at the square's sides, grown by half the
segment's width (core `StrokeCut::InsideSquare`, Liang-Barsky clipping; `EraserShape::Square`, tested), and reaches
into its corners; "Ganze Striche" with it removes the strokes the square touches.

**Präzise (bildschirmfest)** adds a very small screen-fixed size (TestFlight 2026-12-12). Tap the
active Radierer again to select it; compact editing also offers it in the size menu. Its radius is one screen
point, divided by both the page's layout scale and pinch zoom for erasing in page units. Zooming in thus makes
the cut finer on the page while the outline keeps its two-point diameter on screen. Pencil hover also stays screen-fixed
(with the hover indicator’s existing four-point visibility minimum).
The choice persists across launches and tool switches; tapping any normal size returns to page-relative sizing
and clears precision. With precision active none of the three normal size buttons is selected, and VoiceOver
names the precision size on the eraser button. Exact/whole-stroke and circle/square choices still apply.
A positive radius keeps drag interpolation well-defined; core regressions cover screen size at different layout
scales/zooms, cuts in thin ink and nearby parallel ink left untouched when zoomed in.

Device checks: choose Präzise, tap and drag across small details at page width and increasing zoom; verify the
small outline stays constant and the cut becomes finer, with no gaps during fast drags. Check nearby handwriting,
undo/redo (one step per drag), save/reopen, square/whole-stroke modes, finger editing, Pencil hover where available,
VoiceOver and compact editing. Switch tools and restart: precision remains chosen. Tap each normal size: its
selection and previous page-relative behavior return. Tool buttons must retain their positions.

## Lasso selection

With **Auswählen** (lasso or rectangle), tap the active tool again and choose **Auswählen mit**:
**Nur Stift**, **Nur Finger**, or **Stift und Finger** (default, preserving existing behavior).
The preference is remembered across launches in `XSToolSettings`, independently of **Mit dem Finger zeichnen**.
It applies to selecting, moving, resizing and tapping to paste; a disabled device cannot start a tool action.
With Nur Stift, a finger scrolls on paper, including over selected objects and pictures; a finger hold does not
select PDF text with this tool either. With Nur Finger, Pencil touches leave selections and scrolling alone.

A finger starting beside paper or in a page gap always scrolls with one finger, for every tool and finger drawing
setting. On paper, two fingers scroll and zoom when a finger can edit; otherwise one finger scrolls. The overlay's
initial hit test sets the pan threshold before UIKit delivers the touch, and keeps it for that gesture so crossing
a page edge does not turn a scroll into an edit or vice versa. A new finger action must start on paper, even if a
selection frame extends into the margin. The Pencil can still grab handles outside paper when enabled.
While the Pencil writes, palm rejection continues to hold pan and pinch.

When finger selection is enabled, starting on a picture grabs and moves it in the same drag; a tap leaves it
selected. Existing selections keep their handles for scaling. Switching back to a drawing tool restores the finger
drawing preference. A second finger or an enabled Pencil arriving cancels the finger's uncommitted move; a completed
move is one undo step.

Device regression checks for selection input (TestFlight 2026-12-12):

- For Lasso and Rechteck, try all three input choices with finger drawing both on and off. Select, move, resize,
  directly drag a picture, tap to paste, undo/redo and reopen the app. Only the chosen devices may edit; the choice
  survives reopening. Check the menu checkmark and VoiceOver value.
- In Nur Stift, scroll with one finger on empty paper, selected ink, a picture and PDF text; holding a PDF word must
  not select it. In the other modes, edit with one finger on paper and scroll/zoom with two; add a second finger
  during a move and verify cancellation without an undo entry.
- In every mode start a one-finger scroll beside paper and in a page gap, also over handles extending into the margin.
  Cross onto paper without editing. Start an edit on paper and cross into the margin without starting a scroll.
  Repeat zoomed out/in, with the navigator open, after rotation and in Split View. Check drawing tools with finger
  drawing on/off, compact editing and the viewer, plus trackpad scrolling. Controls and ruler gestures stay usable.
- In Nur Finger, touch with Pencil during a finger selection: the Pencil must not cancel it. In the other modes,
  Pencil takeover cancels unfinished finger editing and a resting palm cannot scroll while the Pencil edits.

The Mac regression tests cover device permissions and pan thresholds; UIKit touch dispatch and persistence need
these device checks.

Pictures snap to the four page edges when moved or proportionally resized with finger or Pencil (TestFlight
2026-12-11, "Bilder auf Rand snapping"). The actual picture edge, rather than the selection frame's margin, aligns
within 8 screen points at any zoom. Moves snap each axis independently; a corner resize snaps the nearer dragged
edge while keeping proportions and the opposite frame corner fixed. Dragging farther away releases the snap;
pictures may still extend beyond the page. A tap does not move a picture. Text, ink and mixed selections retain free dragging.
The preview and saved transform agree; each completed drag remains one undo step.

Selected handwriting, text and pictures can be dragged onto another visible page with finger or Pencil
(TestFlight 2026-12-12, "Verschieben von Schrift über Seiten funktioniert nicht"). The selection's center decides
the destination when released; a center in the gap or outer margin resets the move. The elements actually move to
the destination page, with its coordinate conversion, and stay selected and movable there, including after saving
and reopening. Undo/redo restores both pages together in one step. Resizing remains on the selection's page.
This moves an existing selection; drawing a lasso still selects within one page.

Device regression checks for moving across pages:
- Select handwriting on a page, drag down onto the next visible page, deselect and select it there again; move it
  again, undo/redo both moves, save and reopen. Repeat upward, with finger and Pencil, lasso and rectangle selection.
- Repeat with typed text, pictures and mixed selections, differing page sizes and zoom levels, and the page sidebar open.
  The saved position must match the preview, and unrelated content on both pages must stay unchanged.
- Release with the selection's center in the page gap or outside the paper: the move resets. Add a second finger
  during a cross-page drag: it cancels without an undo step. Check that ordinary on-page moving and corner resizing work.
- After a transfer, insert/move/delete a page in the navigator, then undo/redo: both sides of the transfer follow their
  page identities. These UIKit routing and undo-manager checks require a device; core tests cover the two-page data,
  subsequent editing, exact undo/redo and saved/reopened selections.

Device regression checks (TestFlight 2026-12-11, "Bild kann nicht verschoben werden"):
- After writing with the Pencil, leave finger drawing off, choose Auswählen and drag an inserted picture with one finger.
- Tap a picture, move it again, resize by a corner, undo/redo and reopen the saved note.
- With a page-wide picture, drag each corner inward with an enabled Pencil from outside the white page, and with an
  enabled finger starting on paper, at page width and zoomed out. Check proportional shrink, undo/redo, save/reopen,
  and a corner overlapping a page gap or neighbouring page. Fingers starting in the margin scroll. These UIKit routing checks
  require a device; core tests cover the geometry and saved picture edits.
- Move a picture near each page edge and a page corner at page width and different zooms, from inside and outside;
  check that its content aligns exactly, a farther drag releases it, and a tap leaves it in place. Resize from each
  corner toward horizontal and vertical page edges: proportions stay fixed. Check undo/redo and save/reopen, both
  finger and Pencil, and that text/ink selections still move freely.
- During a finger drag add a second finger to zoom: the preview resets without moving the picture or adding undo.
- Switch between Auswählen and Stift: check the selection input choice and finger drawing preference independently, in both selection modes.


Xournal++'s rule: a stroke is selected when all its points are inside the lasso, a text or picture when its whole area
is. A tap selects the topmost thing under the Pencil (texts over strokes over pictures); a tap on an empty place offers
"Einfügen" when the clipboard holds a copy. Pasting is also the bar's **+ › Kopiertes einfügen** (in the middle of
the page in sight, the lasso taking over) and Cmd+V; after copy and cut a toast says so (TestFlight feedback "Es ist
nicht offensichtlich, wie man kopierte Dinge wieder einfügen kann"). The selection is lifted above its page: rendered once into a layer while the
tiles leave it out, so moving and scaling is only a layer transform until the Pencil lifts - then the document changes
once. The inside moves, the corners scale around the opposite corner (proportional; strokes keep their widths, texts
scale their size - the core's rules). The bar above the frame cuts, copies, duplicates and deletes. Copies are an
XoppClip (the selected .xopp elements relative to their corner) on the system clipboard (`tools.robs.xournalstudio.clip`)
and paste into any page of any note, centered where tapped (or in the middle of the screen for Cmd+V), kept on the
page; Cmd+V without such a copy pastes the clipboard's pictures (docs/documents.md). When the selection is dropped,
its layer stays until the tiles show it again (no flicker).

### Editing line endpoints

A single selected straight line or arrow has two handles at its actual start and tip, with a dashed shaft instead
of a rectangle (TestFlight 2026-12-12, "Linien als Linien bearbeitbar und nicht als Rechteck"). Drag either endpoint
to change length and direction while the other stays fixed; drag the shaft to move the whole stroke, including
across pages. Finger and Pencil work alike, and the handle hit radius stays 14 screen points at every zoom.
The endpoint follows the drag without jumping to the initial touch. Collapsing the shaft below one page point
resets the preview. The arrow head turns and scales with the shaft; stroke widths and colors stay unchanged.
Each drag is one undo step. Copy, recolor, save and reopen keep the line editable. Two-point straight strokes and
five-point symmetric arrow outlines qualify, including held/recognized lines and arrows; handwriting, other shapes
and selections of several objects keep their rectangular frame. No private shape metadata is needed in .xopp.

Device checks: select horizontal, vertical and diagonal lines and arrows, move each endpoint past the opposite end,
move the shaft across pages, cancel a drag by adding a second finger, undo/redo, copy/paste, recolor and save/reopen.
Repeat with each enabled input, zoomed in/out; at a page edge or gap, only Pencil may start outside paper. Check groups, handwriting,
rectangles and pictures still use their usual selection frame and resizing.

## Shapes and straightening

Shapes are previewed while dragging and written as one ordinary stroke without pressure, as wide as average
handwriting of the same width step (`InkWidth::EvenWidth`; a rectangle closed in five
points, an ellipse in 73, an arrow as line and head in one polyline whose head grows with the width - core
`ShapeOutline`). Holding the Pencil still for half a second while writing ("Halten macht Linien, Pfeile und Formen"):

- with the Stift or Bleistift, a stroke drawn as an **arrow, rectangle, triangle, quadrilateral, circle or ellipse**
  turns into that shape at once, by the rules of "Formen erkennen" below (whether that option is on or not) - alone or
  joined with the lines drawn just before it: a shaft drawn (freely or held straight) and then its head held make an
  arrow (TestFlight feedback 2026-12-10, "Pfeile auch automatisch erkennen wenn länger gehalten wird"). The shape stays
  as shown when the Pencil moves on; undo brings the stroke back as drawn, as with "Formen erkennen";
- anything else (and every stroke of the Textmarker, or along the ruler) turns into a straight line from its start,
  whose end then follows the Pencil; it is written as a two-point stroke without pressure.

## Freehand shapes ("Formen erkennen")

An option of the Stift (off by default, as in Xournal++, where the shape recognizer is a pen option too): when the
Pencil lifts, a stroke drawn as a **line, rectangle, triangle, quadrilateral, circle, ellipse or arrow** becomes that
shape, drawn clean and written as the shape tools write theirs - one pen stroke without pressure, as wide as average writing (a
rectangle or polygon closed, a circle or ellipse in 73 points, an arrow as shaft and head in one polyline). Anything
else stays as written. **Undo brings the stroke back as drawn** in one step ("Rückgängig: Formerkennung"); a second undo
takes it away. Shapes can also be drawn in **several strokes** - four lines one by one, a triangle in three, a shaft
and then its head ([below](#shapes-of-several-strokes)).

The recognizer is core `ShapeRecognizer` (pure, deterministic, tested), a reimplementation of Xournal++'s
(`src/core/control/shaperecognizer`, after the original Xournal's): the stroke's inertia - its moments as a curve, whose
normalized determinant is 0 on a line and 1 on a circle - decides, by these rules in this order, with upstream's
thresholds:

| Rule | What it takes |
|---|---|
| size | the stroke spans at least 40 points (about 14 mm) and has three points or more: handwriting stays handwriting |
| straight pieces | split into at most 4 pieces, each with determinant < 0.015 (upstream's polygon fitting, breaks balanced) |
| rectangle | 4 pieces, corners within 15° of a right angle, gaps at most 20 % of the neighbouring pieces' half lengths; slant = the sides' mean, snapped to the page within 5° |
| arrow | 3-4 pieces: the longest is the shaft (drawn first or last), the others the head's legs at its tip (a leg there and back counts once); one leg per side, at most 0.8 of the shaft's half length, 5°-50° to the shaft, mirror images within 30° and a length ratio of 2, meeting the shaft's line within -0.3..0.7 leg half lengths beyond the tip, the leg's end within 0.3 of that point and 0.25 of the shaft's line |
| triangle, quadrilateral | 3 or 4 pieces whose consecutive lines (the last with the first) cross within 20 % of the pieces' half lengths of both ends |
| line | 1 piece: between its ends, snapped horizontal/vertical within 5° |
| circle | determinant >= 0.95 and the mean deviation from the radius below 10 % |
| ellipse | this app's addition: determinant >= 0.36 (axes at most 3:1), going at least 90 % around its center, the mean deviation from the ellipse on the inertia's axes below 10 %; axes snapped within 5° |

The tests (`tests/core/ShapeRecognizerTests.cpp`) draw every shape as a hand does - sampled like the Pencil, wobbling,
rounded corners, gaps and overshoots, twelve variations each - and check that **none of the 3800 real handwritten
strokes of the example notebooks** becomes a shape.

### Shapes of several strokes

As in Xournal++, consecutive strokes join into one shape. Core `ShapeQueue` keeps the lines recognized last (up to
three, oldest first) and tries each new stroke together with them, by these rules (deterministic, the same thresholds
as above):

| Rule | What happens |
|---|---|
| a shape by itself | a stroke recognized alone as anything but a line (rectangle, arrow, circle, ...) is that shape - never joined |
| joined | else the stroke's straight pieces (at most 4) after the last k queued lines, k from as many as fit down to 1, 3 or 4 pieces in all, are tried as one stroke's pieces: rectangle, arrow, triangle/quadrilateral; each stroke counts forwards or reversed, whichever makes the gaps between the strokes (the last back to the first) smallest in sum (ties: forwards first); the last stroke must span at least 10 points (about 3.5 mm) |
| line | else a stroke recognized alone as a line is that line and joins the queue (the fourth line pushes the oldest out) |
| nothing | else the stroke stays as written |

The queue is emptied by a shape (joined or not), by a stroke that is not recognized (also a highlighter stroke or one
straightened by holding), and by the editor on another page, another tool, a change in the palette, undo and redo - only
strokes drawn one right after the other join. So every stroke but the last one of a joined shape is a line by itself
(at least 40 points); the last one may be small and have several pieces: an arrow's head drawn as one "V" after the
shaft. A head whose legs are drawn as two short strokes does not join (the first short leg is no line by itself and
empties the queue).

**Undo** of a joined shape brings back every stroke it replaced as it was - the earlier lines (as their clean lines)
and the last stroke as drawn - each in its place, in one step ("Rückgängig: Formerkennung"; core
`PageEditor::ReplaceStrokes`); the next undo takes the last stroke away, the ones after that undo the earlier lines'
recognition one by one.

**With holding to straighten:** holding decides first. A stroke straightened by holding the Pencil still is a line
already and is never recognized; recognition looks only at strokes that were not straightened, when the Pencil lifts.
(Holding still at a corner for half a second therefore makes a line, as before - draw the corners without pausing.)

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

## Recoloring a selection

The palette shows the pen's colors with the lasso too (none marked: they are actions); a tap recolors the
selection, without one a toast says to select first (TestFlight feedback "Farbänderung funktioniert nicht": the
palette had no colors with the lasso). The selection's bar has **Farbe** (the palette symbol) with the same colors.
The selected strokes take the color
(core `PageEditor::Recolor`, tested), as the Windows app's "Farbe der ausgewählten Striche": each stroke keeps its
element - widths, unknown attributes - and its place in the drawing order; only `color` changes; a highlighter keeps
its transparency; texts and pictures keep their colors. The strokes change in place (same ids; a placement step like a
move - `StrokePlacement` carries the element's color). One undo step ("Farbe ändern"); the selection stays.

## Connecting ends, snapping to the axes

TestFlight feedback (2026-12-10, with a screenshot of two axes whose corner and arrow heads did not meet): "Gezeichnete
Linien automatisch verbinden und Snapping auf horizontal/vertikal, alles ein- und ausschaltbar". Two switches in the
options of Stift, Bleistift and Textmarker (tap the tool again), both on by default (core `StrokeSnap`, tested):

- **Enden verbinden:** a stroke's first and last point within 12 screen points (any zoom) of another stroke go onto
  it - onto that stroke's end when one is in reach (an axis corner closes exactly), else onto the nearest point of its
  line. A freehand stroke bends towards its new end, the move fading out along at most four radii, so the writing
  stays where it was drawn. Only strokes that look drawn snap (`StrokeSnap::IsDrawing`: at least five radii long and
  not looping like writing), never the Textmarker's: an i's dot, a letter's end or a highlighted line stay exactly as
  written. A short line whose two ends would land on one point keeps its end (it never collapses); a stroke along the
  ruler never snaps.
- **Waagrecht und senkrecht einrasten:** a straightened line (held still) within 6 degrees of horizontal or
  vertical becomes exactly that, turning about its connected end (else its start); a line connected at both ends stays
  connected.

A straightened line snaps while it follows the Pencil, so it is shown where it will be written; a freehand stroke
snaps when the Pencil lifts. Not along the ruler (already exact) and not for recognized shapes (drawn clean).

The **Formen** tool's line and arrow snap the same way while dragged (feedback "Einrastfunktion bei 90 und 0 Grad und
snapping": its arrows came out slightly tilted, their ends apart): the same two switches, also in its menu (the tool
tapped again). Rectangles and ellipses are axis-aligned already.

## Rectangle selection, laser pointer, ruler

As the Windows app has them:

- **Auswählen: Lasso / Rechteck** (the tool tapped again): a rectangle dragged from corner to corner selects what lies
  wholly inside (the lasso's rule). A rectangle that selects nothing on a PDF page offers **PDF-Bereich als Bild
  kopieren**: that area of the PDF page (the PDF only, at about 290 dpi) goes to the clipboard as the app's clip - an
  upstream `<image>` of the rectangle's size, pasted with "Einfügen" (a tap with Auswählen) on any page - and as PNG for
  other apps and "Bild aus Zwischenablage" (`XSDocument clipOfPdfArea:`).
- **Laserpointer** (the last tool): the Pencil draws a glowing red trail that is not written and fades 1, 2 or 4 s
  after the Pencil lifts (the tool tapped again) - for showing a page on a projector or AirPlay screen (`XSLaserTool`).
- **Lineal** (the bar's ruler button, regular width): a translucent bar with millimetre ticks of the page at the current
  zoom, moved with one finger and turned with two (snapping to every 45° within 3°, the angle shown on it). A pen,
  pencil or highlighter stroke that starts within about 22 points of a long edge follows that edge exactly (every
  sample projected onto it: `XSInkCanvas constrain`); the Pencil writes through the ruler (its touches go on to the
  editor), fingers on it move it instead of scrolling (`XSRuler`). The ruler is not part of the note.

- **Winkelmesser** (in the ruler button's menu): a translucent circle, initially 12 cm of the page at the current
  zoom. One finger moves it; two fingers resize it (diameter 4–30 cm) and turn it (snapping to every 15° within 3°,
  with the angle shown). The rim has ticks every 5°, labels every 30° and a center cross. A stroke starting within
  about 12 screen points of the rim follows the circle exactly, without shape recognition, hold-to-straighten or
  stroke snapping (`XSProtractor`, `XSInkCanvas constrain`). The Pencil writes through it. Lineal and Winkelmesser
  are exclusive; choosing the shown one again puts it away. Neither is part of the note.

## Moving through the note (Zurück / Vorwärts, Zoom, keyboard)

As the Windows app's viewer (`XSEditorViewController+Navigation`, core `ViewHistory`, tested): a link followed, an
outline entry, a page chosen in the navigator, "Gehe zu Seite …", a search hit and a task's page are **jumps** - the
place the view left is remembered (at most 100), **Zurück** returns there and **Vorwärts** goes again; a new jump forgets
the forward places, scrolling is no jump. Pages inserted, removed or moved (or such a change undone) forget all places:
their page numbers would name other pages. After a jump a capsule "Zurück zu Seite n" shows for six seconds; Zurück,
Vorwärts, Gehe zu Seite and the zoom presets are also in the Mehr menu.

**Status-bar taps:** the document scroll view disables UIKit's scroll-to-top gesture (`scrollsToTop = NO`).
Tapping the upper screen edge, including an accidental tap near the navigation bar's back button, keeps the current
place in both the editor and compact viewer. To reach the beginning deliberately, choose page 1 in the navigator or
"Gehe zu Seite …".

Device regression checks (TestFlight 2026-12-12): scroll into a later page of a multi-page note, zoom in and pan
sideways, then tap the status bar (clock and empty areas) and empty navigation-bar areas near the back button.
The page, offsets and zoom must stay unchanged. Repeat with the navigator open, after leaving full screen, in a
narrow iPad window and in the iPhone viewer and editing mode. Normal scrolling/pinching, jumping to page 1 and
Zurück / Vorwärts must still work. These UIKit interactions require a device; the Mac core tests do not run UIKit.

**Zoom presets:** Seitenbreite (the layout's width), Ganze Seite (the page in sight whole, from its top), Originalgröße (a page point
on a screen point). Pinching goes below the width too (down to 40 %, the pages centred), up to 600 %. The pages fit the safe area's width;
the centring insets never count into that width (they did in build 44: the pages sat shifted right, and a layout pass
while scrolling re-laid them out and jumped to a page's top - "Scrolling rastet beim Loslassen auf nächste Seite ein").

**Keyboard** (a hardware keyboard; hold Cmd to see them): Cmd+Z / Shift+Cmd+Z undo and redo, Cmd+F search, Cmd+G Gehe
zu Seite, Cmd+[ / Cmd+] and Alt+←/→ Zurück / Vorwärts, Cmd+0 Ganze Seite, Cmd+1 Originalgröße, Cmd+2 Seitenbreite,
Cmd+Plus / Cmd+Minus zoom, Cmd+B Seitenübersicht, Cmd+E Teilen und exportieren, Bild↑/Bild↓ pages; with a selection
Cmd+C / Cmd+X / Cmd+V, Cmd+D duplicate, Delete, Esc puts it down. The Windows app's Strg is Cmd here.

## Filled areas

Tap **Formen** again and choose **Fläche füllen**. Draw a freehand contour: on lifting it closes
and fills with the shapes tool's current color. Tap inside an existing single closed stroke
(rectangle, ellipse or closed freehand contour) to add its filling; the topmost matching contour wins.
Open strokes, pictures, PDF backgrounds and boundaries assembled from separate strokes are not fill targets.
A hint explains a tap without a closed contour. Pencil and the normal finger-drawing policy apply.
Each fill is one undoable, autosaved ordinary Xournal++ stroke (`fill="255"`, `width="0"`);
the original contour stays unchanged. Filled areas use the existing file-rendered stroke path.

Device checks: draw an irregular area and a loop ending at its start; fill existing rectangles and
ellipses with a different color; tap outside and inside open strokes; cancel a drag by scrolling.
Check preview, undo/redo, save/reopen, PDF export and Xournal++ interoperability.
