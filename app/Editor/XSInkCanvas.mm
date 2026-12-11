#import "XSInkCanvas.h"

#import "XSMetrics.h"

#import <QuartzCore/QuartzCore.h>

#include "xournal/model/PencilTip.h"

#include <vector>

using namespace xournal;

namespace {
    struct Tilt {   // a Pencil sample's altitude (radians) and azimuth (page direction)
        double altitude = M_PI_2;
        xournal::Point azimuth;
    };
}

@implementation XSInkCanvas {
    std::vector<InkSample> _samples;   // page units
    std::vector<InkSample> _predicted;
    std::vector<Tilt> _tilt, _predictedTilt;   // the pencil's, one per sample
    bool _pressure;                    // some sample had force
    float _lastPressure;               // the last force's pressure: a sample without force (the Pencil's first one,
                                       // an estimated one) continues it rather than jumping to the middle
    NSTimeInterval _newest;            // the newest real sample's time (touch timestamps: CACurrentMediaTime's clock)
    xournal::Point _lineStart;         // a straightened line's start as drawn (snapping moves the shown one)
    std::vector<InkSample> _drawn;     // a shaped stroke as it was drawn (_samples show the shape)
    std::vector<Tilt> _drawnTilt;
    bool _drawnPressure;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.opaque = NO;
        self.backgroundColor = UIColor.clearColor;
        self.userInteractionEnabled = NO;
        self.clearsContextBeforeDrawing = YES;
    }
    return self;
}

- (InkSample)sampleOf:(UITouch *)t {
    CGPoint p = [t preciseLocationInView:self];
    if (_constrain) p = _constrain(p);
    float pressure = _pressure ? _lastPressure : 0.5f;
    // a highlighter has one width, as Xournal++'s; "Druck: Aus" too (a ballpoint)
    if (!_look.highlighter && _pressureSensitivity > 0 && t.type == UITouchTypePencil && t.maximumPossibleForce > 0 && t.force > 0) {
        double sensed = InkWidth::Sensitive(InkWidth::PressureOfForce(t.force), _pressureSensitivity);
        pressure = (float)(_pressure ? InkWidth::Smoothed(_lastPressure, sensed) : sensed);   // no blob from a spike
        if (!_pressure) {   // the samples before the first with force get its pressure: no thick or thin start
            for (auto &s : _samples) s.pressure = pressure;
        }
        _pressure = true;
        _lastPressure = pressure;
    }
    return {{p.x * _unitsPerPoint, p.y * _unitsPerPoint}, pressure};
}

- (Tilt)tiltOf:(UITouch *)t {
    if (t.type != UITouchTypePencil) return {};
    CGVector v = [t azimuthUnitVectorInView:self];
    return {t.altitudeAngle, {v.dx, v.dy}};
}

// The pencil's samples as the core takes them (pressure only when the stroke has it, as the pen decides).
- (std::vector<PencilSample>)pencilSamples:(std::vector<InkSample> const &)s tilt:(std::vector<Tilt> const &)tilt {
    std::vector<PencilSample> out;
    out.reserve(s.size());
    for (size_t i = 0; i < s.size(); i++) {
        Tilt t = i < tilt.size() ? tilt[i] : Tilt{};
        out.push_back({s[i].position, _pressure ? std::optional<double>(s[i].pressure) : std::nullopt, t.altitude, t.azimuth});
    }
    return out;
}

// The drawn width of segment i (Windows ink's rule, shared: InkWidth), in page units.
- (double)widthAt:(size_t)i of:(std::vector<InkSample> const &)s {
    double size = _look.size;
    if (!_pressure) return _look.highlighter ? size : InkWidth::EvenWidth(size);   // a highlighter has one width
    return size / InkWidth::FullPressureFactor * InkWidth::Factor(s[i].pressure);
}

- (CGRect)boundsFrom:(size_t)from of:(std::vector<InkSample> const &)s {
    CGRect r = CGRectNull;
    for (size_t i = from; i < s.size(); i++) {
        CGPoint p = CGPointMake(s[i].position.x / _unitsPerPoint, s[i].position.y / _unitsPerPoint);
        r = CGRectUnion(r, CGRectMake(p.x, p.y, 0, 0));
    }
    CGFloat m = _look.size / _unitsPerPoint * (_pencil ? PencilTip::MaxElongation : 1.75) / 2 + 2;
    return CGRectInset(r, -m, -m);
}

- (void)invalidate:(CGRect)r {
    if (CGRectIsNull(r)) return;
    [self setNeedsDisplayInRect:r];
}

- (void)begin:(UITouch *)touch event:(UIEvent *)event {
    _samples.clear();
    _predicted.clear();
    _tilt.clear();
    _predictedTilt.clear();
    _pressure = false;
    _straightened = NO;
    _shaped = NO;
    _drawn.clear();
    _drawnTilt.clear();
    _newest = touch.timestamp;
    _samples.push_back([self sampleOf:touch]);
    if (_pencil) _tilt.push_back([self tiltOf:touch]);
    [self invalidate:[self boundsFrom:0 of:_samples]];
}

- (void)move:(UITouch *)touch event:(UIEvent *)event {
    NSArray<UITouch *> *coalesced = [event coalescedTouchesForTouch:touch] ?: @[touch];
    _newest = coalesced.lastObject.timestamp;
    if (_shaped) return;   // the shape stays as recognized
    if (_straightened) {   // a line: its end follows the Pencil
        CGRect dirty = [self boundsFrom:0 of:_samples];
        _samples.back() = [self sampleOf:coalesced.lastObject];
        _samples.back().pressure = 0.5f;
        _pressure = false;
        [self snapLineEnds];
        [self invalidate:CGRectUnion(dirty, [self boundsFrom:0 of:_samples])];
        return;
    }
    CGRect dirty = [self boundsFrom:0 of:_predicted];   // the old prediction goes
    size_t from = _samples.empty() ? 0 : _samples.size() - 1;
    for (UITouch *t in coalesced) {
        _samples.push_back([self sampleOf:t]);
        if (_pencil) _tilt.push_back([self tiltOf:t]);
    }
    _predicted.clear();
    _predictedTilt.clear();
    if (!_samples.empty()) _predicted.push_back(_samples.back());
    if (_pencil && !_tilt.empty()) _predictedTilt.push_back(_tilt.back());
    for (UITouch *t in [event predictedTouchesForTouch:touch]) {
        _predicted.push_back([self sampleOf:t]);
        if (_pencil) _predictedTilt.push_back([self tiltOf:t]);
    }
    if (_predicted.size() < 2) _predicted.clear(), _predictedTilt.clear();
    dirty = CGRectUnion(dirty, [self boundsFrom:from of:_samples]);
    dirty = CGRectUnion(dirty, [self boundsFrom:0 of:_predicted]);
    [self invalidate:dirty];
}

- (BOOL)straighten {
    if (_straightened || _samples.size() < 2) return _straightened;
    InkSample first = _samples.front(), last = _samples.back();
    double dx = (last.position.x - first.position.x) / _unitsPerPoint, dy = (last.position.y - first.position.y) / _unitsPerPoint;
    if (dx * dx + dy * dy < 12 * 12) return NO;   // a dot or a tick, not a line
    CGRect dirty = CGRectUnion([self boundsFrom:0 of:_samples], [self boundsFrom:0 of:_predicted]);
    first.pressure = last.pressure = 0.5f;
    _lineStart = first.position;
    _samples = {first, last};
    [self snapLineEnds];
    dirty = CGRectUnion(dirty, [self boundsFrom:0 of:_samples]);
    _predicted.clear();
    _tilt.clear();
    _predictedTilt.clear();
    _pressure = false;
    _straightened = YES;
    [self invalidate:dirty];
    return YES;
}

- (std::vector<xournal::Point>)points {
    std::vector<xournal::Point> out;
    out.reserve(_samples.size());
    for (auto const &s : _samples) out.push_back(s.position);
    return out;
}

- (void)shapeAs:(std::vector<xournal::Point> const &)points {
    if (_shaped || _straightened || points.size() < 2) return;
    CGRect dirty = CGRectUnion([self boundsFrom:0 of:_samples], [self boundsFrom:0 of:_predicted]);
    _drawn = _samples;
    _drawnTilt = _tilt;
    _drawnPressure = _pressure;
    _samples.clear();
    for (auto const &p : points) _samples.push_back({p, 0.5f});
    _predicted.clear();
    _tilt.clear();
    _predictedTilt.clear();
    _pressure = false;
    _shaped = YES;
    [self invalidate:CGRectUnion(dirty, [self boundsFrom:0 of:_samples])];
}

// The straightened line from its start as drawn to the Pencil's end, both snapped.
- (void)snapLineEnds {
    if (!_snapLine || _samples.size() != 2) return;
    xournal::Point start = _lineStart, end = _samples.back().position;
    _snapLine(start, end);
    _samples.front().position = start;
    _samples.back().position = end;
}

- (StrokeInk)finish:(UITouch *)touch event:(UIEvent *)event {
    if (_shaped) {   // as drawn (the caller writes the shape over it); the canvas goes on showing the shape
        std::vector<InkSample> shown = std::move(_samples);
        _samples = _drawn;
        _tilt = _drawnTilt;
        _pressure = _drawnPressure;
        StrokeInk ink = _pencil ? PencilTip::Ink([self pencilSamples:_samples tilt:_tilt], _look.size, _look.color) : [self inkOfSamples];
        _samples = std::move(shown);
        _tilt.clear();
        _pressure = false;
        return ink;
    }
    if (_straightened) {
        NSArray<UITouch *> *coalesced = [event coalescedTouchesForTouch:touch];
        if (coalesced.count) _samples.back() = [self sampleOf:coalesced.lastObject];
        _samples.back().pressure = 0.5f;
        _pressure = false;
        [self snapLineEnds];
    } else {
        for (UITouch *t in [event coalescedTouchesForTouch:touch] ?: @[]) {
            _samples.push_back([self sampleOf:t]);
            if (_pencil) _tilt.push_back([self tiltOf:t]);
        }
        if (_pencil) return PencilTip::Ink([self pencilSamples:_samples tilt:_tilt], _look.size, _look.color);
    }
    return [self inkOfSamples];
}

- (void)showPoints:(std::vector<xournal::Point> const &)points {
    if (points.size() != _samples.size()) return;
    CGRect dirty = CGRectUnion([self boundsFrom:0 of:_samples], [self boundsFrom:0 of:_predicted]);
    for (size_t i = 0; i < points.size(); i++) _samples[i].position = points[i];
    _predicted.clear();
    _predictedTilt.clear();
    [self invalidate:CGRectUnion(dirty, [self boundsFrom:0 of:_samples])];
}

- (StrokeInk)inkOfSamples {
    StrokeInk ink;
    ink.samples = _samples;
    ink.look = _look;
    ink.look.ignorePressure = !_pressure;
    if (!_pressure) {
        for (auto &s : ink.samples) s.pressure = 0.5f;
        if (!_look.highlighter) ink.look.size = InkWidth::EvenWidth(_look.size);
    } else {
        ink.look.size = _look.size / InkWidth::FullPressureFactor; // the tool's width is the width at full pressure
    }
    return ink;
}

- (void)cancel {
    CGRect all = CGRectUnion([self boundsFrom:0 of:_samples], [self boundsFrom:0 of:_predicted]);
    _samples.clear();
    _predicted.clear();
    [self invalidate:all];
}

- (void)drawSamples:(std::vector<InkSample> const &)s tilt:(std::vector<Tilt> const &)tilt in:(CGContextRef)ctx {
    if (s.empty()) return;
    CGFloat k = 1 / _unitsPerPoint;
    if (_pencil && !_straightened && !_shaped) {   // each segment as wide as the tilted lead reaches across it
        std::vector<double> widths = PencilTip::SegmentWidths([self pencilSamples:s tilt:tilt], _look.size);
        if (s.size() == 1) {
            double w = widths[0] * k;
            CGContextFillEllipseInRect(ctx, CGRectMake(s[0].position.x * k - w / 2, s[0].position.y * k - w / 2, w, w));
            return;
        }
        for (size_t i = 0; i + 1 < s.size(); i++) {
            CGContextSetLineWidth(ctx, widths[i] * k);
            CGContextMoveToPoint(ctx, s[i].position.x * k, s[i].position.y * k);
            CGContextAddLineToPoint(ctx, s[i + 1].position.x * k, s[i + 1].position.y * k);
            CGContextStrokePath(ctx);
        }
        return;
    }
    if (s.size() == 1) {
        double w = [self widthAt:0 of:s] * k;
        CGContextFillEllipseInRect(ctx, CGRectMake(s[0].position.x * k - w / 2, s[0].position.y * k - w / 2, w, w));
        return;
    }
    if (!_pressure) {
        CGContextSetLineWidth(ctx, [self widthAt:0 of:s] * k);
        CGContextMoveToPoint(ctx, s[0].position.x * k, s[0].position.y * k);
        for (size_t i = 1; i < s.size(); i++) CGContextAddLineToPoint(ctx, s[i].position.x * k, s[i].position.y * k);
        CGContextStrokePath(ctx);
        return;
    }
    for (size_t i = 0; i + 1 < s.size(); i++) {   // one width per segment, as the stroke will be written
        CGContextSetLineWidth(ctx, [self widthAt:i of:s] * k);
        CGContextMoveToPoint(ctx, s[i].position.x * k, s[i].position.y * k);
        CGContextAddLineToPoint(ctx, s[i + 1].position.x * k, s[i + 1].position.y * k);
        CGContextStrokePath(ctx);
    }
}

- (void)drawRect:(CGRect)rect {
    XSInterval measured = XSIntervalBegin(XSMetricStrokeDraw);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    Color c = _look.color;
    CGFloat alpha = _look.highlighter ? 0x7f / 255.0 : 1;
    UIColor *color = [UIColor colorWithRed:c.r / 255.0 green:c.g / 255.0 blue:c.b / 255.0 alpha:alpha];
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    if (_look.highlighter) CGContextBeginTransparencyLayer(ctx, nullptr); // one even tint, no darker joints
    [self drawSamples:_samples tilt:_tilt in:ctx];
    [self drawSamples:_predicted tilt:_predictedTilt in:ctx];
    if (_look.highlighter) CGContextEndTransparencyLayer(ctx);
    XSIntervalEnd(measured);
    if (_newest > 0) XSMetricsRecord(XSMetricStrokeLatency, XSMillis(_newest, CACurrentMediaTime()));
}

@end
