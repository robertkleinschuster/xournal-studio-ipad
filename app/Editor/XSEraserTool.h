// XSEraserTool - Radierer: exact (the strokes are cut at the eraser's circle, as Xournal++ and the Windows app erase) or
// whole strokes (every stroke it touches goes), the palette's option. Every coalesced Pencil sample erases, the way
// between them in steps of half the radius; a drag is one undo step. A ring shows the eraser while it erases.
#import "XSEditorTool.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSEraserTool : NSObject <XSEditorTool>
@end

NS_ASSUME_NONNULL_END
