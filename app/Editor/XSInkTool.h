// XSInkTool - Stift, Bleistift (tilt shades: XSInkCanvas.pencil) and Textmarker: the live stroke on an XSInkCanvas above its page; when the Pencil lifts the stroke
// goes into the document (drawn into the tiles in the same frame). Holding the Pencil still for half a second while
// writing makes the stroke a straight line whose end then follows the Pencil (the palette's option "Halten begradigt
// den Strich"; Xournal++ writes it as an ordinary two-point stroke).
#import "XSEditorTool.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSInkTool : NSObject <XSEditorTool>
@end

NS_ASSUME_NONNULL_END
