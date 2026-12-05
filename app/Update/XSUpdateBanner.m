#import "XSUpdateBanner.h"

#import "XSUpdateCheck.h"

@implementation XSUpdateBanner {
    UILabel *_title, *_notes;
    __weak UIScrollView *_scroll;
    XSUpdate *_update;
    BOOL _dismissed;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.secondarySystemBackgroundColor;
        self.layer.cornerRadius = 14;
        self.hidden = YES;
        _title = [UILabel new];
        _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        _notes = [UILabel new];
        _notes.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        _notes.textColor = UIColor.secondaryLabelColor;
        _notes.numberOfLines = 3;
        UIButton *install = [UIButton buttonWithConfiguration:[UIButtonConfiguration filledButtonConfiguration] primaryAction:
            [UIAction actionWithTitle:@"Installieren" image:nil identifier:nil handler:^(UIAction *a) {
                if (self->_update) [UIApplication.sharedApplication openURL:self->_update.install options:@{} completionHandler:nil];
            }]];
        UIButton *later = [UIButton buttonWithConfiguration:[UIButtonConfiguration plainButtonConfiguration] primaryAction:
            [UIAction actionWithTitle:@"Später" image:nil identifier:nil handler:^(UIAction *a) {
                self->_dismissed = YES;
                [self setShown:NO];
            }]];
        UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[_title, _notes]];
        text.axis = UILayoutConstraintAxisVertical;
        text.spacing = 2;
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[text, later, install]];
        row.spacing = 8;
        row.alignment = UIStackViewAlignmentCenter;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [text setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.topAnchor constraintEqualToAnchor:self.topAnchor constant:12],
            [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12],
            [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16],
            [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
        ]];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(available:) name:XSUpdateAvailable object:nil];
    }
    return self;
}

- (void)attachTo:(UIView *)view below:(NSLayoutYAxisAnchor *)top scrollView:(UIScrollView *)scrollView {
    _scroll = scrollView;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:self];
    [NSLayoutConstraint activateConstraints:@[
        [self.topAnchor constraintEqualToAnchor:top constant:8],
        [self.leadingAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [self.trailingAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.trailingAnchor constant:-20],
    ]];
    if (XSUpdateCheck.available) [self show:XSUpdateCheck.available];
}

- (void)available:(NSNotification *)n { [self show:n.object]; }

- (void)show:(XSUpdate *)u {
    if (_dismissed) return;
    _update = u;
    _title.text = [NSString stringWithFormat:@"Neue Version %@ (%@)", u.version, u.build];
    _notes.text = u.notes;
    _notes.hidden = !u.notes.length;
    [self setShown:YES];
}

- (void)setShown:(BOOL)shown {
    self.hidden = !shown;
    [self.superview layoutIfNeeded];
    UIEdgeInsets inset = _scroll.contentInset;
    inset.top = shown ? self.bounds.size.height + 16 : 0;
    _scroll.contentInset = inset;
}

@end
