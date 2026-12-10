// Moving through the note as the Windows app's viewer does: Zurück / Vorwärts over jumps (core ViewHistory: a link, an
// outline entry, a page chosen in the navigator, "Gehe zu Seite", a search hit, a task's page), the zoom presets
// (Seitenbreite, Ganze Seite, Originalgröße = 1 page point per screen point, larger and smaller) and the keyboard's
// shortcuts for all of it. After a jump a small "Zurück zu Seite n" button shows for a while. docs/editor.md
#import "XSEditorViewController+Private.h"

#import "XSViewHistory.h"

static const CGFloat kZoomStep = 1.25;

@implementation XSEditorViewController (Navigation)

#pragma mark - Places

- (XSViewPlace)currentPlace {
    NSInteger page = self.currentPage;
    CGRect f = [self frameOfPage:page];
    CGFloat top = _scroll.contentOffset.y + _scroll.adjustedContentInset.top;
    CGFloat scale = MAX(0.0001, _unit * _scroll.zoomScale);
    return (XSViewPlace){page, CGRectIsNull(f) ? 0 : MAX(0, (top - f.origin.y) / scale)};
}

- (void)showPlace:(XSViewPlace)place animated:(BOOL)animated {
    [self goToPage:place.page animated:NO];
    CGRect f = [self frameOfPage:place.page];
    if (CGRectIsNull(f) || place.y <= 0) return;
    CGFloat top = -_scroll.adjustedContentInset.top;
    CGFloat maxY = MAX(top, _scroll.contentSize.height - _scroll.bounds.size.height + _scroll.adjustedContentInset.bottom);
    CGFloat y = MIN(MAX(top, f.origin.y + place.y * _unit * _scroll.zoomScale + top), maxY);
    [_scroll setContentOffset:CGPointMake(_scroll.contentOffset.x, y) animated:animated];
}

- (void)jumpToPage:(NSInteger)page {
    XSViewPlace from = [self currentPlace];
    [_history jumpFrom:from to:(XSViewPlace){page, 0}];
    [self goToPage:page animated:YES];
    if (from.page != page) [self offerBackTo:from.page];
}

- (void)goBack {
    XSViewPlace place = [self currentPlace];
    if (![_history back:&place]) return;
    [self showPlace:place animated:YES];
    [self updateBackButton];
}

- (void)goForward {
    XSViewPlace place = [self currentPlace];
    if (![_history forward:&place]) return;
    [self showPlace:place animated:YES];
    [self updateBackButton];
}

// "Zurück zu Seite n": a capsule at the bottom, for a few seconds after a jump (the keys and the Mehr menu always).
- (void)offerBackTo:(NSInteger)page {
    if (!_backButton) {
        UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        c.image = [UIImage systemImageNamed:@"chevron.backward"];
        c.imagePadding = 6;
        c.baseBackgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:0.95];
        c.baseForegroundColor = UIColor.labelColor;
        __weak XSEditorViewController *weakSelf = self;
        _backButton = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            [weakSelf goBack];
        }]];
        _backButton.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:_backButton];
        [NSLayoutConstraint activateConstraints:@[
            [_backButton.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
            [_backButton.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-56],
        ]];
    }
    UIButtonConfiguration *c = _backButton.configuration;
    c.title = [NSString stringWithFormat:@"Zurück zu Seite %ld", (long)page + 1];
    _backButton.configuration = c;
    _backButton.alpha = 1;
    _backButton.hidden = NO;
    NSUInteger generation = ++_backGeneration;
    __weak XSEditorViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XSEditorViewController *s = weakSelf;
        if (!s || s->_backGeneration != generation) return;
        [UIView animateWithDuration:0.3 animations:^{ s->_backButton.alpha = 0; }
                         completion:^(BOOL finished) { if (s->_backGeneration == generation) s->_backButton.hidden = YES; }];
    });
}

- (void)updateBackButton {
    _backGeneration++;
    _backButton.hidden = YES;
}

#pragma mark - Zoom

/// The zoom at which the page in sight shows whole (its height in the visible height).
- (CGFloat)wholePageZoom {
    CGRect f = [self frameOfPage:self.currentPage];
    if (CGRectIsNull(f)) return 1;
    CGFloat h = f.size.height / _scroll.zoomScale;
    CGFloat visible = _scroll.bounds.size.height - _scroll.adjustedContentInset.top - _scroll.adjustedContentInset.bottom;
    return MIN(1, visible / MAX(1, h + 16));
}

- (void)zoomTo:(CGFloat)zoom {
    XSViewPlace place = [self currentPlace];
    _scroll.minimumZoomScale = MIN(_scroll.minimumZoomScale, zoom);
    [_scroll setZoomScale:MAX(_scroll.minimumZoomScale, MIN(_scroll.maximumZoomScale, zoom)) animated:NO];
    [self centerContent];
    [self showPlace:place animated:NO];
}

- (void)zoomFitWidth { [self zoomTo:1]; }
- (void)zoomWholePage {   // the page from its top, not from where the view was on it
    NSInteger page = self.currentPage;
    [self zoomTo:[self wholePageZoom]];
    [self showPlace:(XSViewPlace){page, 0} animated:NO];
}
- (void)zoomActualSize { [self zoomTo:1 / MAX(0.01, _unit)]; }   // a page point on a screen point
- (void)zoomIn { [self zoomTo:_scroll.zoomScale * kZoomStep]; }
- (void)zoomOut { [self zoomTo:MAX([self wholePageZoom], _scroll.zoomScale / kZoomStep)]; }

/// The scroll view's left and right safe-area insets (its adjusted insets without its own content insets).
- (CGFloat)safeSideInsets {
    UIEdgeInsets adjusted = _scroll.adjustedContentInset, own = _scroll.contentInset;
    return MAX(0, adjusted.left - own.left) + MAX(0, adjusted.right - own.right);
}

/// Narrower than the screen (zoomed out below the width): the pages in the middle.
- (void)centerContent {
    CGFloat side = MAX(0, (_scroll.bounds.size.width - [self safeSideInsets] - _scroll.contentSize.width) / 2);
    UIEdgeInsets inset = _scroll.contentInset;
    if (inset.left == side && inset.right == side) return;
    inset.left = inset.right = side;
    _scroll.contentInset = inset;
}

- (UIMenu *)viewMenu {
    __weak XSEditorViewController *weakSelf = self;
    UIDeferredMenuElement *jumps = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        XSEditorViewController *s = weakSelf;
        UIAction *back = [UIAction actionWithTitle:@"Zurück" image:[UIImage systemImageNamed:@"chevron.backward"] identifier:nil
                                           handler:^(UIAction *a) { [weakSelf goBack]; }];
        UIAction *forward = [UIAction actionWithTitle:@"Vorwärts" image:[UIImage systemImageNamed:@"chevron.forward"] identifier:nil
                                              handler:^(UIAction *a) { [weakSelf goForward]; }];
        if (!s || !s->_history.canGoBack) back.attributes = UIMenuElementAttributesDisabled;
        if (!s || !s->_history.canGoForward) forward.attributes = UIMenuElementAttributesDisabled;
        completion(@[back, forward]);
    }];
    UIAction *go = [UIAction actionWithTitle:@"Gehe zu Seite …" image:[UIImage systemImageNamed:@"arrow.right.doc.on.clipboard"]
                                  identifier:nil handler:^(UIAction *a) { [weakSelf askGoToPage]; }];
    UIMenu *zoom = [UIMenu menuWithTitle:@"Zoom" image:[UIImage systemImageNamed:@"plus.magnifyingglass"] identifier:nil options:0 children:@[
        [UIAction actionWithTitle:@"Seitenbreite" image:nil identifier:nil handler:^(UIAction *a) { [weakSelf zoomFitWidth]; }],
        [UIAction actionWithTitle:@"Ganze Seite" image:nil identifier:nil handler:^(UIAction *a) { [weakSelf zoomWholePage]; }],
        [UIAction actionWithTitle:@"Originalgröße" image:nil identifier:nil handler:^(UIAction *a) { [weakSelf zoomActualSize]; }],
    ]];
    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[jumps, go, zoom]];
}

- (void)askGoToPage {
    if (self.presentedViewController) return;
    NSInteger count = self.document.pageCount;
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Gehe zu Seite"
        message:[NSString stringWithFormat:@"1 bis %ld", (long)count] preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.keyboardType = UIKeyboardTypeNumberPad;
        f.placeholder = [NSString stringWithFormat:@"%ld", (long)self.currentPage + 1];
    }];
    __weak UIAlertController *weakAsk = ask;
    __weak XSEditorViewController *weakSelf = self;
    UIAlertAction *go = [UIAlertAction actionWithTitle:@"Gehe zu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSInteger page = weakAsk.textFields.firstObject.text.integerValue;
        if (page >= 1 && page <= count) [weakSelf jumpToPage:page - 1];
    }];
    [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:go];
    ask.preferredAction = go;
    [self presentViewController:ask animated:YES completion:nil];
}

#pragma mark - Keyboard (the Windows app's shortcuts, Cmd for Strg)

- (NSArray<UIKeyCommand *> *)navigationKeyCommands {
    UIKeyCommand *(^key)(NSString *, SEL, NSString *, UIKeyModifierFlags) = ^UIKeyCommand *(NSString *title, SEL action, NSString *input, UIKeyModifierFlags flags) {
        return [UIKeyCommand commandWithTitle:title image:nil action:action input:input modifierFlags:flags propertyList:nil];
    };
    return @[
        key(@"Zurück", @selector(goBack), UIKeyInputLeftArrow, UIKeyModifierAlternate),
        key(@"Vorwärts", @selector(goForward), UIKeyInputRightArrow, UIKeyModifierAlternate),
        key(@"Zurück", @selector(goBack), @"[", UIKeyModifierCommand),
        key(@"Vorwärts", @selector(goForward), @"]", UIKeyModifierCommand),
        key(@"Gehe zu Seite …", @selector(askGoToPage), @"g", UIKeyModifierCommand),
        key(@"Vergrößern", @selector(zoomIn), @"+", UIKeyModifierCommand),
        key(@"Vergrößern", @selector(zoomIn), @"=", UIKeyModifierCommand),
        key(@"Verkleinern", @selector(zoomOut), @"-", UIKeyModifierCommand),
        key(@"Ganze Seite", @selector(zoomWholePage), @"0", UIKeyModifierCommand),
        key(@"Originalgröße", @selector(zoomActualSize), @"1", UIKeyModifierCommand),
        key(@"Seitenbreite", @selector(zoomFitWidth), @"2", UIKeyModifierCommand),
        key(@"Seitenübersicht", @selector(showNavigator), @"b", UIKeyModifierCommand),
        key(@"Teilen und exportieren", @selector(shareFromKeyboard), @"e", UIKeyModifierCommand),
        key(@"Nächste Seite", @selector(nextPage), UIKeyInputPageDown, 0),
        key(@"Vorige Seite", @selector(previousPage), UIKeyInputPageUp, 0),
    ];
}

- (void)nextPage { [self goToPage:MIN(self.currentPage + 1, self.document.pageCount - 1) animated:YES]; }
- (void)previousPage { [self goToPage:MAX(self.currentPage - 1, 0) animated:YES]; }
- (void)shareFromKeyboard { [self shareNote:self.navigationItem.rightBarButtonItems[1]]; }

@end
