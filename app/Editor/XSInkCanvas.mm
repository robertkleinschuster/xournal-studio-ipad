#import "XSInkCanvas.h"

#include <vector>

using namespace xournal;

@implementation XSInkCanvas {
    std::vector<InkSample> _samples;   // page units
    std::vector<InkSample> _predicted;
    bool _pressure;                    // some sample had force
    CGRect _dirty;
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
    float pressure = 0.5f;
    if (!_look.highlighter && t.maximumPossibleForce > 0 && t.force > 0) { // a highlighter has one width, as Xournal++'s
        pressure = (float)MIN(1.0, t.force / t.maximumPossibleForce);
        _pressure = true;
    }
    return {{p.x * _unitsPerPoint, p.y * _unitsPerPoint}, pressure};
}

// The drawn width of segment i (Windows ink's rule, shared: InkWidth), in page units.
- (double)widthAt:(size_t)i of:(std::vector<InkSample> const &)s {
    double size = _look.size;
    if (!_pressure) return size;
    return size / InkWidth::FullPressureFactor * InkWidth::Factor(s[i].pressure);
}

- (CGRect)boundsFrom:(size_t)from of:(std::vector<InkSample> const &)s {
    CGRect r = CGRectNull;
    for (size_t i = from; i < s.size(); i++) {
        CGPoint p = CGPointMake(s[i].position.x / _unitsPerPoint, s[i].position.y / _unitsPerPoint);
        r = CGRectUnion(r, CGRectMake(p.x, p.y, 0, 0));
    }
    CGFloat m = _look.size / _unitsPerPoint * 1.75 / 2 + 2;
    return CGRectInset(r, -m, -m);
}

- (void)invalidate:(CGRect)r {
    if (CGRectIsNull(r)) return;
    [self setNeedsDisplayInRect:r];
}

- (void)begin:(UITouch *)touch event:(UIEvent *)event {
    _samples.clear();
    _predicted.clear();
    _pressure = false;
    _samples.push_back([self sampleOf:touch]);
    [self invalidate:[self boundsFrom:0 of:_samples]];
}

- (void)move:(UITouch *)touch event:(UIEvent *)event {
    CGRect dirty = [self boundsFrom:_predicted.empty() ? 0 : 0 of:_predicted];   // the old prediction goes
    size_t from = _samples.empty() ? 0 : _samples.size() - 1;
    for (UITouch *t in [event coalescedTouchesForTouch:touch] ?: @[touch]) _samples.push_back([self sampleOf:t]);
    _predicted.clear();
    if (!_samples.empty()) _predicted.push_back(_samples.back());
    for (UITouch *t in [event predictedTouchesForTouch:touch]) _predicted.push_back([self sampleOf:t]);
    if (_predicted.size() < 2) _predicted.clear();
    dirty = CGRectUnion(dirty, [self boundsFrom:from of:_samples]);
    dirty = CGRectUnion(dirty, [self boundsFrom:0 of:_predicted]);
    [self invalidate:dirty];
}

- (StrokeInk)finish:(UITouch *)touch event:(UIEvent *)event {
    for (UITouch *t in [event coalescedTouchesForTouch:touch] ?: @[]) _samples.push_back([self sampleOf:t]);
    StrokeInk ink;
    ink.samples = _samples;
    ink.look = _look;
    ink.look.ignorePressure = !_pressure;
    if (!_pressure) {
        for (auto &s : ink.samples) s.pressure = 0.5f;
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

- (void)drawSamples:(std::vector<InkSample> const &)s in:(CGContextRef)ctx {
    if (s.empty()) return;
    CGFloat k = 1 / _unitsPerPoint;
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
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    Color c = _look.color;
    CGFloat alpha = _look.highlighter ? 0x7f / 255.0 : 1;
    UIColor *color = [UIColor colorWithRed:c.r / 255.0 green:c.g / 255.0 blue:c.b / 255.0 alpha:alpha];
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    if (_look.highlighter) CGContextBeginTransparencyLayer(ctx, nullptr); // one even tint, no darker joints
    [self drawSamples:_samples in:ctx];
    [self drawSamples:_predicted in:ctx];
    if (_look.highlighter) CGContextEndTransparencyLayer(ctx);
}

@end
