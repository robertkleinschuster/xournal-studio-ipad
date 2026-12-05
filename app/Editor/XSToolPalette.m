#import "XSToolPalette.h"

// Xournal++'s pen widths (fine, medium, thick) and its highlighter's; the palette's colors are Xournal++'s defaults.
static const double kPenWidths[3] = {0.85, 1.41, 2.26};
static const double kHighlighterWidths[3] = {5.67, 8.5, 12.0};

@implementation XSToolPalette {
    NSArray<UIButton *> *_toolButtons, *_colorButtons, *_widthButtons;
    NSArray<UIColor *> *_penColors, *_highlighterColors;
    NSInteger _penColor, _highlighterColor, _penWidth, _highlighterWidth;
}

static UIColor *RGB(int v) {
    return [UIColor colorWithRed:((v >> 16) & 0xff) / 255.0 green:((v >> 8) & 0xff) / 255.0 blue:(v & 0xff) / 255.0 alpha:1];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _penColors = @[RGB(0x000000), RGB(0x3333cc), RGB(0xff0000), RGB(0x008000), RGB(0xff8000), RGB(0x808080)];
        _highlighterColors = @[RGB(0xffff00), RGB(0x00ff00), RGB(0x00c0ff), RGB(0xff55ff), RGB(0xff8000), RGB(0xff0000)];
        _penWidth = 1;
        _highlighterWidth = 1;
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
        blur.translatesAutoresizingMaskIntoConstraints = NO;
        blur.layer.cornerRadius = 22;
        blur.clipsToBounds = YES;
        [self addSubview:blur];
        [NSLayoutConstraint activateConstraints:@[
            [blur.topAnchor constraintEqualToAnchor:self.topAnchor], [blur.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [blur.leadingAnchor constraintEqualToAnchor:self.leadingAnchor], [blur.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        ]];
        self.layer.shadowOpacity = 0.15;
        self.layer.shadowRadius = 10;
        self.layer.shadowOffset = CGSizeMake(0, 3);

        UIStackView *stack = [UIStackView new];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 6;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [blur.contentView addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [stack.topAnchor constraintEqualToAnchor:blur.contentView.topAnchor constant:10],
            [stack.bottomAnchor constraintEqualToAnchor:blur.contentView.bottomAnchor constant:-10],
            [stack.centerXAnchor constraintEqualToAnchor:blur.contentView.centerXAnchor],
        ]];

        NSArray *tools = @[@[@"pencil.tip", @"Stift"], @[@"highlighter", @"Textmarker"], @[@"eraser", @"Radierer"]];
        NSMutableArray *buttons = [NSMutableArray new];
        for (NSUInteger i = 0; i < tools.count; i++) {
            UIButton *b = [self symbolButton:tools[i][0] label:tools[i][1] action:@selector(toolTapped:)];
            b.tag = (NSInteger)i;
            [stack addArrangedSubview:b];
            [buttons addObject:b];
        }
        _toolButtons = buttons;
        [stack addArrangedSubview:[self separator]];
        buttons = [NSMutableArray new];
        for (NSUInteger i = 0; i < 6; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.tag = (NSInteger)i;
            b.layer.cornerRadius = 13;
            b.layer.borderColor = UIColor.labelColor.CGColor;
            [b.widthAnchor constraintEqualToConstant:26].active = YES;
            [b.heightAnchor constraintEqualToConstant:26].active = YES;
            [b addTarget:self action:@selector(colorTapped:) forControlEvents:UIControlEventTouchUpInside];
            [stack addArrangedSubview:b];
            [buttons addObject:b];
        }
        _colorButtons = buttons;
        [stack addArrangedSubview:[self separator]];
        buttons = [NSMutableArray new];
        for (NSUInteger i = 0; i < 3; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.tag = (NSInteger)i;
            CGFloat d = 6 + 5 * i;
            UIView *dot = [[UIView alloc] initWithFrame:CGRectMake((34 - d) / 2, (30 - d) / 2, d, d)];
            dot.layer.cornerRadius = d / 2;
            dot.userInteractionEnabled = NO;
            dot.backgroundColor = UIColor.labelColor;
            [b addSubview:dot];
            [b.widthAnchor constraintEqualToConstant:34].active = YES;
            [b.heightAnchor constraintEqualToConstant:30].active = YES;
            b.layer.cornerRadius = 8;
            b.accessibilityLabel = @[@"Fein", @"Mittel", @"Dick"][i];
            [b addTarget:self action:@selector(widthTapped:) forControlEvents:UIControlEventTouchUpInside];
            [stack addArrangedSubview:b];
            [buttons addObject:b];
        }
        _widthButtons = buttons;
        [self refresh];
    }
    return self;
}

- (UIButton *)symbolButton:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:config] forState:UIControlStateNormal];
    b.accessibilityLabel = label;
    b.layer.cornerRadius = 10;
    [b.widthAnchor constraintEqualToConstant:44].active = YES;
    [b.heightAnchor constraintEqualToConstant:40].active = YES;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIView *)separator {
    UIView *v = [UIView new];
    v.backgroundColor = UIColor.separatorColor;
    [v.widthAnchor constraintEqualToConstant:28].active = YES;
    [v.heightAnchor constraintEqualToConstant:1].active = YES;
    return v;
}

- (UIColor *)color {
    return _tool == XSToolHighlighter ? _highlighterColors[(NSUInteger)_highlighterColor] : _penColors[(NSUInteger)_penColor];
}

- (double)width {
    return _tool == XSToolHighlighter ? kHighlighterWidths[_highlighterWidth] : kPenWidths[_penWidth];
}

- (void)refresh {
    for (UIButton *b in _toolButtons) {
        BOOL on = b.tag == _tool;
        b.backgroundColor = on ? [UIColor.tintColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
        b.accessibilityTraits = on ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
    }
    BOOL eraser = _tool == XSToolEraser;
    NSArray *colors = _tool == XSToolHighlighter ? _highlighterColors : _penColors;
    NSInteger color = _tool == XSToolHighlighter ? _highlighterColor : _penColor;
    NSInteger width = _tool == XSToolHighlighter ? _highlighterWidth : _penWidth;
    for (UIButton *b in _colorButtons) {
        b.hidden = eraser;
        b.backgroundColor = colors[(NSUInteger)b.tag];
        b.layer.borderWidth = b.tag == color ? 3 : 0;
    }
    for (UIButton *b in _widthButtons) {
        b.hidden = eraser;
        b.backgroundColor = b.tag == width ? [UIColor.tintColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
    }
}

- (void)toolTapped:(UIButton *)b { _tool = (XSTool)b.tag; [self changed]; }
- (void)colorTapped:(UIButton *)b {
    if (_tool == XSToolHighlighter) _highlighterColor = b.tag; else _penColor = b.tag;
    [self changed];
}
- (void)widthTapped:(UIButton *)b {
    if (_tool == XSToolHighlighter) _highlighterWidth = b.tag; else _penWidth = b.tag;
    [self changed];
}
- (void)changed {
    [self refresh];
    [self.delegate paletteChanged:self];
}

@end
