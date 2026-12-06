#import "XSToast.h"

static const NSTimeInterval kShownFor = 5;

@implementation XSToast

// The view a toast in `view` stays above: named by the view controller whose view it is (a navigation controller asks
// its top one), only while it is shown inside `view`.
+ (nullable UIView *)avoidedIn:(UIView *)view {
    UIResponder *r = view.nextResponder;
    if (![r isKindOfClass:UIViewController.class]) return nil;
    UIViewController *c = (UIViewController *)r;
    if ([c isKindOfClass:UINavigationController.class]) c = ((UINavigationController *)c).topViewController;
    if (![c conformsToProtocol:@protocol(XSToastPlacement)]) return nil;
    UIView *avoided = [(id<XSToastPlacement>)c toastAvoidedView];
    return avoided && !avoided.hidden && avoided.window && [avoided isDescendantOfView:view] ? avoided : nil;
}

+ (void)show:(NSString *)text in:(UIView *)view action:(NSString *)action handler:(void (^)(void))handler {
    for (UIView *v in view.subviews) if (v.tag == 0x7057) [v removeFromSuperview];
    UIVisualEffectView *bar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
    bar.tag = 0x7057;
    bar.layer.cornerRadius = 14;
    bar.clipsToBounds = YES;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *label = [UILabel new];
    label.text = text;
    label.numberOfLines = 0;   // the whole message, also at large text sizes
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    label.adjustsFontForContentSizeCategory = YES;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label]];
    row.spacing = 16;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    if (action && handler) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:action forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        b.titleLabel.adjustsFontForContentSizeCategory = YES;
        [b setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        __weak UIView *weakBar = bar;
        [b addAction:[UIAction actionWithHandler:^(UIAction *a) {
            handler();
            [weakBar removeFromSuperview];
        }] forControlEvents:UIControlEventTouchUpInside];
        [row addArrangedSubview:b];
    }
    [bar.contentView addSubview:row];
    [view addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:bar.contentView.topAnchor constant:12],
        [row.bottomAnchor constraintEqualToAnchor:bar.contentView.bottomAnchor constant:-12],
        [row.leadingAnchor constraintEqualToAnchor:bar.contentView.leadingAnchor constant:18],
        [row.trailingAnchor constraintEqualToAnchor:bar.contentView.trailingAnchor constant:-18],
        [bar.centerXAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.centerXAnchor],
        [bar.bottomAnchor constraintLessThanOrEqualToAnchor:view.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [bar.widthAnchor constraintLessThanOrEqualToAnchor:view.safeAreaLayoutGuide.widthAnchor constant:-32],
    ]];
    // as low as it may be: at the bottom, or right above what it must not cover
    NSLayoutConstraint *low = [bar.bottomAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.bottomAnchor constant:-16];
    low.priority = UILayoutPriorityDefaultHigh;
    low.active = YES;
    UIView *avoided = [self avoidedIn:view];
    if (avoided) [bar.bottomAnchor constraintLessThanOrEqualToAnchor:avoided.topAnchor constant:-8].active = YES;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
    __weak UIView *weakBar = bar;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kShownFor * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.25 animations:^{ weakBar.alpha = 0; } completion:^(BOOL f) { [weakBar removeFromSuperview]; }];
    });
}

@end
