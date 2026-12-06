#import "XSDebugOverlay.h"

#import "XSMetrics.h"

#import <QuartzCore/QuartzCore.h>

NSString *const XSDebugOverlayDefaultsKey = @"XSDebugOverlay";

@implementation XSDebugOverlay {
    UILabel *_label;
    NSTimer *_timer;
    CADisplayLink *_frames;
    CFTimeInterval _lastFrame;
}

+ (BOOL)enabled { return [NSUserDefaults.standardUserDefaults boolForKey:XSDebugOverlayDefaultsKey]; }
+ (void)setEnabled:(BOOL)enabled { [NSUserDefaults.standardUserDefaults setBool:enabled forKey:XSDebugOverlayDefaultsKey]; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.72];
        self.layer.cornerRadius = 10;
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = @"Messwerte";
        self.accessibilityHint = @"Tippen setzt die Werte zurück";
        _label = [UILabel new];
        _label.numberOfLines = 0;
        _label.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
        _label.textColor = UIColor.whiteColor;
        _label.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_label];
        [NSLayoutConstraint activateConstraints:@[
            [_label.topAnchor constraintEqualToAnchor:self.topAnchor constant:8],
            [_label.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-8],
            [_label.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:10],
            [_label.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-10],
        ]];
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(reset)]];
    }
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self updateTimer];
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self updateTimer];
}

// Twice a second while shown; nothing otherwise.
- (void)updateTimer {
    BOOL shown = self.window && !self.hidden;
    if (shown && !_timer) {
        __weak XSDebugOverlay *weakSelf = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) { [weakSelf update]; }];
        [self update];
    } else if (!shown) {
        [_timer invalidate];
        _timer = nil;
        [self writingEnded];
    }
}

- (void)reset {
    XSMetricsReset();
    [self update];
}

- (void)writingBegan {
    if (self.hidden || !self.window || _frames) return;
    _frames = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    _lastFrame = 0;
    [_frames addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)writingEnded {
    [_frames invalidate];
    _frames = nil;
}

- (void)frame:(CADisplayLink *)link {
    if (_lastFrame > 0) XSMetricsRecord(XSMetricFrameInterval, XSMillis(_lastFrame, link.timestamp));
    _lastFrame = link.timestamp;
}

static NSString *Line(NSString *name, XSMetric metric) {
    XSMetricsValue v = XSMetricsGet(metric);
    if (v.count == 0) return [NSString stringWithFormat:@"%@ –", name];
    return [NSString stringWithFormat:@"%@ %5.1f ms  Ø %5.1f  max %5.1f", name, v.last, v.mean, v.max];
}

- (void)update {
    double megabytes = (double)XSMetricsFootprint() / (1024.0 * 1024.0);
    _label.text = [@[
        Line(@"Strich zeichnen", XSMetricStrokeDraw),
        Line(@"Strich Latenz  ", XSMetricStrokeLatency),
        Line(@"Frame-Abstand  ", XSMetricFrameInterval),
        [NSString stringWithFormat:@"Frames verpasst %lu", (unsigned long)XSMetricsDroppedFrames()],
        Line(@"Kachel rendern ", XSMetricTile),
        Line(@"Strich übernehm", XSMetricCommit),
        Line(@"Radieren       ", XSMetricErase),
        [NSString stringWithFormat:@"Speicher %.1f MB", megabytes],
    ] componentsJoinedByString:@"\n"];
}

@end
