#import "XSLaserTool.h"

#import "XSPageView.h"
#import "XSToolSettings.h"

#import <QuartzCore/QuartzCore.h>

static const CGFloat kWidth = 4;        // screen points
static const NSTimeInterval kFade = 0.4;

@implementation XSLaserTool {
    __weak id<XSEditorHost> _host;
    UITouch *_touch;
    XSPageView *_page;
    CAShapeLayer *_trail;
    UIBezierPath *_path;
    NSMutableArray<CAShapeLayer *> *_trails;   // drawn and not yet faded
}

- (instancetype)initWithHost:(id<XSEditorHost>)host {
    if ((self = [super init])) {
        _host = host;
        _trails = [NSMutableArray array];
    }
    return self;
}

- (NSInteger)activePage { return _touch ? _page.page : -1; }

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page {
    _touch = touch;
    _page = page;
    CGFloat zoom = MAX(0.01, _host.zoomScale);
    _path = [UIBezierPath bezierPath];
    [_path moveToPoint:[touch preciseLocationInView:page]];
    [_path addLineToPoint:[touch preciseLocationInView:page]];   // a dot when the Pencil only taps
    _trail = [CAShapeLayer layer];
    _trail.strokeColor = UIColor.systemRedColor.CGColor;
    _trail.fillColor = nil;
    _trail.lineWidth = kWidth / zoom;
    _trail.lineCap = kCALineCapRound;
    _trail.lineJoin = kCALineJoinRound;
    _trail.shadowColor = UIColor.systemRedColor.CGColor;
    _trail.shadowOpacity = 0.9;
    _trail.shadowRadius = 5 / zoom;
    _trail.shadowOffset = CGSizeZero;
    _trail.zPosition = XSToolLayerZ + 2;
    _trail.actions = @{@"path": [NSNull null]};
    _trail.contentsScale = page.traitCollection.displayScale * zoom;
    _trail.path = _path.CGPath;
    [page.layer addSublayer:_trail];
    [_trails addObject:_trail];
}

- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch != _touch) return;
    for (UITouch *t in [event coalescedTouchesForTouch:touch] ?: @[touch]) [_path addLineToPoint:[t preciseLocationInView:_page]];
    _trail.path = _path.CGPath;
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    [self endTrail:cancelled];
}

- (void)endTrail:(BOOL)cancelled {
    if (!_touch) return;
    _touch = nil;
    CAShapeLayer *trail = _trail;
    _trail = nil;
    _path = nil;
    NSTimeInterval wait = cancelled ? 0 : _host.settings.laserSeconds;
    __weak XSLaserTool *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf fade:trail];
    });
}

- (void)fade:(CAShapeLayer *)trail {
    if (![_trails containsObject:trail]) return;
    [CATransaction begin];
    [CATransaction setAnimationDuration:kFade];
    [CATransaction setCompletionBlock:^{
        [trail removeFromSuperlayer];
        [self->_trails removeObject:trail];
    }];
    trail.opacity = 0;
    [CATransaction commit];
}

- (void)abandon { [self endTrail:YES]; }

- (void)finish {
    for (CAShapeLayer *t in _trails) [t removeFromSuperlayer];
    [_trails removeAllObjects];
    _trail = nil;
    _touch = nil;
}

@end
