#import "XSPageCell.h"

@implementation XSPageCell {
    UIView *_paper;
    UIImageView *_image;
    UILabel *_number;
    NSLayoutConstraint *_aspect;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _paper = [UIView new];
        _paper.backgroundColor = UIColor.whiteColor;
        _paper.layer.shadowColor = UIColor.blackColor.CGColor;
        _paper.layer.shadowOpacity = 0.15;
        _paper.layer.shadowRadius = 3;
        _paper.layer.shadowOffset = CGSizeMake(0, 1);
        _paper.layer.borderColor = self.tintColor.CGColor;
        _paper.translatesAutoresizingMaskIntoConstraints = NO;
        _image = [UIImageView new];
        _image.contentMode = UIViewContentModeScaleAspectFit;
        _image.translatesAutoresizingMaskIntoConstraints = NO;
        [_paper addSubview:_image];
        _number = [UILabel new];
        _number.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
        _number.textAlignment = NSTextAlignmentCenter;
        _number.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_paper];
        [self.contentView addSubview:_number];
        UIView *c = self.contentView;
        _aspect = [_paper.heightAnchor constraintEqualToAnchor:_paper.widthAnchor multiplier:1.414];
        NSLayoutConstraint *fitW = [_paper.widthAnchor constraintLessThanOrEqualToAnchor:c.widthAnchor constant:-16];
        NSLayoutConstraint *fillW = [_paper.widthAnchor constraintEqualToAnchor:c.widthAnchor constant:-16];
        fillW.priority = UILayoutPriorityDefaultHigh;
        [NSLayoutConstraint activateConstraints:@[
            _aspect, fitW, fillW,
            [_paper.centerXAnchor constraintEqualToAnchor:c.centerXAnchor],
            [_paper.topAnchor constraintEqualToAnchor:c.topAnchor constant:8],
            [_paper.bottomAnchor constraintLessThanOrEqualToAnchor:_number.topAnchor constant:-6],
            [_image.leadingAnchor constraintEqualToAnchor:_paper.leadingAnchor],
            [_image.trailingAnchor constraintEqualToAnchor:_paper.trailingAnchor],
            [_image.topAnchor constraintEqualToAnchor:_paper.topAnchor],
            [_image.bottomAnchor constraintEqualToAnchor:_paper.bottomAnchor],
            [_number.leadingAnchor constraintEqualToAnchor:c.leadingAnchor],
            [_number.trailingAnchor constraintEqualToAnchor:c.trailingAnchor],
            [_number.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-4],
            [_number.heightAnchor constraintEqualToConstant:16],
        ]];
    }
    return self;
}

- (void)showImage:(UIImage *)image aspect:(CGFloat)heightPerWidth {
    _image.image = image;
    if (fabs(_aspect.multiplier - heightPerWidth) > 0.001) {
        _aspect.active = NO;
        _aspect = [_paper.heightAnchor constraintEqualToAnchor:_paper.widthAnchor multiplier:heightPerWidth];
        _aspect.active = YES;
    }
}

- (void)showNumber:(NSInteger)number current:(BOOL)current {
    _number.text = [NSString stringWithFormat:@"%ld", (long)number];
    _number.textColor = current ? self.tintColor : UIColor.secondaryLabelColor;
    _paper.layer.borderWidth = current ? 2.5 : 0;
    _paper.layer.borderColor = self.tintColor.CGColor;
    self.accessibilityLabel = [NSString stringWithFormat:@"Seite %ld%@", (long)number, current ? @", angezeigt" : @""];
    self.isAccessibilityElement = YES;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _image.image = nil;
}

@end
