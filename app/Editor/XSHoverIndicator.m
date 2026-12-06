#import "XSHoverIndicator.h"

@implementation XSHoverIndicator {
    __weak UIView *_view;
    CAShapeLayer *_ring;
}

- (instancetype)initWithView:(UIView *)view {
    if ((self = [super init])) _view = view;
    return self;
}

- (void)showAt:(CGPoint)point diameter:(CGFloat)diameter color:(UIColor *)color {
    UIView *view = _view;
    if (!view) return;
    if (!_ring) {
        _ring = [CAShapeLayer layer];
        _ring.lineWidth = 1;
        _ring.actions = @{@"position": [NSNull null], @"path": [NSNull null], @"strokeColor": [NSNull null],
                          @"fillColor": [NSNull null], @"hidden": [NSNull null]};
        _ring.contentsScale = view.traitCollection.displayScale;
        [view.layer addSublayer:_ring];
    }
    CGFloat d = MAX(4, diameter);
    _ring.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-d / 2, -d / 2, d, d)].CGPath;
    UIColor *resolved = [color resolvedColorWithTraitCollection:view.traitCollection];
    _ring.strokeColor = [resolved colorWithAlphaComponent:0.8].CGColor;
    _ring.fillColor = [resolved colorWithAlphaComponent:0.15].CGColor;
    _ring.position = point;
    _ring.hidden = NO;
}

- (void)hide { _ring.hidden = YES; }

@end
