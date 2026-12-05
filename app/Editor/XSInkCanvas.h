// XSInkCanvas - the stroke being written, above its page: Apple Pencil samples (coalesced touches, so every sample
// the Pencil delivered at 240 Hz is kept) plus the predicted ones drawn ahead and replaced by the next real samples.
// Only the area the new segments cover is redrawn each frame. When the Pencil lifts, the stroke goes to the document
// (and into the page's tiles) and the canvas is cleared in the same frame.
//
// Pressure: the Apple Pencil (1st generation) reports force - the stroke is written with per-segment widths as
// Xournal++ does. The Apple Pencil (USB-C) reports none - the stroke is written with the tool's constant width
// (Xournal++'s stroke without pressure). The decision is made per stroke from what the samples say, never from the
// device model.
#import <UIKit/UIKit.h>

#include "xournal/model/Ink.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSInkCanvas : UIView

/// The page units per point of this view (its page view's unit, inverted).
@property (nonatomic) CGFloat unitsPerPoint;
/// The look new strokes get (color, Xournal width at full pressure, highlighter).
@property (nonatomic) xournal::InkLook look;

- (void)begin:(UITouch *)touch event:(UIEvent *)event;
- (void)move:(UITouch *)touch event:(UIEvent *)event;
/// The finished stroke (samples in page units; its look's ignorePressure set from the samples).
- (xournal::StrokeInk)finish:(UITouch *)touch event:(UIEvent *)event;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
