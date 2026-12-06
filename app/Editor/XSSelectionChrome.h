// XSSelectionChrome - the selection's frame on the screen: a dashed frame with four corner handles (they scale, the inside
// moves) and a bar of commands above it (Ausschneiden, Kopieren, Duplizieren, Löschen). Lives in the editor's overlay
// view (not zoomed: frame and handles keep their size at any zoom); only the bar takes touches - the Pencil's drags on
// the frame reach the page below (XSLassoTool).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XSSelectionCommand) { XSSelectionCut, XSSelectionCopy, XSSelectionDuplicate, XSSelectionDelete };

@interface XSSelectionChrome : UIView
/// Handle size on the screen (points), the frame's margin around the selection.
@property (class, nonatomic, readonly) CGFloat handleSize, margin;
@property (nonatomic, copy, nullable) void (^command)(XSSelectionCommand command);
/// The selection's area in this view's coordinates (without margin); the bar is hidden while dragging.
- (void)showAround:(CGRect)rect barVisible:(BOOL)bar;
@end

NS_ASSUME_NONNULL_END
