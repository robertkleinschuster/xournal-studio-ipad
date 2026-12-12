#import "XSToolPalette.h"

#import "XSInputPolicy.h"
#import "XSColorPalettes.h"
#import "XSColorPaletteSheet.h"

// symbol, name, hint (VoiceOver) of a tool
static NSArray<NSString *> *ToolInfo(XSTool tool) {
    switch (tool) {
        case XSToolPen: return @[@"pencil.tip", @"Stift", @"Nochmal tippen: Optionen (Halten begradigt, Enden verbinden, Einrasten, Formen erkennen)"];
        case XSToolPencil: return @[@"pencil", @"Bleistift", @"Schräg gehalten schattiert er breiter; nochmal tippen: Optionen"];
        case XSToolHighlighter: return @[@"highlighter", @"Textmarker", @"Nochmal tippen: Optionen"];
        case XSToolEraser: return @[@"eraser", @"Radierer", @"Nochmal tippen: genau, ganze Striche oder Präzisionsgröße"];
        case XSToolLasso: return @[@"lasso", @"Lasso", @"Auswählen und verschieben; erneut tippen für Lasso, Rechteck und Eingabe mit Stift oder Finger"];
        case XSToolShape: return @[@"line.diagonal", @"Formen", @"Nochmal tippen: Linie, Pfeil, Rechteck, Ellipse"];
        case XSToolText: return @[@"textformat", @"Text", @"Auf die Seite tippen und schreiben; nochmal tippen: Schrift"];
        case XSToolLaser: return @[@"cursorarrow.rays", @"Laserpointer", @"Zeigt, ohne zu schreiben; nochmal tippen: wie lange die Spur bleibt"];
    }
    return @[@"questionmark", @"", @""];
}

static NSString *ShapeSymbol(XSShape shape) {
    return @[@"line.diagonal", @"arrow.up.right", @"rectangle", @"circle", @"drop.fill"][(NSUInteger)shape];
}

static NSString *const kSizeNames[] = {@"Fein", @"Mittel", @"Dick"};

@implementation XSToolPalette {
    UIScrollView *_scroll;
    UIStackView *_stack, *_swatches;
    NSLayoutConstraint *_swatchSpaceHeight;
    NSDictionary<NSNumber *, UIButton *> *_toolButtons;   // by XSTool
    NSArray<UIButton *> *_colorButtons, *_sizeButtons;
    NSArray<UIView *> *_separators;
    UIButton *_finger;                                  // regular: "Mit dem Finger zeichnen"
    UIButton *_colorWell, *_undo, *_redo;               // compact
}

- (instancetype)initWithSettings:(XSToolSettings *)settings compact:(BOOL)compact {
    if ((self = [super initWithFrame:CGRectZero])) {
        _settings = settings;
        _compact = compact;
        _tools = compact ? @[@(XSToolPen), @(XSToolHighlighter), @(XSToolEraser)]
                         : @[@(XSToolPen), @(XSToolPencil), @(XSToolHighlighter), @(XSToolEraser), @(XSToolLasso),
                             @(XSToolShape), @(XSToolText), @(XSToolLaser)];
        [self buildFrame];
        [self buildTools];
        [self buildPalettePicker];
        if (compact) [self buildCompactControls];
        else [self buildRegularControls];
        [self addInteraction:[UILargeContentViewerInteraction new]];   // big symbols for long presses at large text sizes
        // layer colors are fixed values: drawn again when the appearance (light / dark) changes
        [self registerForTraitChanges:@[UITraitUserInterfaceStyle.class] withAction:@selector(refresh)];
        [self refresh];
    }
    return self;
}

#pragma mark - Building

// A blurred, rounded bar whose content scrolls when the window is too short (or narrow) for it.
- (void)buildFrame {
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    blur.translatesAutoresizingMaskIntoConstraints = NO;
    blur.layer.cornerRadius = 22;
    blur.clipsToBounds = YES;
    [self addSubview:blur];
    self.layer.shadowOpacity = 0.15;
    self.layer.shadowRadius = 10;
    self.layer.shadowOffset = CGSizeMake(0, 3);

    _scroll = [UIScrollView new];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.showsVerticalScrollIndicator = _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = _scroll.alwaysBounceHorizontal = NO;
    [blur.contentView addSubview:_scroll];

    _stack = [UIStackView new];
    _stack.axis = _compact ? UILayoutConstraintAxisHorizontal : UILayoutConstraintAxisVertical;
    _stack.alignment = UIStackViewAlignmentCenter;
    _stack.spacing = _compact ? 4 : 6;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:_stack];

    UILayoutGuide *content = _scroll.contentLayoutGuide, *frame = _scroll.frameLayoutGuide;
    CGFloat inset = 10;
    NSMutableArray *c = [@[
        [blur.topAnchor constraintEqualToAnchor:self.topAnchor], [blur.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [blur.leadingAnchor constraintEqualToAnchor:self.leadingAnchor], [blur.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_scroll.topAnchor constraintEqualToAnchor:blur.contentView.topAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:blur.contentView.bottomAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:blur.contentView.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:blur.contentView.trailingAnchor],
        [_stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:_compact ? 6 : inset],
        [_stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:_compact ? -6 : -inset],
        [_stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:inset],
        [_stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-inset],
    ] mutableCopy];
    // the bar is as long as its content, unless the window is shorter (the editor caps it): then it scrolls
    NSLayoutConstraint *length;
    if (_compact) {
        [c addObject:[frame.heightAnchor constraintEqualToAnchor:content.heightAnchor]];
        length = [frame.widthAnchor constraintEqualToAnchor:content.widthAnchor];
    } else {
        [c addObject:[frame.widthAnchor constraintEqualToAnchor:content.widthAnchor]];
        length = [frame.heightAnchor constraintEqualToAnchor:content.heightAnchor];
    }
    length.priority = UILayoutPriorityDefaultHigh;
    [c addObject:length];
    [NSLayoutConstraint activateConstraints:c];
}

- (void)buildTools {
    NSMutableDictionary *buttons = [NSMutableDictionary new];
    for (NSNumber *t in _tools) {
        NSArray *info = ToolInfo((XSTool)t.integerValue);
        UIButton *b = [self symbolButton:info[0] label:info[1] action:@selector(toolTapped:)];
        b.accessibilityHint = info[2];
        b.tag = t.integerValue;
        [_stack addArrangedSubview:b];
        buttons[t] = b;
    }
    _toolButtons = buttons;
}

// Deferred so edits in another window are visible the next time the menu opens.
- (void)buildPalettePicker {
    UIButton *b = [self symbolButton:@"paintpalette" label:@"Farbpalette auswählen und bearbeiten" action:@selector(paletteButtonTapped)];
    b.showsMenuAsPrimaryAction = YES;
    __weak XSToolPalette *weakSelf = self;
    b.menu = [UIMenu menuWithTitle:@"Farbpaletten" children:@[[UIDeferredMenuElement elementWithUncachedProvider:
        ^(void (^completion)(NSArray<UIMenuElement *> *)) { completion([weakSelf paletteMenuItems]); }]]];
    [_stack addArrangedSubview:b];
}
- (void)paletteButtonTapped {} // menu is the primary action

- (NSArray<UIMenuElement *> *)paletteMenuItems {
    XSToolSettings *s = _settings;
    __weak XSToolPalette *weakSelf = self;
    NSMutableArray *items = [NSMutableArray new];
    [items addObject:[self option:@"Werkzeugfarben" symbol:nil on:!s.colorPalette handler:^{ s.colorPalette = nil; [weakSelf.delegate paletteChangedColorPalette:weakSelf]; }]];
    for (XSColorPalette *p in XSColorPalettes.shared.palettes) {
        [items addObject:[self option:p.name symbol:nil on:[s.colorPalette.identifier isEqualToString:p.identifier] &&
            [s.colorPalette.rgb isEqualToArray:p.rgb] && [s.colorPalette.name isEqualToString:p.name] handler:^{ s.colorPalette = p; [weakSelf.delegate paletteChangedColorPalette:weakSelf]; }]];
    }
    [items addObject:[UIAction actionWithTitle:@"Paletten bearbeiten …" image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil
        handler:^(UIAction *a) { [weakSelf managePalettes]; }]];
    return items;
}
- (void)managePalettes {
    UIResponder *responder = self;
    while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
    if (!responder) return;
    __weak XSToolPalette *weakSelf = self;
    XSColorPaletteSheet *sheet = [[XSColorPaletteSheet alloc] initWithSettings:_settings changed:^{ [weakSelf changed]; [weakSelf.delegate paletteChangedColorPalette:weakSelf]; }];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    nav.preferredContentSize = CGSizeMake(480, 640);
    [(UIViewController *)responder presentViewController:nav animated:YES completion:nil];
}

- (void)buildRegularControls {
    UIView *first = [self separator], *second = [self separator], *third = [self separator];
    _separators = @[first, second];
    [_stack addArrangedSubview:first];
    _swatches = [UIStackView new];
    _swatches.axis = UILayoutConstraintAxisVertical;
    _swatches.alignment = UIStackViewAlignmentCenter;
    _swatches.spacing = 6;
    UIView *swatchSpace = [self spaceForControl:_swatches width:44 height:0];
    _swatchSpaceHeight = [swatchSpace.heightAnchor constraintEqualToConstant:0];
    _swatchSpaceHeight.active = YES;
    [_stack addArrangedSubview:swatchSpace];
    NSMutableArray *buttons;
    [_stack addArrangedSubview:second];
    buttons = [NSMutableArray new];
    for (NSUInteger i = 0; i < (NSUInteger)XSToolSizeSteps; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = (NSInteger)i;
        b.showsLargeContentViewer = YES;
        [b.widthAnchor constraintEqualToConstant:34].active = YES;
        [b.heightAnchor constraintEqualToConstant:30].active = YES;
        b.layer.cornerRadius = 8;
        [b addTarget:self action:@selector(sizeTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_stack addArrangedSubview:[self spaceForControl:b width:34 height:30]];
        [buttons addObject:b];
    }
    _sizeButtons = buttons;
    [_stack addArrangedSubview:third];
    _finger = [self symbolButton:@"hand.draw" label:@"Mit dem Finger zeichnen" action:@selector(fingerTapped:)];
    [_stack addArrangedSubview:_finger];
}

// Hide the control inside its slot, rather than an arranged subview: tool changes must not
// shrink the centered bar or its scroll content and move all the tool buttons.
// A zero height lets the caller supply a height constraint that follows the palette's color count.
- (UIView *)spaceForControl:(UIView *)control width:(CGFloat)width height:(CGFloat)height {
    UIView *space = [UIView new];
    control.translatesAutoresizingMaskIntoConstraints = NO;
    [space addSubview:control];
    [space.widthAnchor constraintEqualToConstant:width].active = YES;
    if (height > 0) [space.heightAnchor constraintEqualToConstant:height].active = YES;
    [control.centerXAnchor constraintEqualToAnchor:space.centerXAnchor].active = YES;
    [control.centerYAnchor constraintEqualToAnchor:space.centerYAnchor].active = YES;
    return space;
}

- (void)buildCompactControls {
    UIView *first = [self verticalSeparator], *second = [self verticalSeparator];
    _separators = @[first];
    [_stack addArrangedSubview:first];
    _colorWell = [UIButton buttonWithType:UIButtonTypeCustom];
    _colorWell.accessibilityLabel = @"Farbe und Stärke";
    _colorWell.showsLargeContentViewer = YES;
    _colorWell.largeContentTitle = @"Farbe und Stärke";
    _colorWell.showsMenuAsPrimaryAction = YES;
    _colorWell.layer.cornerRadius = 15;
    _colorWell.layer.borderWidth = 2;
    _colorWell.layer.borderColor = UIColor.systemBackgroundColor.CGColor;
    [_colorWell.widthAnchor constraintEqualToConstant:30].active = YES;
    [_colorWell.heightAnchor constraintEqualToConstant:30].active = YES;
    UIView *well = [UIView new];   // 44 pt to tap
    well.translatesAutoresizingMaskIntoConstraints = NO;
    [well.widthAnchor constraintEqualToConstant:44].active = YES;
    [well.heightAnchor constraintEqualToConstant:40].active = YES;
    _colorWell.translatesAutoresizingMaskIntoConstraints = NO;
    [well addSubview:_colorWell];
    [_colorWell.centerXAnchor constraintEqualToAnchor:well.centerXAnchor].active = YES;
    [_colorWell.centerYAnchor constraintEqualToAnchor:well.centerYAnchor].active = YES;
    [_stack addArrangedSubview:well];
    [_stack addArrangedSubview:second];
    _undo = [self symbolButton:@"arrow.uturn.backward" label:@"Rückgängig" action:@selector(undoTapped)];
    _redo = [self symbolButton:@"arrow.uturn.forward" label:@"Wiederholen" action:@selector(redoTapped)];
    [_stack addArrangedSubview:_undo];
    [_stack addArrangedSubview:_redo];
}

- (UIButton *)symbolButton:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[self symbol:symbol] forState:UIControlStateNormal];
    b.accessibilityLabel = label;
    b.showsLargeContentViewer = YES;
    b.largeContentTitle = label;
    b.layer.cornerRadius = 10;
    b.pointerInteractionEnabled = YES;
    [b.widthAnchor constraintEqualToConstant:44].active = YES;
    [b.heightAnchor constraintEqualToConstant:40].active = YES;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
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

- (UIView *)verticalSeparator {
    UIView *v = [UIView new];
    v.backgroundColor = UIColor.separatorColor;
    [v.widthAnchor constraintEqualToConstant:1].active = YES;
    [v.heightAnchor constraintEqualToConstant:24].active = YES;
    return v;
}

#pragma mark - Showing the settings

- (void)refresh {
    XSToolSettings *s = _settings;
    XSTool tool = s.tool;
    [_toolButtons enumerateKeysAndObjectsUsingBlock:^(NSNumber *key, UIButton *b, BOOL *stop) {
        BOOL on = b.tag == tool;
        b.backgroundColor = on ? [UIColor.tintColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
        b.accessibilityTraits = on ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
        b.menu = [self menuFor:(XSTool)b.tag];
        b.showsMenuAsPrimaryAction = on && b.menu != nil;   // the current tool, tapped again: its options
    }];
    [_toolButtons[@(XSToolShape)] setImage:[self symbol:ShapeSymbol(s.shape)] forState:UIControlStateNormal];
    [_toolButtons[@(XSToolEraser)] setImage:[self symbol:s.wholeStrokeEraser ? @"eraser.line.dashed" : @"eraser"]
                                   forState:UIControlStateNormal];
    [_toolButtons[@(XSToolLasso)] setImage:[self symbol:s.rectangleSelection ? @"rectangle.dashed" : @"lasso"]
                                  forState:UIControlStateNormal];
    _toolButtons[@(XSToolEraser)].accessibilityValue = s.preciseEraser ? @"Präzise (bildschirmfest)" : nil;
    NSArray *selectionInputs = @[@"Stift und Finger", @"Nur Stift", @"Nur Finger"];
    _toolButtons[@(XSToolLasso)].accessibilityValue = selectionInputs[(NSUInteger)s.selectionInput];
    if (_compact) [self refreshCompact];
    else [self refreshRegular];
}

- (void)refreshRegular {
    XSToolSettings *s = _settings;
    XSTool tool = s.tool;
    NSArray<UIColor *> *colors = [s colorsFor:tool];
    NSArray<NSString *> *names = [s colorNamesFor:tool];
    NSUInteger colorSlots = 0;
    for (NSNumber *t in _tools) colorSlots = MAX(colorSlots, [s colorsFor:(XSTool)t.integerValue].count);
    _swatchSpaceHeight.constant = colorSlots ? colorSlots * 30 + (colorSlots - 1) * 6 : 0;
    if (_colorButtons.count != colors.count) {
        for (UIView *b in _colorButtons) [b removeFromSuperview];
        NSMutableArray *buttons = [NSMutableArray new];
        for (NSUInteger i = 0; i < colors.count; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.tag = (NSInteger)i;
            b.layer.cornerRadius = 13;
            b.layer.borderWidth = 1;
            b.showsLargeContentViewer = YES;
            [b.widthAnchor constraintEqualToConstant:30].active = YES;
            [b.heightAnchor constraintEqualToConstant:30].active = YES;
            [b addTarget:self action:@selector(colorTapped:) forControlEvents:UIControlEventTouchUpInside];
            [_swatches addArrangedSubview:b];
            [buttons addObject:b];
        }
        _colorButtons = buttons;
    }
    _swatches.hidden = colors.count == 0;
    NSInteger color = tool == XSToolLasso ? -1 : [s colorIndexFor:tool];   // the lasso's colors are actions, none chosen
    for (UIButton *b in _colorButtons) {
        b.hidden = colors.count == 0;
        if (b.hidden) continue;
        b.backgroundColor = colors[(NSUInteger)b.tag];
        b.layer.borderColor = [UIColor.labelColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
        b.layer.borderWidth = b.tag == color ? 3 : 0.5;
        b.accessibilityLabel = names[(NSUInteger)b.tag];
        b.largeContentTitle = names[(NSUInteger)b.tag];
        b.accessibilityTraits = b.tag == color ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
    }
    _separators[0].alpha = colors.count ? 1 : 0;
    BOOL sizes = tool != XSToolLasso && tool != XSToolLaser;
    _separators[1].alpha = sizes ? 1 : 0;
    NSInteger size = tool == XSToolEraser && s.preciseEraser ? -1 : [s sizeIndexFor:tool];
    for (UIButton *b in _sizeButtons) {
        b.hidden = !sizes;
        if (!sizes) continue;
        [self drawSize:b.tag of:tool into:b];
        b.backgroundColor = b.tag == size ? [UIColor.tintColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
        b.accessibilityTraits = b.tag == size ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
    }
    BOOL finger = XSInputPolicy.shared.fingerWrites;
    _finger.backgroundColor = finger ? [UIColor.tintColor colorWithAlphaComponent:0.18] : UIColor.clearColor;
    _finger.accessibilityTraits = finger ? UIAccessibilityTraitSelected | UIAccessibilityTraitButton : UIAccessibilityTraitButton;
    _finger.accessibilityValue = finger ? @"Ein" : @"Aus";
    _finger.accessibilityHint = finger ? @"Ein Finger schreibt, zwei Finger scrollen und zoomen"
                                       : @"Nur der Apple Pencil schreibt, Finger scrollen und zoomen";
}

- (void)refreshCompact {
    XSToolSettings *s = _settings;
    XSTool tool = s.tool;
    NSArray<UIColor *> *colors = [s colorsFor:tool];
    _colorWell.backgroundColor = colors.count ? [s colorFor:tool] : UIColor.clearColor;
    _colorWell.layer.borderColor = [(colors.count ? UIColor.systemBackgroundColor : UIColor.labelColor)
                                    resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    NSString *color = colors.count ? [s colorNamesFor:tool][(NSUInteger)[s colorIndexFor:tool]] : nil;
    NSString *size = tool == XSToolEraser && s.preciseEraser ? @"Präzise (bildschirmfest)" : kSizeNames[[s sizeIndexFor:tool]];
    _colorWell.accessibilityValue = color ? [NSString stringWithFormat:@"%@, %@", color, size] : size;
    _colorWell.menu = [self colorAndSizeMenu];
}

// A size button: a dot of growing size (the eraser: a ring), the text tool: a growing "A".
- (void)drawSize:(NSInteger)step of:(XSTool)tool into:(UIButton *)b {
    for (UIView *v in b.subviews.copy) if (v.tag == 99) [v removeFromSuperview];
    b.accessibilityLabel = tool == XSToolText
        ? [NSString stringWithFormat:@"Schriftgröße %g", [_settings sizeOf:tool step:step]]
        : kSizeNames[step];
    b.largeContentTitle = b.accessibilityLabel;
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
        dot.layer.borderColor = [UIColor.labelColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    } else {
        dot.backgroundColor = UIColor.labelColor;
    }
    [b addSubview:dot];
}

- (void)setCanUndo:(BOOL)canUndo canRedo:(BOOL)canRedo {
    _undo.enabled = canUndo;
    _redo.enabled = canRedo;
}

#pragma mark - Menus

- (UIAction *)option:(NSString *)title image:(nullable UIImage *)image on:(BOOL)on handler:(void (^)(void))handler {
    __weak XSToolPalette *weakSelf = self;
    UIAction *a = [UIAction actionWithTitle:title image:image identifier:nil
                                    handler:^(UIAction *action) { handler(); [weakSelf changed]; }];
    a.state = on ? UIMenuElementStateOn : UIMenuElementStateOff;
    return a;
}

- (UIAction *)option:(NSString *)title symbol:(nullable NSString *)symbol on:(BOOL)on handler:(void (^)(void))handler {
    return [self option:title image:symbol ? [UIImage systemImageNamed:symbol] : nil on:on handler:handler];
}

- (nullable UIMenu *)menuFor:(XSTool)tool {
    XSToolSettings *s = _settings;
    switch (tool) {
        case XSToolPen:
        case XSToolPencil:
        case XSToolHighlighter: {
            NSMutableArray *items = [NSMutableArray arrayWithObject:
                [self option:@"Halten macht Linien, Pfeile und Formen" symbol:@"line.diagonal" on:s.holdToStraighten handler:^{
                    s.holdToStraighten = !s.holdToStraighten;
                }]];
            [items addObject:[self option:@"Enden verbinden" symbol:@"link" on:s.snapEnds handler:^{ s.snapEnds = !s.snapEnds; }]];
            [items addObject:[self option:@"Waagrecht und senkrecht einrasten" symbol:@"arrow.up.and.down.and.arrow.left.and.right"
                                       on:s.snapAxes handler:^{ s.snapAxes = !s.snapAxes; }]];
            if (tool != XSToolHighlighter) {   // TestFlight feedback 2026-12-11: the pressure too strong
                NSArray *names = @[@"Aus (wie Kugelschreiber)", @"Leicht", @"Stark"];
                NSMutableArray *levels = [NSMutableArray new];
                for (NSInteger k = XSPressureOff; k <= XSPressureStrong; k++) {
                    [levels addObject:[self option:names[(NSUInteger)k] symbol:nil on:s.pressure == k handler:^{ s.pressure = (XSPressure)k; }]];
                }
                [items addObject:[UIMenu menuWithTitle:@"Druck" image:[UIImage systemImageNamed:@"hand.point.up"] identifier:nil options:0 children:levels]];
            }
            if (tool == XSToolPen) {   // Xournal++'s shape recognizer, a pen option there too
                [items addObject:[self option:@"Formen erkennen" symbol:@"square.on.circle" on:s.recognizeShapes handler:^{
                    s.recognizeShapes = !s.recognizeShapes;
                }]];
            }
            return [UIMenu menuWithTitle:@"" children:items];
        }
        case XSToolEraser:
            return [UIMenu menuWithTitle:@"Radierer" children:@[
                [self option:@"Genau (an der Kontur)" symbol:@"eraser" on:!s.wholeStrokeEraser handler:^{ s.wholeStrokeEraser = NO; }],
                [self option:@"Ganze Striche" symbol:@"eraser.line.dashed" on:s.wholeStrokeEraser handler:^{ s.wholeStrokeEraser = YES; }],
                [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
                    [self preciseEraserOption],
                    [self option:@"Quadratischer Radierer" symbol:@"square" on:s.squareEraser handler:^{ s.squareEraser = !s.squareEraser; }],
                ]],
            ]];
        case XSToolLasso:
            return [UIMenu menuWithTitle:@"Auswählen" children:@[
                [self option:@"Lasso" symbol:@"lasso" on:!s.rectangleSelection handler:^{ s.rectangleSelection = NO; }],
                [self option:@"Rechteck" symbol:@"rectangle.dashed" on:s.rectangleSelection handler:^{ s.rectangleSelection = YES; }],
                [UIMenu menuWithTitle:@"Auswählen mit" children:@[
                    [self option:@"Nur Stift" symbol:@"applepencil" on:s.selectionInput == XSSelectionInputPencilOnly handler:^{ s.selectionInput = XSSelectionInputPencilOnly; }],
                    [self option:@"Nur Finger" symbol:@"hand.point.up" on:s.selectionInput == XSSelectionInputFingerOnly handler:^{ s.selectionInput = XSSelectionInputFingerOnly; }],
                    [self option:@"Stift und Finger" symbol:nil on:s.selectionInput == XSSelectionInputBoth handler:^{ s.selectionInput = XSSelectionInputBoth; }],
                ]],
            ]];
        case XSToolLaser: {
            NSMutableArray *items = [NSMutableArray new];
            for (NSNumber *n in @[@1, @2, @4]) {
                NSInteger sec = n.integerValue;
                [items addObject:[self option:[NSString stringWithFormat:@"%ld Sekunde%@", (long)sec, sec == 1 ? @"" : @"n"] symbol:nil
                                           on:s.laserSeconds == sec handler:^{ s.laserSeconds = sec; }]];
            }
            return [UIMenu menuWithTitle:@"Spur bleibt" children:items];
        }
        case XSToolShape: {
            NSArray *names = @[@"Linie", @"Pfeil", @"Rechteck", @"Ellipse", @"Fläche füllen"];
            NSMutableArray *items = [NSMutableArray new];
            for (NSInteger k = XSShapeLine; k <= XSShapeFill; k++) {
                [items addObject:[self option:names[(NSUInteger)k] symbol:ShapeSymbol((XSShape)k) on:s.shape == k
                                      handler:^{ s.shape = (XSShape)k; }]];
            }
            [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
                [self option:@"Enden verbinden" symbol:@"link" on:s.snapEnds handler:^{ s.snapEnds = !s.snapEnds; }],
                [self option:@"Waagrecht und senkrecht einrasten" symbol:@"arrow.up.and.down.and.arrow.left.and.right"
                          on:s.snapAxes handler:^{ s.snapAxes = !s.snapAxes; }],
            ]]];   // the same switches as the pen's: they apply to lines and arrows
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

- (UIImage *)swatch:(UIColor *)color {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(22, 22)];
    UIImage *image = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 20, 20)] fill];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

- (UIAction *)preciseEraserOption {
    XSToolSettings *s = _settings;
    UIAction *a = [self option:@"Präzise (bildschirmfest)" symbol:@"scope" on:s.preciseEraser
                      handler:^{ s.preciseEraser = !s.preciseEraser; }];
    a.subtitle = @"Sehr klein; beim Hineinzoomen auf der Seite immer feiner";
    return a;
}

// The compact bar's color and size: two inline sections.
- (UIMenu *)colorAndSizeMenu {
    XSToolSettings *s = _settings;
    __weak XSToolPalette *weakSelf = self;
    XSTool tool = s.tool;
    NSArray<UIColor *> *colors = [s colorsFor:tool];
    NSArray<NSString *> *names = [s colorNamesFor:tool];
    NSMutableArray *colorItems = [NSMutableArray new], *sizeItems = [NSMutableArray new];
    for (NSUInteger i = 0; i < colors.count; i++) {
        [colorItems addObject:[self option:names[i] image:[self swatch:colors[i]] on:(NSInteger)i == [s colorIndexFor:tool]
                                   handler:^{ [s setColorIndex:(NSInteger)i for:tool]; [weakSelf.delegate palette:weakSelf choseColor:colors[i]]; }]];
    }
    for (NSInteger k = 0; k < XSToolSizeSteps; k++) {
        [sizeItems addObject:[self option:kSizeNames[k] symbol:nil on:k == [s sizeIndexFor:tool] && !(tool == XSToolEraser && s.preciseEraser)
                                  handler:^{ [s setSizeIndex:k for:tool]; }]];
    }
    if (tool == XSToolEraser) [sizeItems addObject:[self preciseEraserOption]];
    NSMutableArray *sections = [NSMutableArray new];
    if (colorItems.count) {
        [sections addObject:[UIMenu menuWithTitle:@"Farbe" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:colorItems]];
    }
    [sections addObject:[UIMenu menuWithTitle:tool == XSToolEraser ? @"Größe" : @"Stärke" image:nil identifier:nil
                                      options:UIMenuOptionsDisplayInline children:sizeItems]];
    return [UIMenu menuWithTitle:@"" children:sections];
}

#pragma mark - Taps

- (void)toolTapped:(UIButton *)b { _settings.tool = (XSTool)b.tag; [self changed]; }
- (void)colorTapped:(UIButton *)b {
    [_settings setColorIndex:b.tag for:_settings.tool];
    [self changed];
    [self.delegate palette:self choseColor:[_settings colorFor:_settings.tool]];
}
- (void)sizeTapped:(UIButton *)b { [_settings setSizeIndex:b.tag for:_settings.tool]; [self changed]; }
- (void)undoTapped { [self.delegate paletteUndo:self]; }
- (void)redoTapped { [self.delegate paletteRedo:self]; }

- (void)fingerTapped:(UIButton *)b {
    XSInputPolicy *policy = XSInputPolicy.shared;
    policy.fingerDrawing = policy.fingerWrites ? XSFingerDrawingOff : XSFingerDrawingOn;
    [self refresh];
    [self.delegate paletteChangedFingerDrawing:self];
}

- (void)changed {
    [self refresh];
    [self.delegate paletteChanged:self];
}

@end
