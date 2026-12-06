#import "XSInkTool.h"

#import "XSDocument+Core.h"
#import "XSInkCanvas.h"
#import "XSMetrics.h"
#import "XSPageView.h"
#import "XSToolSettings.h"

#import <QuartzCore/QuartzCore.h>

#include "xournal/model/ShapeRecognizer.h"

static const NSTimeInterval kHoldToStraighten = 0.5;
static const CGFloat kStillDistance = 3;   // screen points the Pencil may wander while held still

@implementation XSInkTool {
    __weak id<XSEditorHost> _host;
    XSInkCanvas *_canvas;
    XSPageView *_page;
    UITouch *_touch;
    NSTimer *_hold;          // exists only while the Pencil is down
    CGPoint _still;          // where the Pencil was when it last moved noticeably (page view points)
    BOOL _recognize;         // this stroke may become a shape (Stift, "Formen erkennen")
}

- (instancetype)initWithHost:(id<XSEditorHost>)host {
    if ((self = [super init])) _host = host;
    return self;
}

- (NSInteger)activePage { return _page ? _page.page : -1; }

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page {
    id<XSEditorHost> host = _host;
    XSToolSettings *settings = host.settings;
    XSTool tool = settings.tool;
    _touch = touch;
    _page = page;
    _recognize = tool == XSToolPen && settings.recognizeShapes;
    _canvas = [[XSInkCanvas alloc] initWithFrame:page.bounds];
    _canvas.unitsPerPoint = 1 / page.unit;
    _canvas.contentScaleFactor = page.traitCollection.displayScale * host.zoomScale;
    CGFloat r, g, b, a;
    [[settings colorFor:tool] getRed:&r green:&g blue:&b alpha:&a];
    xournal::InkLook look;
    look.color = {0xFF, (uint8_t)lround(r * 255), (uint8_t)lround(g * 255), (uint8_t)lround(b * 255)};
    look.size = [settings sizeFor:tool];
    look.highlighter = tool == XSToolHighlighter;
    look.ignorePressure = false;
    _canvas.look = look;
    _canvas.pencil = tool == XSToolPencil;
    _canvas.layer.zPosition = XSToolLayerZ;
    [page addSubview:_canvas];
    [_canvas begin:touch event:event];
    if (settings.holdToStraighten) {
        _still = [touch preciseLocationInView:page];
        [self armHold:[NSDate dateWithTimeIntervalSinceNow:kHoldToStraighten]];
    }
}

// One timer per stroke; moving the Pencil pushes its time back.
- (void)armHold:(NSDate *)when {
    __weak XSInkTool *weakSelf = self;
    _hold = [[NSTimer alloc] initWithFireDate:when interval:0 repeats:NO block:^(NSTimer *t) { [weakSelf held]; }];
    [NSRunLoop.mainRunLoop addTimer:_hold forMode:NSRunLoopCommonModes];
}

- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch != _touch) return;
    [_canvas move:touch event:event];
    if (!_hold || _canvas.straightened) return;
    CGPoint p = [touch preciseLocationInView:_page];
    CGFloat still = kStillDistance / MAX(0.01, _host.zoomScale);
    if (hypot(p.x - _still.x, p.y - _still.y) > still) {   // moving: the half second starts again
        _still = p;
        _hold.fireDate = [NSDate dateWithTimeIntervalSinceNow:kHoldToStraighten];
    }
}

- (void)held {
    _hold = nil;
    if (![_canvas straighten]) [self armHold:NSDate.distantFuture];   // too short for a line yet: the next hold counts
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    if (!cancelled) {
        BOOL straightened = _canvas.straightened;
        xournal::StrokeInk ink = [_canvas finish:touch event:event];
        XSInterval measured = XSIntervalBegin(XSMetricCommit);
        id<XSEditorHost> host = _host;
        std::optional<xournal::StrokeInk> shape;
        if (_recognize && !straightened) shape = [self shapeOf:ink];
        if (shape) [host.document addStroke:ink recognizedAs:*shape toPage:_page.page];
        else [host.document addStroke:ink toPage:_page.page];   // drawn into the idle tiles at once
        XSIntervalEnd(measured);
        [host toolChangedDocument];
        // a tile that was still rendering shows the stroke only after its next render: the canvas stays until then
        XSInkCanvas *canvas = _canvas;
        _canvas = nil;
        [_page whenTilesCurrent:^{ [canvas removeFromSuperview]; }];
    }
    [self finish];
}

// The clean shape the stroke was drawn as: one stroke of the pen's width without pressure, as the shape tools write.
- (std::optional<xournal::StrokeInk>)shapeOf:(xournal::StrokeInk const &)ink {
    std::vector<xournal::Point> points;
    points.reserve(ink.samples.size());
    for (auto const &s : ink.samples) points.push_back(s.position);
    auto recognized = xournal::RecognizeShape(points);
    if (!recognized) return std::nullopt;
    xournal::StrokeInk shape;
    for (auto const &p : recognized->points) shape.samples.push_back({p, 0.5f});
    shape.look = ink.look;
    shape.look.size = [_host.settings sizeFor:XSToolPen];
    shape.look.ignorePressure = true;
    return shape;
}

// Not meant to write (a finger that turned into a scroll, a palm): nothing is written.
- (void)abandon { [self finish]; }

- (void)finish {
    [_hold invalidate];
    _hold = nil;
    [_canvas removeFromSuperview];
    _canvas = nil;
    _touch = nil;
    _page = nil;
}

@end
