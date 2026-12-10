#import "XSInkTool.h"

#import "XSDocument+Core.h"
#import "XSInkCanvas.h"
#import "XSMetrics.h"
#import "XSPageView.h"
#import "XSToolSettings.h"

#import <QuartzCore/QuartzCore.h>

#include "xournal/model/ShapeQueue.h"
#include "xournal/model/StrokeSnap.h"

static const NSTimeInterval kHoldToStraighten = 0.5;
static const CGFloat kStillDistance = 3;   // screen points the Pencil may wander while held still
static const CGFloat kSnapPoints = 12;     // screen points a stroke's end reaches for another stroke

@implementation XSInkTool {
    __weak id<XSEditorHost> _host;
    XSInkCanvas *_canvas;
    XSPageView *_page;
    UITouch *_touch;
    NSTimer *_hold;          // exists only while the Pencil is down
    CGPoint _still;          // where the Pencil was when it last moved noticeably (page view points)
    BOOL _recognize;         // this stroke may become a shape (Stift, "Formen erkennen")
    xournal::ShapeQueue _shapes;   // the lines drawn last, for shapes of several strokes
    NSInteger _shapesPage;   // the page they are on
    xournal::StrokeSnap::Options _snap;   // this stroke's snapping (page units)
}

- (instancetype)initWithHost:(id<XSEditorHost>)host {
    if ((self = [super init])) {
        _host = host;
        _shapesPage = -1;
    }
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
    CGPoint e0, e1;
    if ([host rulerEdgeNear:[touch preciseLocationInView:page] inView:page a:&e0 b:&e1]) {
        // along the ruler: every sample onto its edge (a straight stroke; holding still has nothing to straighten)
        CGFloat dx = e1.x - e0.x, dy = e1.y - e0.y, len2 = MAX(1e-6, dx * dx + dy * dy);
        _canvas.constrain = ^CGPoint(CGPoint p) {
            CGFloat t = ((p.x - e0.x) * dx + (p.y - e0.y) * dy) / len2;
            return CGPointMake(e0.x + t * dx, e0.y + t * dy);
        };
        _recognize = NO;
    } else {
        [self armSnapping:settings];
    }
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

// "Enden verbinden" / "Waagrecht und senkrecht einrasten" (core StrokeSnap): the straightened line snaps while it
// follows the Pencil (the canvas shows it where it will be written); a freehand stroke when it is finished. Within 12
// points on screen, whatever the zoom.
- (void)armSnapping:(XSToolSettings *)settings {
    _snap = {};
    if (!settings.snapEnds && !settings.snapAxes) return;
    _snap.ends = settings.snapEnds;
    _snap.axes = settings.snapAxes;
    _snap.radius = kSnapPoints / MAX(0.01, _host.zoomScale) * _canvas.unitsPerPoint;
    XSDocument *document = _host.document;
    NSInteger page = _page.page;
    xournal::StrokeSnap::Options options = _snap;
    _canvas.snapLine = ^(xournal::Point &start, xournal::Point &end) {
        auto lines = options.ends ? [document linesNear:start or:end radius:options.radius onPage:page]
                                  : std::vector<std::vector<xournal::Point>>{};
        auto snapped = xournal::StrokeSnap::Apply({start, end}, true, lines, options);
        start = snapped.front();
        end = snapped.back();
    };
}

- (void)snapFreehand:(xournal::StrokeInk &)ink {
    if (!_snap.ends || ink.samples.size() < 2) return;   // only lines snap to the axes
    std::vector<xournal::Point> points;
    points.reserve(ink.samples.size());
    for (auto const &s : ink.samples) points.push_back(s.position);
    auto lines = [_host.document linesNear:points.front() or:points.back() radius:_snap.radius onPage:_page.page];
    if (lines.empty()) return;
    points = xournal::StrokeSnap::Apply(std::move(points), false, lines, _snap);
    for (size_t i = 0; i < points.size(); i++) ink.samples[i].position = points[i];
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    if (!cancelled) {
        BOOL straightened = _canvas.straightened;
        xournal::StrokeInk ink = [_canvas finish:touch event:event];
        if (!straightened && !_recognize) [self snapFreehand:ink];   // a recognized shape is drawn clean by itself
        XSInterval measured = XSIntervalBegin(XSMetricCommit);
        id<XSEditorHost> host = _host;
        if (_recognize && !straightened) [self recognize:ink];
        else {
            [self forgetShapes];   // not a recognized stroke: the next one starts afresh
            [host.document addStroke:ink toPage:_page.page];   // drawn into the idle tiles at once
        }
        XSIntervalEnd(measured);
        [host toolChangedDocument];
        // a tile that was still rendering shows the stroke only after its next render: the canvas stays until then
        XSInkCanvas *canvas = _canvas;
        _canvas = nil;
        [_page whenTilesCurrent:^{ [canvas removeFromSuperview]; }];
    }
    [self endStroke];
}

// The stroke as its shape - alone or joined with the lines drawn just before it (core ShapeQueue) - or as drawn.
- (void)recognize:(xournal::StrokeInk const &)ink {
    XSDocument *document = _host.document;
    NSInteger page = _page.page;
    if (page != _shapesPage) [self forgetShapes];
    _shapesPage = page;
    std::vector<xournal::Point> points;
    points.reserve(ink.samples.size());
    for (auto const &s : ink.samples) points.push_back(s.position);
    auto recognized = _shapes.Recognize(points);   // nothing: the queue is empty again
    if (!recognized) {
        [document addStroke:ink toPage:page];
        return;
    }
    auto written = [document addStroke:ink recognizedAs:[self inkOf:recognized->shape like:ink] joining:recognized->joined
                                toPage:page];
    if (written) _shapes.Written(*recognized, *written);
    else [self forgetShapes];
}

// A clean shape as the shape tools write theirs: one stroke of the pen's width without pressure.
- (xournal::StrokeInk)inkOf:(xournal::RecognizedShape const &)recognized like:(xournal::StrokeInk const &)ink {
    xournal::StrokeInk shape;
    for (auto const &p : recognized.points) shape.samples.push_back({p, 0.5f});
    shape.look = ink.look;
    shape.look.size = [_host.settings sizeFor:XSToolPen];
    shape.look.ignorePressure = true;
    return shape;
}

// The lines drawn before no longer join the next stroke: another page or tool, undo or redo, a stroke that was not
// recognized, the palette changed.
- (void)forgetShapes {
    _shapes.Reset();
    _shapesPage = -1;
}

- (void)settingsChanged { [self forgetShapes]; }

// Not meant to write (a finger that turned into a scroll, a palm): nothing is written.
- (void)abandon { [self endStroke]; }

// Another tool, undo, redo, pages moved, leaving the note: nothing stays open, and the next stroke joins nothing.
- (void)finish {
    [self endStroke];
    [self forgetShapes];
}

- (void)endStroke {
    [_hold invalidate];
    _hold = nil;
    [_canvas removeFromSuperview];
    _canvas = nil;
    _touch = nil;
    _page = nil;
}

@end
