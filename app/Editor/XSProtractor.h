// XSProtractor - the protractor (Winkelmesser): a translucent circle above the pages, moved with one finger,
// resized and turned with two (snapping to every 15° within 3°). Its diameter measures centimetres of the page at
// the current zoom. A stroke starting near the rim follows the circle exactly. It is not part of the note; the
// Pencil writes through it, forwarding its touches to the editor just as XSRuler does.
#import "XSRuler.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSProtractor : UIView
- (instancetype)initWithTarget:(id<XSRulerPencilTarget>)target;
/// Screen points per millimetre of the page now (the diameter).
@property (nonatomic) CGFloat pointsPerMillimetre;
/// The circle a stroke starting at `point` (in `view`) follows, in `view`'s coordinates; NO: not near the rim.
- (BOOL)rimNear:(CGPoint)point inView:(UIView *)view center:(CGPoint *)center radius:(CGFloat *)radius;
@end

NS_ASSUME_NONNULL_END
