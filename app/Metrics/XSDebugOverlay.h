// XSDebugOverlay - the editor's measurements on the iPad itself (XSMetrics): live stroke draw time and latency, frame
// intervals while writing, tile render time, commit and eraser times, the memory footprint. Off by default; switched
// on and off with a three-finger long press on a note, or in the Settings app (Xournal Studio > "Messwerte anzeigen").
// Tapping it resets the counters. Updates twice a second only while it is shown; the frame clock (CADisplayLink) runs
// only while the Pencil writes with the overlay shown.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// NSUserDefaults key of the switch (also the Settings app's, res/Settings.bundle).
extern NSString *const XSDebugOverlayDefaultsKey;

@interface XSDebugOverlay : UIView
/// Whether the user switched it on (defaults).
@property (class, nonatomic) BOOL enabled;
/// The Pencil started / stopped writing: the frame clock runs in between (only when shown).
- (void)writingBegan;
- (void)writingEnded;
@end

NS_ASSUME_NONNULL_END
