#import "XSSelectionChrome.h"

@implementation XSSelectionChrome {
    CAShapeLayer *_frame;
    NSArray<CALayer *> *_handles;
    UIView *_bar;
}

+ (CGFloat)handleSize { return 14; }
+ (CGFloat)margin { return 6; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        _frame = [CAShapeLayer layer];
        _frame.fillColor = nil;
        _frame.strokeColor = UIColor.tintColor.CGColor;
        _frame.lineWidth = 1.5;
        _frame.lineDashPattern = @[@6, @4];
        _frame.actions = @{@"path": [NSNull null]};
        [self.layer addSublayer:_frame];
        NSMutableArray *handles = [NSMutableArray new];
        for (int i = 0; i < 4; i++) {
            CALayer *h = [CALayer layer];
            h.backgroundColor = UIColor.whiteColor.CGColor;
            h.borderColor = UIColor.tintColor.CGColor;
            h.borderWidth = 2;
            h.cornerRadius = XSSelectionChrome.handleSize / 2;
            h.actions = @{@"position": [NSNull null], @"bounds": [NSNull null]};
            [self.layer addSublayer:h];
            [handles addObject:h];
        }
        _handles = handles;
        _bar = [self makeBar];
        [self addSubview:_bar];
    }
    return self;
}

- (UIView *)makeBar {
    UIVisualEffectView *bar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    bar.layer.cornerRadius = 12;
    bar.clipsToBounds = YES;
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 2;
    NSArray *items = @[@[@"scissors", @"Ausschneiden"], @[@"doc.on.doc", @"Kopieren"],
                       @[@"plus.square.on.square", @"Duplizieren"], @[@"trash", @"Löschen"]];
    for (NSUInteger i = 0; i < items.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setImage:[UIImage systemImageNamed:items[i][0]] forState:UIControlStateNormal];
        b.accessibilityLabel = items[i][1];
        b.tag = (NSInteger)i;
        if (i == XSSelectionDelete) b.tintColor = UIColor.systemRedColor;
        [b addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        [b.widthAnchor constraintEqualToConstant:44].active = YES;
        [b.heightAnchor constraintEqualToConstant:40].active = YES;
        [stack addArrangedSubview:b];
    }
    stack.frame = CGRectMake(4, 0, 4 * 44 + 3 * 2, 40);
    bar.frame = CGRectMake(0, 0, CGRectGetMaxX(stack.frame) + 4, 40);
    [bar.contentView addSubview:stack];
    return bar;
}

- (void)tapped:(UIButton *)b {
    if (self.command) self.command((XSSelectionCommand)b.tag);
}

- (void)showAround:(CGRect)rect barVisible:(BOOL)bar {
    CGFloat m = XSSelectionChrome.margin, s = XSSelectionChrome.handleSize;
    CGRect f = CGRectInset(rect, -m, -m);
    _frame.path = [UIBezierPath bezierPathWithRect:f].CGPath;
    CGPoint corners[4] = {{CGRectGetMinX(f), CGRectGetMinY(f)}, {CGRectGetMaxX(f), CGRectGetMinY(f)},
                          {CGRectGetMaxX(f), CGRectGetMaxY(f)}, {CGRectGetMinX(f), CGRectGetMaxY(f)}};
    for (int i = 0; i < 4; i++) {
        _handles[(NSUInteger)i].bounds = CGRectMake(0, 0, s, s);
        _handles[(NSUInteger)i].position = corners[i];
    }
    _bar.hidden = !bar;
    if (!bar) return;
    // above the frame, centered; below it when there is no room above; always inside the view
    CGSize size = _bar.bounds.size;
    CGFloat y = CGRectGetMinY(f) - s - size.height;
    if (y < self.safeAreaInsets.top + 4) y = CGRectGetMaxY(f) + s;
    CGFloat x = CGRectGetMidX(f) - size.width / 2;
    x = MAX(8, MIN(x, self.bounds.size.width - size.width - 8));
    y = MAX(self.safeAreaInsets.top + 4, MIN(y, self.bounds.size.height - size.height - 8));
    _bar.frame = CGRectMake(x, y, size.width, size.height);
}

// Only the bar takes touches.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}

@end
