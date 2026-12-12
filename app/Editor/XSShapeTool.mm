#import "XSShapeTool.h"

#import "XSDocument+Core.h"
#import "XSPageView.h"
#import "XSToolSettings.h"

#import <QuartzCore/QuartzCore.h>

#include "xournal/model/Ink.h"
#include "xournal/model/StrokeSnap.h"
#include "xournal/model/ToolGeometry.h"

static const CGFloat kSnapPoints = 12;   // screen points an end reaches for another stroke (as the pen's)

@implementation XSShapeTool {
    __weak id<XSEditorHost> _host;
    XSPageView *_page;
    UITouch *_touch;
    xournal::Point _start, _end;   // page units, as dragged
    CAShapeLayer *_preview;
    std::vector<xournal::Point> _contour;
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
    if (s.shape == XSShapeFill) return _contour;
    auto [start, end] = [self snapped];
    return xournal::ShapeOutline((xournal::ShapeKind)s.shape, start, end, [s sizeFor:XSToolShape]);
}

// A line or an arrow snaps as the pen's straightened line does (TestFlight feedback "Einrastfunktion bei 90 und 0 Grad
// und snapping"): its ends onto nearby strokes' ends or lines, then to horizontal/vertical within a few degrees - the
// pen's switches "Enden verbinden" and "Waagrecht und senkrecht einrasten" (core StrokeSnap), shown while dragging.
- (std::pair<xournal::Point, xournal::Point>)snapped {
    XSToolSettings *s = _host.settings;
    auto kind = (xournal::ShapeKind)s.shape;
    if ((kind != xournal::ShapeKind::Line && kind != xournal::ShapeKind::Arrow) || (!s.snapEnds && !s.snapAxes))
        return {_start, _end};
    xournal::StrokeSnap::Options options;
    options.ends = s.snapEnds;
    options.axes = s.snapAxes;
    options.radius = kSnapPoints / MAX(0.01, _host.zoomScale) / _page.unit;
    auto lines = options.ends ? [_host.document linesNear:_start or:_end radius:options.radius onPage:_page.page]
                              : std::vector<std::vector<xournal::Point>>{};
    auto points = xournal::StrokeSnap::Apply({_start, _end}, true, lines, options);
    return {points.front(), points.back()};
}

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page {
    _touch = touch;
    _page = page;
    _start = _end = [self unitsOf:touch];
    _contour = {_start};
    id<XSEditorHost> host = _host;
    _preview = [CAShapeLayer layer];
    _preview.fillColor = host.settings.shape == XSShapeFill ? [host.settings colorFor:XSToolShape].CGColor : nil;
    _preview.strokeColor = [host.settings colorFor:XSToolShape].CGColor;
    _preview.lineWidth = xournal::InkWidth::EvenWidth([host.settings sizeFor:XSToolShape]) * page.unit;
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
    if (_host.settings.shape == XSShapeFill) _contour.push_back(_end);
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
        if (_host.settings.shape == XSShapeFill && moved < 2 && _contour.size() < 3) {
            auto render = [_host.document renderOfPage:_page.page];
            BOOL found = NO;
            for (auto it = render->strokes.rbegin(); it != render->strokes.rend(); ++it) {
                auto const &points = it->points;
                if (points.size() < 4 || points.front() != points.back() || !xournal::InPolygon(points, _end)) continue;
                _contour = points;
                [self commit];
                found = YES;
                break;
            }
            if (!found) [_host toolHint:@"In eine geschlossene Kontur tippen oder eine Fläche zeichnen."];
        } else if (moved >= 2 || (_host.settings.shape == XSShapeFill && _contour.size() >= 3)) {
            if (_host.settings.shape == XSShapeFill) _contour.push_back(_end);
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
    if (s.shape == XSShapeFill) {
        [host.document addFilledContour:_contour color:{0xFF, (uint8_t)lround(r * 255), (uint8_t)lround(g * 255), (uint8_t)lround(b * 255)} onPage:_page.page];
        [host toolChangedDocument];
        return;
    }
    xournal::StrokeInk ink;
    for (auto const &p : [self outline]) ink.samples.push_back({p, 0.5f});
    ink.look.color = {0xFF, (uint8_t)lround(r * 255), (uint8_t)lround(g * 255), (uint8_t)lround(b * 255)};
    ink.look.size = xournal::InkWidth::EvenWidth([s sizeFor:XSToolShape]);   // as wide as average handwriting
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
