#import "XSProtractor.h"

static const CGFloat kRimReach = 12;   // screen points from the rim where a stroke follows it

@implementation XSProtractor {
    __weak id<XSRulerPencilTarget> _target;
    CGFloat _diameter;         // millimetres of the page (40..300)
    CGFloat _angle, _turnStart;
    UILabel *_label;
}

- (instancetype)initWithTarget:(id<XSRulerPencilTarget>)target {
    if ((self = [super initWithFrame:CGRectZero])) {
        _target = target;
        _diameter = 120;
        _pointsPerMillimetre = 72 / 25.4;
        self.opaque = NO;
        self.backgroundColor = UIColor.clearColor;
        self.contentMode = UIViewContentModeRedraw;
        self.multipleTouchEnabled = YES;
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = @"Winkelmesser";
        self.accessibilityHint = @"Mit einem Finger verschieben, mit zwei Fingern vergrößern und drehen";

        UIPanGestureRecognizer *move = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moved:)];
        move.maximumNumberOfTouches = 2;
        UIRotationGestureRecognizer *turn = [[UIRotationGestureRecognizer alloc] initWithTarget:self action:@selector(turned:)];
        UIPinchGestureRecognizer *resize = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(resized:)];
        for (UIGestureRecognizer *g in @[move, turn, resize]) {
            g.allowedTouchTypes = @[@(UITouchTypeDirect)];
            g.delegate = (id<UIGestureRecognizerDelegate>)self;
            [self addGestureRecognizer:g];
        }
        _label = [UILabel new];
        _label.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
        _label.textColor = UIColor.labelColor;
        _label.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_label];
        [self updateSize];
        [self showAngle];
    }
    return self;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return other.view == self;
}

- (void)setPointsPerMillimetre:(CGFloat)v {
    if (fabs(v - _pointsPerMillimetre) < 0.001) return;
    _pointsPerMillimetre = v;
    [self updateSize];
}

- (void)updateSize {
    CGFloat size = _diameter * MAX(0.01, _pointsPerMillimetre);
    self.bounds = CGRectMake(0, 0, size, size);
    _label.frame = CGRectMake(size / 2 - 40, size / 2 + 10, 80, 26);
    [self setNeedsDisplay];
}

// The transparent corners leave the pages available to fingers and the Pencil.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGFloat r = CGRectGetWidth(self.bounds) / 2;
    return hypot(point.x - r, point.y - r) <= r;
}

#pragma mark - Drawing

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat mid = CGRectGetWidth(self.bounds) / 2, r = mid - 0.5;
    UIBezierPath *rim = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(self.bounds, 0.5, 0.5)];
    [[UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:0.72] setFill];
    [rim fill];
    [[UIColor.separatorColor colorWithAlphaComponent:0.9] setStroke];
    rim.lineWidth = 1;
    [rim stroke];
    [UIColor.labelColor setStroke];
    CGContextSetLineWidth(ctx, 1 / self.traitCollection.displayScale * 1.5);
    NSDictionary *font = @{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular],
                           NSForegroundColorAttributeName: UIColor.secondaryLabelColor};
    for (NSInteger degrees = 0; degrees < 360; degrees += 5) {
        CGFloat a = -degrees * M_PI / 180, dx = cos(a), dy = sin(a);
        CGFloat len = degrees % 30 == 0 ? 16 : degrees % 10 == 0 ? 11 : 6;
        CGContextMoveToPoint(ctx, mid + r * dx, mid + r * dy);
        CGContextAddLineToPoint(ctx, mid + (r - len) * dx, mid + (r - len) * dy);
        if (degrees % 30 == 0) {
            NSString *n = [NSString stringWithFormat:@"%ld°", (long)degrees];
            CGSize s = [n sizeWithAttributes:font];
            CGFloat labelRadius = MAX(0, r - 28);
            [n drawAtPoint:CGPointMake(mid + labelRadius * dx - s.width / 2,
                                      mid + labelRadius * dy - s.height / 2) withAttributes:font];
        }
    }
    CGContextMoveToPoint(ctx, mid - 5, mid); CGContextAddLineToPoint(ctx, mid + 5, mid);
    CGContextMoveToPoint(ctx, mid, mid - 5); CGContextAddLineToPoint(ctx, mid, mid + 5);
    CGContextStrokePath(ctx);
}

#pragma mark - Moving, resizing and turning

- (void)showAngle {
    double degrees = fmod(fmod(-_angle * 180 / M_PI, 360) + 360, 360);
    _label.text = [NSString stringWithFormat:@"%.0f°", degrees];
    self.accessibilityValue = _label.text;
}

- (void)moved:(UIPanGestureRecognizer *)g {
    CGPoint d = [g translationInView:self.superview];
    self.center = CGPointMake(self.center.x + d.x, self.center.y + d.y);
    [g setTranslation:CGPointZero inView:self.superview];
}

- (void)resized:(UIPinchGestureRecognizer *)g {
    _diameter = MIN(300, MAX(40, _diameter * g.scale));
    g.scale = 1;
    [self updateSize];
}

- (void)turned:(UIRotationGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) _turnStart = _angle;
    CGFloat a = _turnStart + g.rotation;
    CGFloat step = M_PI / 12, nearest = round(a / step) * step;
    if (fabs(a - nearest) < 3 * M_PI / 180) {
        if (_angle != nearest) [[UISelectionFeedbackGenerator new] selectionChanged];
        a = nearest;
    }
    _angle = a;
    self.transform = CGAffineTransformMakeRotation(_angle);
    [self showAngle];
}

#pragma mark - The Pencil writes through

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [_target touchBegan:t event:event];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [_target touchMoved:t event:event];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [_target touchEnded:t event:event cancelled:NO];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [_target touchEnded:t event:event cancelled:YES];
}

#pragma mark - Rim

- (BOOL)rimNear:(CGPoint)point inView:(UIView *)view center:(CGPoint *)center radius:(CGFloat *)radius {
    if (self.hidden || !self.superview) return NO;
    CGFloat mid = CGRectGetWidth(self.bounds) / 2;
    CGPoint c = CGPointMake(mid, mid);
    CGPoint screenCenter = [self convertPoint:c toView:self.superview];
    CGPoint screenPoint = [view convertPoint:point toView:self.superview];
    CGFloat r = mid - 0.5;
    if (fabs(hypot(screenPoint.x - screenCenter.x, screenPoint.y - screenCenter.y) - r) > kRimReach) return NO;
    *center = [self convertPoint:c toView:view];
    CGPoint edge = [self convertPoint:CGPointMake(mid + r, mid) toView:view];
    *radius = hypot(edge.x - center->x, edge.y - center->y);
    return YES;
}

@end
