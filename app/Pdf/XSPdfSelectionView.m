#import "XSPdfSelectionView.h"

#import "XSPdfBackground.h"

@implementation XSPdfSelectionView {
    CGFloat _unit;
}

- (instancetype)initWithUnit:(CGFloat)unit {
    if ((self = [super initWithFrame:CGRectZero])) {
        _unit = unit;
        self.userInteractionEnabled = NO;
        self.opaque = NO;
        self.backgroundColor = UIColor.clearColor;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)setText:(XSPdfText *)text {
    _text = text;
    [self setNeedsDisplay];
}

- (CGRect)scaled:(NSValue *)v {
    CGRect r = v.CGRectValue;
    return CGRectMake(r.origin.x * _unit, r.origin.y * _unit, r.size.width * _unit, r.size.height * _unit);
}

- (CGRect)selectionBounds {
    CGRect all = CGRectNull;
    for (NSValue *v in _text.rects) all = CGRectUnion(all, [self scaled:v]);
    return all;
}

- (void)drawRect:(CGRect)rect {
    [[self.tintColor colorWithAlphaComponent:0.28] setFill];
    for (NSValue *v in _text.rects) UIRectFillUsingBlendMode(CGRectInset([self scaled:v], -1, -1), kCGBlendModeMultiply);
}

@end
