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
    BOOL _holdShapes;        // holding still may make this stroke a shape (Stift, Bleistift), not only a line
    std::optional<xournal::JoinedShape> _heldShape;   // what holding still made of this stroke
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
    _snap = {};          // nothing from the stroke before (a stroke along the ruler snaps to nothing)
    _heldShape.reset();
    _holdShapes = tool == XSToolPen || tool == XSToolPencil;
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
    _canvas.pressureSensitivity = settings.pressureSensitivity;
    CGPoint e0, e1, center;
    CGFloat radius;
    if ([host rulerEdgeNear:[touch preciseLocationInView:page] inView:page a:&e0 b:&e1]) {
        // along the ruler: every sample onto its edge (a straight stroke; holding still has nothing to straighten)
        CGFloat dx = e1.x - e0.x, dy = e1.y - e0.y, len2 = MAX(1e-6, dx * dx + dy * dy);
        _canvas.constrain = ^CGPoint(CGPoint p) {
            CGFloat t = ((p.x - e0.x) * dx + (p.y - e0.y) * dy) / len2;
            return CGPointMake(e0.x + t * dx, e0.y + t * dy);
        };
        _recognize = NO;
        _holdShapes = NO;
    } else if ([host protractorRimNear:[touch preciseLocationInView:page] inView:page center:&center radius:&radius]) {
        // Every sample stays on the rim, including when the Pencil passes through the center.
        _canvas.constrain = ^CGPoint(CGPoint p) {
            CGFloat dx = p.x - center.x, dy = p.y - center.y, length = hypot(dx, dy);
            if (length < 1e-6) return CGPointMake(center.x + radius, center.y);
            return CGPointMake(center.x + radius * dx / length, center.y + radius * dy / length);
        };
        _recognize = NO;
        _holdShapes = NO;
    } else {
        [self armSnapping:settings];
    }
    _canvas.layer.zPosition = XSToolLayerZ;
    [page addSubview:_canvas];
    [_canvas begin:touch event:event];
    if (settings.holdToStraighten && !_canvas.constrain) {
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

// Held still: a shape when the stroke is drawn as one - an arrow, rectangle, triangle, circle, ... alone or with the
// lines drawn just before (core ShapeQueue; TestFlight feedback 2026-12-10 "Pfeile auch automatisch erkennen wenn
// länger gehalten wird") - else a straight line whose end follows the Pencil.
- (void)held {
    _hold = nil;
    if ([self shapeHeld]) return;
    if (![_canvas straighten]) [self armHold:NSDate.distantFuture];   // too short for a line yet: the next hold counts
}

- (BOOL)shapeHeld {
    if (!_holdShapes) return NO;
    NSInteger page = _page.page;
    if (page != _shapesPage) [self forgetShapes];
    _shapesPage = page;
    auto recognized = _shapes.Recognize([_canvas points]);
    if (!recognized || recognized->shape.kind == xournal::RecognizedKind::Line) return NO;
    _heldShape = std::move(recognized);
    [_canvas shapeAs:_heldShape->shape.points];
    return YES;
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

// Only a stroke that looks drawn - a line, a curve - not writing (core StrokeSnap::IsDrawing), and never the
// highlighter's: an i's dot or a letter's end stays where it was written.
- (void)snapFreehand:(xournal::StrokeInk &)ink {
    if (!_snap.ends || ink.samples.size() < 2 || ink.look.highlighter) return;   // only lines snap to the axes
    std::vector<xournal::Point> points;
    points.reserve(ink.samples.size());
    for (auto const &s : ink.samples) points.push_back(s.position);
    if (!xournal::StrokeSnap::IsDrawing(points, _snap.radius)) return;
    auto lines = [_host.document linesNear:points.front() or:points.back() radius:_snap.radius onPage:_page.page];
    if (lines.empty()) return;
    points = xournal::StrokeSnap::Apply(std::move(points), false, lines, _snap);
    for (size_t i = 0; i < points.size(); i++) ink.samples[i].position = points[i];
    [_canvas showPoints:points];
}

// The stroke as drawn, replaced by the shape holding still made of it (and of the lines it joins): undone in two steps
// as a recognized shape is - first the drawn stroke comes back, then it goes.
- (void)writeHeldShape:(xournal::StrokeInk const &)ink {
    auto shape = std::move(*_heldShape);
    _heldShape.reset();
    auto written = [_host.document addStroke:ink recognizedAs:[self inkOf:shape.shape like:ink] joining:shape.joined
                                      toPage:_page.page];
    if (written) _shapes.Written(shape, *written);
    else [self forgetShapes];
}

// A stroke as drawn (drawn into the idle tiles at once). One that is a line by itself is kept for a held stroke after
// it: a shaft drawn freely and then its head held make an arrow. Anything else: the next stroke starts afresh.
- (void)writeFreehand:(xournal::StrokeInk const &)ink {
    NSInteger page = _page.page;
    if (page != _shapesPage) [self forgetShapes];
    auto written = [_host.document addStroke:ink toPage:page];
    std::optional<xournal::RecognizedShape> line;
    if (written && _holdShapes) {
        std::vector<xournal::Point> points;
        points.reserve(ink.samples.size());
        for (auto const &s : ink.samples) points.push_back(s.position);
        line = xournal::RecognizeShape(points);
    }
    if (!line || line->kind != xournal::RecognizedKind::Line) {
        [self forgetShapes];
        return;
    }
    _shapesPage = page;
    _shapes.Written({std::move(*line), {}}, *written);
}

// A straightened line: written as it is, and kept for the next held stroke - a shaft and then its head held make an
// arrow, as with "Formen erkennen".
- (void)writeLine:(xournal::StrokeInk const &)ink {
    NSInteger page = _page.page;
    if (page != _shapesPage) [self forgetShapes];
    auto written = [_host.document addStroke:ink toPage:page];
    if (!written || ink.samples.size() != 2 || !_holdShapes) {
        [self forgetShapes];
        return;
    }
    _shapesPage = page;
    xournal::JoinedShape line{{xournal::RecognizedKind::Line, {ink.samples.front().position, ink.samples.back().position}}, {}};
    _shapes.Written(line, *written);
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    if (!cancelled) {
        BOOL straightened = _canvas.straightened;
        xournal::StrokeInk ink = [_canvas finish:touch event:event];
        if (!straightened && !_heldShape && !_recognize) [self snapFreehand:ink];   // a shape is drawn clean by itself
        XSInterval measured = XSIntervalBegin(XSMetricCommit);
        id<XSEditorHost> host = _host;
        if (_heldShape) [self writeHeldShape:ink];
        else if (straightened) [self writeLine:ink];
        else if (_recognize) [self recognize:ink];
        else [self writeFreehand:ink];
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

// A clean shape as the shape tools write theirs: one stroke without pressure, as wide as average handwriting.
- (xournal::StrokeInk)inkOf:(xournal::RecognizedShape const &)recognized like:(xournal::StrokeInk const &)ink {
    xournal::StrokeInk shape;
    for (auto const &p : recognized.points) shape.samples.push_back({p, 0.5f});
    shape.look = ink.look;
    shape.look.size = xournal::InkWidth::EvenWidth([_host.settings sizeFor:_host.settings.tool]);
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
