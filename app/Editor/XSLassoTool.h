// XSLassoTool - Lasso: draw around strokes, texts and pictures to select them (Xournal++'s rule: wholly inside), or tap
// one. The selection is lifted above its page (rendered once into a layer; the tiles leave it out), so moving and
// scaling it is only a layer transform until the Pencil lifts - then the document changes once (one undo step). The
// frame's corners scale, the inside moves; the bar copies, cuts, duplicates and deletes. Copies go to the clipboard as
// .xopp elements (XoppClip) and paste into any page of any note: a tap on an empty place offers "Einfügen".
#import "XSEditorTool.h"

#import "XSSelectionChrome.h"

NS_ASSUME_NONNULL_BEGIN

/// The clipboard type of the app's copies (an XoppClip as XML).
extern NSString *const XSClipPasteboardType;

@interface XSLassoTool : NSObject <XSEditorTool>
@property (nonatomic, readonly) BOOL hasSelection;
/// Selection hit test before the ordinary page hit test: handles can extend beyond the page.
- (nullable XSPageView *)selectionPageAtOverlayPoint:(CGPoint)point;
- (void)perform:(XSSelectionCommand)command;
/// The selection's strokes in this color (one undo step); nothing without a selection.
- (void)recolor:(UIColor *)color;
/// Pastes the clipboard centered at a point of a page (page units); the pasted content becomes the selection.
- (void)pasteAt:(CGPoint)point onPage:(XSPageView *)page;
/// The pages were zoomed: the lifted selection is rendered again at the new resolution.
- (void)zoomEnded;
@end

NS_ASSUME_NONNULL_END
