#import "XSRuler.h"

static const CGFloat kLength = 2400;       // longer than any screen's diagonal
static const CGFloat kWidth = 64;
static const CGFloat kSnapDegrees = 3;
static const CGFloat kEdgeReach = 22;      // screen points from an edge where a stroke snaps to it

@implementation XSRuler {
    __weak id<XSRulerPencilTarget> _target;
    CGFloat _angle;            // radians
    CGFloat _turnStart;
    UILabel *_label;
}

- (instancetype)initWithTarget:(id<XSRulerPencilTarget>)target {
    if ((self = [super initWithFrame:CGRectMake(0, 0, kLength, kWidth)])) {
        _target = target;
        _pointsPerMillimetre = 72 / 25.4;
        self.opaque = NO;
        self.backgroundColor = UIColor.clearColor;
        self.contentMode = UIViewContentModeRedraw;
        self.multipleTouchEnabled = YES;
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = @"Lineal";
        self.accessibilityHint = @"Mit einem Finger verschieben, mit zwei Fingern drehen";

        UIPanGestureRecognizer *move = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moved:)];
        move.allowedTouchTypes = @[@(UITouchTypeDirect)];
        move.maximumNumberOfTouches = 2;
        UIRotationGestureRecognizer *turn = [[UIRotationGestureRecognizer alloc] initWithTarget:self action:@selector(turned:)];
        turn.allowedTouchTypes = @[@(UITouchTypeDirect)];
        move.delegate = (id<UIGestureRecognizerDelegate>)self;
        turn.delegate = (id<UIGestureRecognizerDelegate>)self;
        [self addGestureRecognizer:move];
        [self addGestureRecognizer:turn];

        _label = [UILabel new];
        _label.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
        _label.textColor = UIColor.labelColor;
        _label.textAlignment = NSTextAlignmentCenter;
        _label.frame = CGRectMake(kLength / 2 - 40, kWidth / 2 - 4, 80, 26);
        [self addSubview:_label];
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
    [self setNeedsDisplay];
}

#pragma mark - Drawing

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    UIBezierPath *bar = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 0.5, 0.5) cornerRadius:6];
    [[UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:0.82] setFill];
    [bar fill];
    [[UIColor.separatorColor colorWithAlphaComponent:0.9] setStroke];
    bar.lineWidth = 1;
    [bar stroke];
    // millimetre ticks from the middle outwards, on both long edges (centimetres longer, numbered)
    CGFloat mm = MAX(0.5, _pointsPerMillimetre);
    NSInteger step = mm < 1.5 ? 5 : 1;   // when zoomed out, every half centimetre
    CGFloat mid = kLength / 2;
    [UIColor.labelColor setStroke];
    CGContextSetLineWidth(ctx, 1 / self.traitCollection.displayScale * 1.5);
    NSDictionary *font = @{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular],
                           NSForegroundColorAttributeName: UIColor.secondaryLabelColor};
    NSInteger count = (NSInteger)(mid / mm);
    for (NSInteger i = -count; i <= count; i += step) {
        CGFloat x = mid + i * mm;
        if (!CGRectIntersectsRect(rect, CGRectMake(x - 20, 0, 40, kWidth))) continue;
        CGFloat len = i % 10 == 0 ? 16 : i % 5 == 0 ? 11 : 6;
        CGContextMoveToPoint(ctx, x, 0); CGContextAddLineToPoint(ctx, x, len);
        CGContextMoveToPoint(ctx, x, kWidth); CGContextAddLineToPoint(ctx, x, kWidth - len);
        if (i % 10 == 0 && i != 0) {
            NSString *n = [NSString stringWithFormat:@"%ld", (long)labs(i / 10)];
            CGSize s = [n sizeWithAttributes:font];
            [n drawAtPoint:CGPointMake(x - s.width / 2, 17) withAttributes:font];
        }
    }
    CGContextStrokePath(ctx);
}

#pragma mark - Moving and turning

- (void)showAngle {
    double degrees = fmod(-_angle * 180 / M_PI + 360, 180);
    _label.text = [NSString stringWithFormat:@"%.0f°", degrees];
    self.accessibilityValue = _label.text;
}

- (void)moved:(UIPanGestureRecognizer *)g {
    CGPoint d = [g translationInView:self.superview];
    self.center = CGPointMake(self.center.x + d.x, self.center.y + d.y);
    [g setTranslation:CGPointZero inView:self.superview];
}

- (void)turned:(UIRotationGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) _turnStart = _angle;
    CGFloat a = _turnStart + g.rotation;
    // snapped to every 45° nearby
    CGFloat quarter = M_PI / 4, nearest = round(a / quarter) * quarter;
    if (fabs(a - nearest) < kSnapDegrees * M_PI / 180) {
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

#pragma mark - Edges

- (BOOL)edgeNear:(CGPoint)point inView:(UIView *)view a:(CGPoint *)a b:(CGPoint *)b {
    if (self.hidden || !self.superview) return NO;
    CGPoint p = [view convertPoint:point toView:self];
    if (p.x < 0 || p.x > kLength) return NO;
    CGFloat edgeY;
    if (fabs(p.y) <= kEdgeReach) edgeY = 0;
    else if (fabs(p.y - kWidth) <= kEdgeReach) edgeY = kWidth;
    else return NO;
    *a = [self convertPoint:CGPointMake(0, edgeY) toView:view];
    *b = [self convertPoint:CGPointMake(kLength, edgeY) toView:view];
    return YES;
}

@end
