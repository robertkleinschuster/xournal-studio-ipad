// XSRuler - the ruler (Lineal), as the Windows app has Windows' ruler: a long translucent bar above the pages, moved
// with one finger and turned with two (snapping to 0°, 45°, 90° ... within 3°; the angle shows while it turns). A
// stroke that starts at one of its long edges follows that edge exactly (XSInkTool asks -edgeNear:inView:). It
// measures in centimetres of the page at the current zoom. It is not part of the note. The Pencil writes through it:
// its touches go on to the editor.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol XSRulerPencilTarget <NSObject>
- (void)touchBegan:(UITouch *)touch event:(UIEvent *)event;
- (void)touchMoved:(UITouch *)touch event:(UIEvent *)event;
- (void)touchEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled;
@end

@interface XSRuler : UIView
- (instancetype)initWithTarget:(id<XSRulerPencilTarget>)target;
/// Screen points per millimetre of the page now (the ticks).
@property (nonatomic) CGFloat pointsPerMillimetre;
/// The long edge a stroke starting at `point` (in `view`'s coordinates) follows: its two ends in `view`'s coordinates;
/// NO when the point is not at an edge.
- (BOOL)edgeNear:(CGPoint)point inView:(UIView *)view a:(CGPoint *)a b:(CGPoint *)b;
@end

NS_ASSUME_NONNULL_END
