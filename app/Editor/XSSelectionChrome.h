// XSSelectionChrome - the selection's frame on the screen: a dashed frame with four corner handles (they scale, the inside
// moves), or two endpoint handles for a line/arrow, and a bar of commands above it (Ausschneiden, Kopieren, Duplizieren, Farbe, Löschen). Lives in the editor's overlay
// view (not zoomed: frame and handles keep their size at any zoom); the bar takes its own touches; frame touches are routed to the editor
// even outside the page (XSLassoTool).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XSSelectionCommand) { XSSelectionCut, XSSelectionCopy, XSSelectionDuplicate, XSSelectionDelete };

@interface XSSelectionChrome : UIView
/// Handle size on the screen (points), the frame's margin around the selection.
@property (class, nonatomic, readonly) CGFloat handleSize, margin;
@property (nonatomic, copy, nullable) void (^command)(XSSelectionCommand command);
/// "Farbe": the colors offered (the pen's palette) with their names; the chosen one goes to `recolor`.
@property (nonatomic, copy) NSArray<UIColor *> *colors;
@property (nonatomic, copy) NSArray<NSString *> *colorNames;
@property (nonatomic, copy, nullable) void (^recolor)(UIColor *color);
/// Routes frame touches to the editor's input view, including handles outside the page.
@property (nonatomic, copy, nullable) UIView * _Nullable (^touchTarget)(CGPoint point);
/// The selection's area in this view's coordinates (without margin); the bar is hidden while dragging.
- (void)showLineFrom:(CGPoint)start to:(CGPoint)end barVisible:(BOOL)bar;
- (void)showAround:(CGRect)rect barVisible:(BOOL)bar;
@end

NS_ASSUME_NONNULL_END
