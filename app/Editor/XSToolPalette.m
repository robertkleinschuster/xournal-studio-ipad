#import "XSToolPalette.h"

// symbol, label, hint (VoiceOver) per tool, in XSTool order
static NSArray<NSArray<NSString *> *> *Tools(void) {
    return @[
        @[@"pencil.tip", @"Stift", @"Nochmal tippen: Optionen"],
        @[@"highlighter", @"Textmarker", @"Nochmal tippen: Optionen"],
        @[@"eraser", @"Radierer", @"Nochmal tippen: genau oder ganze Striche"],
        @[@"lasso", @"Lasso", @"Umkreisen wählt aus; ziehen verschiebt, die Ecken skalieren"],
        @[@"line.diagonal", @"Formen", @"Nochmal tippen: Linie, Pfeil, Rechteck, Ellipse"],
        @[@"textformat", @"Text", @"Auf die Seite tippen und schreiben; nochmal tippen: Schrift"],
    ];
}

static NSString *ShapeSymbol(XSShape shape) {
    return @[@"line.diagonal", @"arrow.up.right", @"rectangle", @"circle"][(NSUInteger)shape];
}

@implementation XSToolPalette {
    NSArray<UIButton *> *_toolButtons, *_colorButtons, *_sizeButtons;
    NSArray<UIView *> *_separators;
}

- (instancetype)initWithSettings:(XSToolSettings *)settings {
    if ((self = [super initWithFrame:CGRectZero])) {
        _settings = settings;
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

        NSMutableArray *buttons = [NSMutableArray new];
        NSArray *tools = Tools();
        for (NSUInteger i = 0; i < tools.count; i++) {
            UIButton *b = [self symbolButton:tools[i][0] label:tools[i][1]];
            b.accessibilityHint = tools[i][2];
            b.tag = (NSInteger)i;
            [stack addArrangedSubview:b];
            [buttons addObject:b];
        }
        _toolButtons = buttons;
        UIView *first = [self separator], *second = [self separator];
        _separators = @[first, second];
        [stack addArrangedSubview:first];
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
        [stack addArrangedSubview:second];
        buttons = [NSMutableArray new];
        for (NSUInteger i = 0; i < (NSUInteger)XSToolSizeSteps; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.tag = (NSInteger)i;
            [b.widthAnchor constraintEqualToConstant:34].active = YES;
            [b.heightAnchor constraintEqualToConstant:30].active = YES;
            b.layer.cornerRadius = 8;
            [b addTarget:self action:@selector(sizeTapped:) forControlEvents:UIControlEventTouchUpInside];
            [stack addArrangedSubview:b];
            [buttons addObject:b];
        }
        _sizeButtons = buttons;
        [self refresh];
    }
    return self;
}

- (UIButton *)symbolButton:(NSString *)symbol label:(NSString *)label {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[self symbol:symbol] forState:UIControlStateNormal];
    b.accessibilityLabel = label;
    b.layer.cornerRadius = 10;
    [b.widthAnchor constraintEqualToConstant:44].active = YES;
    [b.heightAnchor constraintEqualToConstant:40].active = YES;
    [b addTarget:self action:@selector(toolTapped:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIImage *)symbol:(NSString *)name {
    return [UIImage systemImageNamed:name withConfiguration:
            [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular]];
}

- (UIView *)separator {
    UIView *v = [UIView new];
    v.backgroundColor = UIColor.separatorColor;
    [v.widthAnchor constraintEqualToConstant:28].active = YES;
    [v.heightAnchor constraintEqualToConstant:1].active = YES;
    return v;
}

#pragma mark - Showing the settings

- (void)refresh {
    XSToolSettings *s = _settings;
    XSTool tool = s.tool;
    for (UIButton *b in _toolButtons) {
        BOOL on = b.tag == tool;
        b.backgroundColor = on ? [UIColor.tintColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
        b.accessibilityTraits = on ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
        b.menu = [self menuFor:(XSTool)b.tag];
        b.showsMenuAsPrimaryAction = on && b.menu != nil;   // the current tool, tapped again: its options
    }
    [_toolButtons[XSToolShape] setImage:[self symbol:ShapeSymbol(s.shape)] forState:UIControlStateNormal];
    [_toolButtons[XSToolEraser] setImage:[self symbol:s.wholeStrokeEraser ? @"eraser.line.dashed" : @"eraser"]
                                forState:UIControlStateNormal];

    NSArray<UIColor *> *colors = [s colorsFor:tool];
    NSInteger color = [s colorIndexFor:tool];
    for (UIButton *b in _colorButtons) {
        b.hidden = colors.count == 0;
        if (b.hidden) continue;
        b.backgroundColor = colors[(NSUInteger)b.tag];
        b.layer.borderWidth = b.tag == color ? 3 : 0;
        b.accessibilityLabel = @[@"Farbe 1", @"Farbe 2", @"Farbe 3", @"Farbe 4", @"Farbe 5", @"Farbe 6"][(NSUInteger)b.tag];
        b.accessibilityTraits = b.tag == color ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
    }
    _separators[0].hidden = colors.count == 0;
    BOOL sizes = tool != XSToolLasso;
    _separators[1].hidden = !sizes;
    NSInteger size = [s sizeIndexFor:tool];
    for (UIButton *b in _sizeButtons) {
        b.hidden = !sizes;
        if (!sizes) continue;
        [self drawSize:b.tag of:tool into:b];
        b.backgroundColor = b.tag == size ? [UIColor.tintColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
        b.accessibilityTraits = b.tag == size ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
    }
}

// A size button: a dot of growing size (the eraser: a ring), the text tool: a growing "A".
- (void)drawSize:(NSInteger)step of:(XSTool)tool into:(UIButton *)b {
    for (UIView *v in b.subviews.copy) if (v.tag == 99) [v removeFromSuperview];
    b.accessibilityLabel = tool == XSToolText
        ? [NSString stringWithFormat:@"Schriftgröße %g", [_settings sizeOf:tool step:step]]
        : @[@"Fein", @"Mittel", @"Dick"][(NSUInteger)step];
    if (tool == XSToolText) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 34, 30)];
        l.tag = 99;
        l.text = @"A";
        l.textAlignment = NSTextAlignmentCenter;
        l.font = [UIFont systemFontOfSize:11 + 4 * step weight:UIFontWeightMedium];
        l.textColor = UIColor.labelColor;
        l.userInteractionEnabled = NO;
        [b addSubview:l];
        return;
    }
    CGFloat d = 6 + 5 * step;
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake((34 - d) / 2, (30 - d) / 2, d, d)];
    dot.tag = 99;
    dot.layer.cornerRadius = d / 2;
    dot.userInteractionEnabled = NO;
    if (tool == XSToolEraser) {
        dot.layer.borderWidth = 1.5;
        dot.layer.borderColor = UIColor.labelColor.CGColor;
    } else {
        dot.backgroundColor = UIColor.labelColor;
    }
    [b addSubview:dot];
}

#pragma mark - Options menus

- (UIAction *)option:(NSString *)title symbol:(nullable NSString *)symbol on:(BOOL)on handler:(void (^)(void))handler {
    __weak XSToolPalette *weakSelf = self;
    UIAction *a = [UIAction actionWithTitle:title image:symbol ? [UIImage systemImageNamed:symbol] : nil identifier:nil
                                    handler:^(UIAction *action) { handler(); [weakSelf changed]; }];
    a.state = on ? UIMenuElementStateOn : UIMenuElementStateOff;
    return a;
}

- (nullable UIMenu *)menuFor:(XSTool)tool {
    XSToolSettings *s = _settings;
    switch (tool) {
        case XSToolPen:
        case XSToolHighlighter:
            return [UIMenu menuWithTitle:@"" children:@[
                [self option:@"Halten begradigt den Strich" symbol:@"line.diagonal" on:s.holdToStraighten handler:^{
                    s.holdToStraighten = !s.holdToStraighten;
                }],
            ]];
        case XSToolEraser:
            return [UIMenu menuWithTitle:@"Radierer" children:@[
                [self option:@"Genau (an der Kontur)" symbol:@"eraser" on:!s.wholeStrokeEraser handler:^{ s.wholeStrokeEraser = NO; }],
                [self option:@"Ganze Striche" symbol:@"eraser.line.dashed" on:s.wholeStrokeEraser handler:^{ s.wholeStrokeEraser = YES; }],
            ]];
        case XSToolShape: {
            NSArray *names = @[@"Linie", @"Pfeil", @"Rechteck", @"Ellipse"];
            NSMutableArray *items = [NSMutableArray new];
            for (NSInteger k = XSShapeLine; k <= XSShapeEllipse; k++) {
                [items addObject:[self option:names[(NSUInteger)k] symbol:ShapeSymbol((XSShape)k) on:s.shape == k
                                      handler:^{ s.shape = (XSShape)k; }]];
            }
            return [UIMenu menuWithTitle:@"Form" children:items];
        }
        case XSToolText: {
            NSArray *names = @[@"Serifenlos (Sans)", @"Serif", @"Monospace"];
            NSMutableArray *items = [NSMutableArray new];
            for (NSInteger f = XSTextFontSans; f <= XSTextFontMono; f++) {
                [items addObject:[self option:names[(NSUInteger)f] symbol:nil on:s.textFont == f handler:^{ s.textFont = (XSTextFont)f; }]];
            }
            return [UIMenu menuWithTitle:@"Schrift" children:items];
        }
        default:
            return nil;
    }
}

#pragma mark - Taps

- (void)toolTapped:(UIButton *)b { _settings.tool = (XSTool)b.tag; [self changed]; }
- (void)colorTapped:(UIButton *)b { [_settings setColorIndex:b.tag for:_settings.tool]; [self changed]; }
- (void)sizeTapped:(UIButton *)b { [_settings setSizeIndex:b.tag for:_settings.tool]; [self changed]; }

- (void)changed {
    [self refresh];
    [self.delegate paletteChanged:self];
}

@end
