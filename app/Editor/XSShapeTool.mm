#import "XSShapeTool.h"

#import "XSDocument+Core.h"
#import "XSPageView.h"
#import "XSToolSettings.h"

#import <QuartzCore/QuartzCore.h>

#include "xournal/model/ToolGeometry.h"

@implementation XSShapeTool {
    __weak id<XSEditorHost> _host;
    XSPageView *_page;
    UITouch *_touch;
    xournal::Point _start, _end;   // page units
    CAShapeLayer *_preview;
}

- (instancetype)initWithHost:(id<XSEditorHost>)host {
    if ((self = [super init])) _host = host;
    return self;
}

- (NSInteger)activePage { return _page ? _page.page : -1; }

- (xournal::Point)unitsOf:(UITouch *)t {
    CGPoint p = [t preciseLocationInView:_page];
    return {p.x / _page.unit, p.y / _page.unit};
}

- (std::vector<xournal::Point>)outline {
    XSToolSettings *s = _host.settings;
    return xournal::ShapeOutline((xournal::ShapeKind)s.shape, _start, _end, [s sizeFor:XSToolShape]);
}

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page {
    _touch = touch;
    _page = page;
    _start = _end = [self unitsOf:touch];
    id<XSEditorHost> host = _host;
    _preview = [CAShapeLayer layer];
    _preview.fillColor = nil;
    _preview.strokeColor = [host.settings colorFor:XSToolShape].CGColor;
    _preview.lineWidth = [host.settings sizeFor:XSToolShape] * page.unit;
    _preview.lineCap = kCALineCapRound;
    _preview.lineJoin = kCALineJoinRound;
    _preview.contentsScale = page.traitCollection.displayScale * host.zoomScale;
    _preview.actions = @{@"path": [NSNull null]};
    _preview.zPosition = XSToolLayerZ;
    [page.layer addSublayer:_preview];
}

- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch != _touch) return;
    _end = [self unitsOf:touch];
    UIBezierPath *path = [UIBezierPath bezierPath];
    CGFloat unit = _page.unit;
    auto points = [self outline];
    for (size_t i = 0; i < points.size(); i++) {
        CGPoint p = CGPointMake(points[i].x * unit, points[i].y * unit);
        if (i == 0) [path moveToPoint:p]; else [path addLineToPoint:p];
    }
    _preview.path = path.CGPath;
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    if (!cancelled) {
        _end = [self unitsOf:touch];
        // a tap is no shape: the Pencil moved less than two screen points
        double moved = (std::abs(_end.x - _start.x) + std::abs(_end.y - _start.y)) * _page.unit * _host.zoomScale;
        if (moved >= 2) {
            [self commit];
            CAShapeLayer *preview = _preview;   // until the tiles show the stroke
            _preview = nil;
            [_page whenTilesCurrent:^{ [preview removeFromSuperlayer]; }];
        }
    }
    [self finish];
}

- (void)commit {
    id<XSEditorHost> host = _host;
    XSToolSettings *s = host.settings;
    CGFloat r, g, b, a;
    [[s colorFor:XSToolShape] getRed:&r green:&g blue:&b alpha:&a];
    xournal::StrokeInk ink;
    for (auto const &p : [self outline]) ink.samples.push_back({p, 0.5f});
    ink.look.color = {0xFF, (uint8_t)lround(r * 255), (uint8_t)lround(g * 255), (uint8_t)lround(b * 255)};
    ink.look.size = [s sizeFor:XSToolShape];   // no pressure: the written width
    ink.look.ignorePressure = true;
    [host.document addStroke:ink toPage:_page.page];
    [host toolChangedDocument];
}

// Not meant to write (a finger that turned into a scroll, a palm): nothing is written.
- (void)abandon { [self finish]; }

- (void)finish {
    [_preview removeFromSuperlayer];
    _preview = nil;
    _touch = nil;
    _page = nil;
}

@end
