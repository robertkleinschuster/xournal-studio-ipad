#import "XSEraserTool.h"
#import "XSEraserGeometry.h"

#import "XSDocument+Core.h"
#import "XSMetrics.h"
#import "XSPageView.h"
#import "XSToolSettings.h"

#import <QuartzCore/QuartzCore.h>

#include <cmath>

@implementation XSEraserTool {
    __weak id<XSEditorHost> _host;
    XSPageView *_page;
    UITouch *_touch;
    xournal::EraseDrag _drag;
    xournal::Point _last;    // page units
    CAShapeLayer *_ring;
}

- (instancetype)initWithHost:(id<XSEditorHost>)host {
    if ((self = [super init])) _host = host;
    return self;
}

- (NSInteger)activePage { return _page ? _page.page : -1; }

- (double)radius {
    return XSEraserRadius([_host.settings sizeFor:XSToolEraser], _host.settings.preciseEraser,
                          _page.unit * _host.zoomScale);
}

- (xournal::Point)unitsOf:(UITouch *)t {
    CGPoint p = [t preciseLocationInView:_page];
    return {p.x / _page.unit, p.y / _page.unit};
}

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page {
    _touch = touch;
    _page = page;
    _drag = {};
    _last = [self unitsOf:touch];
    [self showRingAt:_last];
    [self eraseAlong:{_last}];
}

- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch != _touch) return;
    // the way from the last sample through this event's samples, a circle every half radius
    double step = [self radius] / 2;
    std::vector<xournal::Point> centers;
    for (UITouch *t in [event coalescedTouchesForTouch:touch] ?: @[touch]) {
        xournal::Point p = [self unitsOf:t];
        double dx = p.x - _last.x, dy = p.y - _last.y;
        int steps = std::max(1, (int)std::ceil(std::hypot(dx, dy) / step));
        for (int i = 1; i <= steps; i++) centers.push_back({_last.x + dx * i / steps, _last.y + dy * i / steps});
        _last = p;
    }
    [self showRingAt:_last];
    [self eraseAlong:centers];
}

- (void)eraseAlong:(std::vector<xournal::Point> const &)centers {
    id<XSEditorHost> host = _host;
    XSInterval measured = XSIntervalBegin(XSMetricErase);
    NSInteger index = _page.currentIndex;
    if (index == NSNotFound) return;
    [host.document eraseAlong:centers radius:[self radius] wholeStrokes:host.settings.wholeStrokeEraser
                       square:host.settings.squareEraser onPage:index drag:_drag];
    XSIntervalEnd(measured);
}

- (void)showRingAt:(xournal::Point)p {
    CGFloat unit = _page.unit, r = [self radius] * unit;
    if (!_ring) {
        _ring = [CAShapeLayer layer];
        _ring.fillColor = [UIColor.systemGrayColor colorWithAlphaComponent:0.15].CGColor;
        _ring.strokeColor = UIColor.systemGrayColor.CGColor;
        _ring.actions = @{@"position": [NSNull null], @"path": [NSNull null]};
        _ring.zPosition = XSToolLayerZ;
        [_page.layer addSublayer:_ring];
    }
    _ring.lineWidth = 1 / MAX(0.01, _host.zoomScale);
    _ring.contentsScale = _page.traitCollection.displayScale * _host.zoomScale;
    CGRect outline = CGRectMake(-r, -r, 2 * r, 2 * r);
    _ring.path = (_host.settings.squareEraser ? [UIBezierPath bezierPathWithRect:outline]
                                              : [UIBezierPath bezierPathWithOvalInRect:outline]).CGPath;
    _ring.position = CGPointMake(p.x * unit, p.y * unit);
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    [self finish];   // what was erased stays erased (also when cancelled), as one undo step
}

// Not meant to erase (a finger that turned into a scroll): the strokes come back, no undo step.
- (void)abandon {
    NSInteger index = _page ? _page.currentIndex : NSNotFound;
    if (index != NSNotFound) [_host.document revertErasing:_drag onPage:index];
    _drag = {};
    [self finish];
}

- (void)finish {
    NSInteger index = _page ? _page.currentIndex : NSNotFound;
    if (index != NSNotFound) {
        id<XSEditorHost> host = _host;
        [host.document endErasing:_drag onPage:index];
        [host toolChangedDocument];
    }
    _drag = {};
    [_ring removeFromSuperlayer];
    _ring = nil;
    _touch = nil;
    _page = nil;
}

@end
