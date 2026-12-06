// XSInkTool - Stift, Bleistift (tilt shades: XSInkCanvas.pencil) and Textmarker: the live stroke on an XSInkCanvas above its page; when the Pencil lifts the stroke
// goes into the document (drawn into the tiles in the same frame). Holding the Pencil still for half a second while
// writing makes the stroke a straight line whose end then follows the Pencil (the palette's option "Halten begradigt
// den Strich"; Xournal++ writes it as an ordinary two-point stroke).
//
// Stift with "Formen erkennen" (off by default, as in Xournal++): when the Pencil lifts, a stroke drawn as a line,
// rectangle, triangle, quadrilateral, circle, ellipse or arrow becomes that shape (core ShapeRecognizer), written as the
// shape tools write theirs - one stroke of the pen's width, without pressure; consecutive strokes join into one shape
// (core ShapeQueue: four lines one by one make a rectangle) until another page, tool, palette change, undo or redo, or
// a stroke that is not recognized. Undo brings the stroke - and the strokes it joined - back as they were in one step.
// A stroke straightened by holding is already a line: it is never recognized (holding decides first).
#import "XSEditorTool.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSInkTool : NSObject <XSEditorTool>
@end

NS_ASSUME_NONNULL_END
