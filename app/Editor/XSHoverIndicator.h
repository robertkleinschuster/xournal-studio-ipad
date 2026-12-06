// XSHoverIndicator - where a hovering Apple Pencil would write: a ring of the tool's width (the ink's color), or the
// eraser's circle, above the pages. Pencil hover exists on iPads with M2 and later (UIHoverGestureRecognizer reports
// the Pencil above the screen); the iPad 10th generation and the iPhone never report it, so there the indicator is
// simply never shown - nothing is checked by device model.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSHoverIndicator : NSObject
/// Shown in `view` (the editor's overlay: not zoomed).
- (instancetype)initWithView:(UIView *)view;
/// At `point` of the view: a circle of `diameter` points, filled faintly and outlined in `color`.
- (void)showAt:(CGPoint)point diameter:(CGFloat)diameter color:(UIColor *)color;
- (void)hide;
@end

NS_ASSUME_NONNULL_END
