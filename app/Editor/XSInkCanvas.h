// XSInkCanvas - the stroke being written, above its page: Apple Pencil samples (coalesced touches, so every sample
// the Pencil delivered at 240 Hz is kept) plus the predicted ones drawn ahead and replaced by the next real samples.
// Only the area the new segments cover is redrawn each frame. When the Pencil lifts, the stroke goes to the document
// (and into the page's tiles) and the canvas is cleared in the same frame.
//
// Pressure: the Apple Pencil (1st generation) reports force - the stroke is written with per-segment widths as
// Xournal++ does. Force becomes pressure by InkWidth::PressureOfForce: an average touch writes the tool's
// nominal width. The Apple Pencil (USB-C) reports none - the stroke is written with one even width, the nominal one
// (InkWidth::EvenWidth; Xournal++'s stroke without pressure), as straightened lines and shapes are; the highlighter
// keeps its full width. The decision is made per stroke from what the samples say, never from the
// device model.
//
// Bleistift (`pencil`): each sample also keeps the Pencil's altitude and azimuth; a segment is as wide as the tilted
// lead reaches across it (core PencilTip), drawn and written exactly so - a pen stroke with per-segment widths.
//
// Measured (XSMetrics): each frame's draw time and how old the newest Pencil sample is when it is drawn.
#import <UIKit/UIKit.h>

#include "xournal/model/Ink.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSInkCanvas : UIView

/// The page units per point of this view (its page view's unit, inverted).
@property (nonatomic) CGFloat unitsPerPoint;
/// The look new strokes get (color, Xournal width at full pressure, highlighter).
@property (nonatomic) xournal::InkLook look;
/// The pencil: tilt widens the segments (set before -begin:).
@property (nonatomic) BOOL pencil;
/// How much of the Pencil's pressure reaches the width (XSToolSettings pressureSensitivity; 0: none - one even width).
/// Set before -begin:.
@property (nonatomic) double pressureSensitivity;
/// Where a sample really goes (this view's points): the ruler's edge (set before -begin:; nil: where the Pencil is).
@property (nonatomic, copy, nullable) CGPoint (^constrain)(CGPoint point);
/// A straightened line's ends as they snap (page units; core StrokeSnap): called with the line's start and the Pencil's
/// end while the line follows the Pencil, so the line shows where it will be written. nil: as drawn.
@property (nonatomic, copy, nullable) void (^snapLine)(xournal::Point &start, xournal::Point &end);

- (void)begin:(UITouch *)touch event:(UIEvent *)event;
- (void)move:(UITouch *)touch event:(UIEvent *)event;
/// Held still: the stroke becomes a straight line from its start to the Pencil, which then moves its end (written
/// without pressure, the tool's width). NO when the stroke is too short to be a line.
- (BOOL)straighten;
@property (nonatomic, readonly) BOOL straightened;
/// The stroke's points so far (page units): what a hold recognizes.
- (std::vector<xournal::Point>)points;
/// Held still and recognized: the stroke shows as this clean shape (page units, drawn without pressure in the tool's
/// width) and stays so - the Pencil moving on changes nothing. -finish: still returns the stroke as it was drawn (the
/// shape's undo brings it back).
- (void)shapeAs:(std::vector<xournal::Point> const &)points;
@property (nonatomic, readonly) BOOL shaped;
/// The finished stroke (samples in page units; its look's ignorePressure set from the samples).
- (xournal::StrokeInk)finish:(UITouch *)touch event:(UIEvent *)event;
- (void)cancel;
/// After -finish:, the stroke as it is written (its ends snapped): the same samples at these points (page units), so
/// the canvas - showing until the tiles have the stroke - never shows it twice.
- (void)showPoints:(std::vector<xournal::Point> const &)points;

@end

NS_ASSUME_NONNULL_END
