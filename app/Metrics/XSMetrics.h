// XSMetrics - the editor measures itself (Instruments needs Xcode, which this project does not have): signposts for
// Instruments-free tools and the logs (os_signpost, subsystem "tools.robs.xournalstudio", category "Editor"), and
// counters the debug overlay shows on the iPad (XSDebugOverlay).
//
// Measured: the live stroke - how long a frame of the canvas takes to draw and how old the newest Pencil sample is
// when it is drawn (latency), and the time between frames while writing (dropped frames at 60 Hz); tile rendering;
// committing a stroke; the app's memory footprint (phys_footprint, what iOS counts against the app). Recording costs a
// few additions per frame; nothing runs while nothing is drawn.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <os/signpost.h>

NS_ASSUME_NONNULL_BEGIN

/// A statistic over the last samples: newest, mean, maximum (ms).
typedef struct {
    double last, mean, max;
    NSUInteger count;
} XSMetricsValue;

typedef NS_ENUM(NSInteger, XSMetric) {
    XSMetricStrokeDraw,     // the live canvas' drawRect
    XSMetricStrokeLatency,  // newest Pencil sample -> drawn
    XSMetricFrameInterval,  // between frames while writing (CADisplayLink, only while the overlay is on)
    XSMetricTile,           // one 512 px tile
    XSMetricCommit,         // a finished stroke into the tiles
    XSMetricErase,          // one eraser event (cut + render list)
    XSMetricCount
};

/// A measured interval: a signpost interval in the "Editor" log (named after the metric: "LiveStroke", "Tile", "Commit",
/// "Erase") and, when it ends, a recorded duration.
typedef struct {
    XSMetric metric;
    os_signpost_id_t sign;
    double start;
} XSInterval;

FOUNDATION_EXTERN XSInterval XSIntervalBegin(XSMetric metric);
FOUNDATION_EXTERN void XSIntervalEnd(XSInterval interval);

/// Records a duration in milliseconds (main thread or any: the counters are atomic enough for display).
FOUNDATION_EXTERN void XSMetricsRecord(XSMetric metric, double milliseconds);
FOUNDATION_EXTERN XSMetricsValue XSMetricsGet(XSMetric metric);
/// Frames longer than 1.5 x 16.7 ms since the counters were reset.
FOUNDATION_EXTERN NSUInteger XSMetricsDroppedFrames(void);
FOUNDATION_EXTERN void XSMetricsReset(void);

/// The app's memory footprint (bytes), as iOS counts it against the app's limit.
FOUNDATION_EXTERN uint64_t XSMetricsFootprint(void);

/// Milliseconds between two CACurrentMediaTime()/mach times.
static inline double XSMillis(double from, double to) { return (to - from) * 1000; }

NS_ASSUME_NONNULL_END
