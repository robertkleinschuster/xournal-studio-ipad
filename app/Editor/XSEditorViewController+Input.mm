// The editor's input:
//
//  - Writing: the Apple Pencil always writes with the current tool (one touch at a time); a finger writes when
//    fingers write (XSInputPolicy; always while editing in compact width) - then two fingers scroll and zoom.
//  - Palm rejection, by rules: while the Pencil writes the scroll view's gestures are off (a resting palm neither
//    scrolls nor zooms); when the Pencil touches while a finger writes, that finger was the palm - its stroke is taken
//    back (XSEditorTool -abandon); a second finger takes a writing finger's stroke back (it is a scroll, zoom or tap);
//    the first Pencil touch on a device turns finger writing off unless the user chose otherwise.
//  - Gestures: a two-finger tap undoes, a three-finger tap redoes (it waits for the three-finger long press, which
//    toggles the measurements - XSDebugOverlay - to fail); a finger tap places a text with the text tool, else follows a
//    PDF link; a finger held on PDF text selects it (+Pdf).
//  - Pencil hover (M2 iPads and later; never reported on the iPad 10th generation): where the Pencil would write
//    (XSHoverIndicator). The Pencil's double tap (UIPencilInteraction: 2nd generation and Pro). The keyboard.
#import "XSEditorViewController+Private.h"

#import "XSDebugOverlay.h"
#import "XSDocument.h"
#import "XSHoverIndicator.h"
#import "XSInputPolicy.h"
#import "XSLassoTool.h"
#import "XSPageView.h"
#import "XSPicturePicker.h"
#import "XSToolPalette.h"

#import <QuartzCore/QuartzCore.h>

@implementation XSEditorViewController (Input)

- (void)installInput {
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(fingerTapped:)];
    tap.allowedTouchTypes = @[@(UITouchTypeDirect)];
    tap.delegate = self;
    [_content addGestureRecognizer:tap];

    UILongPressGestureRecognizer *measure = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(toggleMeasurements:)];
    measure.numberOfTouchesRequired = 3;
    measure.minimumPressDuration = 0.8;
    measure.allowedTouchTypes = @[@(UITouchTypeDirect)];
    [self.view addGestureRecognizer:measure];

    UITapGestureRecognizer *redo = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(threeFingerTap:)];
    redo.numberOfTouchesRequired = 3;
    redo.allowedTouchTypes = @[@(UITouchTypeDirect)];
    redo.delegate = self;
    [redo requireGestureRecognizerToFail:measure];
    [self.view addGestureRecognizer:redo];
    _redoTap = redo;
    UITapGestureRecognizer *undo = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(twoFingerTap:)];
    undo.numberOfTouchesRequired = 2;
    undo.allowedTouchTypes = @[@(UITouchTypeDirect)];
    undo.delegate = self;
    [undo requireGestureRecognizerToFail:redo];
    [self.view addGestureRecognizer:undo];
    _undoTap = undo;
    // TestFlight feedback 2026-12-10 ("Beim Zoomen wird rückgängig gemacht"): a pinch or a pan that began is never also
    // an undo or redo tap - the taps wait until the scroll view's gestures have failed (they do at once on a lift
    // without movement, so a real tap is not delayed noticeably).
    for (UITapGestureRecognizer *t in @[undo, redo]) {
        [t requireGestureRecognizerToFail:_scroll.pinchGestureRecognizer];
        [t requireGestureRecognizerToFail:_scroll.panGestureRecognizer];
    }

    UIHoverGestureRecognizer *hover = [[UIHoverGestureRecognizer alloc] initWithTarget:self action:@selector(hovered:)];
    hover.allowedTouchTypes = @[@(UITouchTypePencil)];
    [_content addGestureRecognizer:hover];
    _hover = [[XSHoverIndicator alloc] initWithView:_overlay];

    UIPencilInteraction *pencil = [UIPencilInteraction new];
    pencil.delegate = self;
    [self.view addInteraction:pencil];
    [self installPdfInput];
}

- (void)applyInputPolicy {
    BOOL finger = [self fingerWrites];
    // a writing finger leaves scrolling to two fingers; the pinch needs two anyway
    _scroll.panGestureRecognizer.minimumNumberOfTouches = finger ? 2 : 1;
    if (!finger && _writingTouch.type == UITouchTypeDirect) [self abandonWriting:nil];
}

#pragma mark - Writing touches

- (NSUInteger)fingersDownIn:(UIEvent *)event {
    NSUInteger n = 0;
    for (UITouch *t in event.allTouches) {
        if (t.type == UITouchTypeDirect && t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) n++;
    }
    return n;
}

// The Pencil was just used: a tap of the resting hand around it is no undo (TestFlight feedback 2026-12-10,
// "Unabsichtliche Löschung von Zeichen": the palm's two contacts lifting after a character were taken as two fingers).
static const CFTimeInterval kNoTapAroundPencil = 1.0;
// A contact this large is a palm or the side of the hand, never a fingertip of an undo/redo tap (UIKit's majorRadius:
// a fingertip is about 10-20 points).
static const CGFloat kPalmRadius = 32;

- (void)touchBegan:(UITouch *)touch event:(UIEvent *)event {
    BOOL isPencil = touch.type == UITouchTypePencil;
    if (isPencil) {
        _pencilActive = CACurrentMediaTime();
        // a tap the hand began just before the Pencil came down is cancelled (turning a recognizer off ends its gesture)
        for (UITapGestureRecognizer *t in @[_undoTap, _redoTap]) {
            if (t.state == UIGestureRecognizerStatePossible && t.numberOfTouches > 0) { t.enabled = NO; t.enabled = YES; }
        }
        if (!XSInputPolicy.shared.pencilSeen) {   // the first Pencil on this device: fingers scroll from now on (automatic)
            [XSInputPolicy.shared notePencil];
            [self applyInputPolicy];
            [_palette refresh];
        }
        if (_writingTouch.type == UITouchTypeDirect) [self abandonWriting:event];   // the finger was the palm
    } else {
        if (touch.type != UITouchTypeDirect || ![self fingerWrites]) return;
        if ([self fingersDownIn:event] > 1) {   // two fingers: scrolling, zooming or a tap - not writing
            if (_writingTouch.type == UITouchTypeDirect) [self abandonWriting:event];
            return;
        }
    }
    if (_writingTouch) return;
    id<XSEditorTool> tool = self.tool;
    XSPageView *page = [self pageAtContentPoint:[touch locationInView:_content]];
    if (!tool || !page) return;
    _writingTouch = touch;
    [_hover hide];
    if (isPencil) [self holdScrolling:YES];
    [_debugOverlay writingBegan];
    [tool pencilBegan:touch event:event onPage:page];
}

- (void)touchMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch.type == UITouchTypePencil) _pencilActive = CACurrentMediaTime();
    if (touch == _writingTouch) [self.tool pencilMoved:touch event:event];
}

- (void)touchEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch.type == UITouchTypePencil) _pencilActive = CACurrentMediaTime();
    if (touch != _writingTouch) return;
    if (cancelled && touch.type == UITouchTypeDirect) {   // the scroll view took the finger: a scroll, not a stroke
        [self abandonWriting:event];
        return;
    }
    _writingTouch = nil;
    [self holdScrolling:NO];
    [_debugOverlay writingEnded];
    [self.tool pencilEnded:touch event:event cancelled:cancelled];
}

// The touch in progress was not meant to write: the tool takes back what it did.
- (void)abandonWriting:(nullable UIEvent *)event {
    UITouch *touch = _writingTouch;
    if (!touch) return;
    _writingTouch = nil;
    [self holdScrolling:NO];
    [_debugOverlay writingEnded];
    id<XSEditorTool> tool = self.tool;
    if ([tool respondsToSelector:@selector(abandon)]) [tool abandon];
    else [tool pencilEnded:touch event:(UIEvent *_Nonnull)event cancelled:YES];   // a cancelled end reads no event
    [self updateUndo];
}

- (void)resetPencil {
    _writingTouch = nil;
    [self holdScrolling:NO];
    [_debugOverlay writingEnded];
}

// While the Pencil writes, a palm resting on the screen neither scrolls nor zooms.
- (void)holdScrolling:(BOOL)hold {
    if (hold == _scrollHeld) return;
    _scrollHeld = hold;
    _scroll.panGestureRecognizer.enabled = !hold;
    _scroll.pinchGestureRecognizer.enabled = !hold;
}

#pragma mark - Gestures

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (g == _pdfHold) return [self pdfHoldShouldBeginAt:[g locationInView:_content]];   // PDF text (+Pdf)
    UITapGestureRecognizer *tap = [g isKindOfClass:UITapGestureRecognizer.class] ? (UITapGestureRecognizer *)g : nil;
    if (tap.numberOfTouchesRequired >= 2) {   // undo / redo: not while or right after the Pencil writes (a resting hand)
        return [self editable] && !_scrollHeld && CACurrentMediaTime() - _pencilActive > kNoTapAroundPencil;
    }
    // single finger taps: the text tool, a PDF link, dropping the PDF text selection - when fingers write, the
    // finger's own touch writes (and places the text)
    if ([self fingerWrites]) return NO;
    return [self.tool respondsToSelector:@selector(fingerTapAt:onPage:)] || [self hasPdfSelection] ||
           [self pdfLinkAt:[g locationInView:_content]] != nil;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    if (g == _undoTap || g == _redoTap) return touch.majorRadius < kPalmRadius;   // a palm is no finger of a tap
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    // the undo and redo taps are not blocked by the scroll view's pan and pinch (they fail as soon as the fingers move)
    return [g isKindOfClass:UITapGestureRecognizer.class] && ((UITapGestureRecognizer *)g).numberOfTouchesRequired >= 2 &&
           (other == _scroll.panGestureRecognizer || other == _scroll.pinchGestureRecognizer);
}

- (void)fingerTapped:(UITapGestureRecognizer *)tap {
    if ([self hasPdfSelection]) {   // a tap ends the selection, and does nothing else
        [self clearPdfSelection];
        return;
    }
    id<XSEditorTool> tool = self.tool;
    XSPageView *page = [self pageAtContentPoint:[tap locationInView:_content]];
    if (page && [tool respondsToSelector:@selector(fingerTapAt:onPage:)]) {
        [tool fingerTapAt:[tap locationInView:page] onPage:page];
        return;
    }
    XSPdfLink *link = [self pdfLinkAt:[tap locationInView:_content]];
    if (link) [self followPdfLink:link];
}

- (void)twoFingerTap:(UITapGestureRecognizer *)g {
    BOOL could = self.document.undoManager.canUndo;
    NSString *name = self.document.undoManager.undoActionName;
    [self undo];
    [self showHUD:could ? (name.length ? [NSString stringWithFormat:@"Rückgängig: %@", name] : @"Rückgängig")
                        : @"Nichts rückgängig zu machen"];
}

- (void)threeFingerTap:(UITapGestureRecognizer *)g {
    BOOL could = self.document.undoManager.canRedo;
    NSString *name = self.document.undoManager.redoActionName;
    [self redo];
    [self showHUD:could ? (name.length ? [NSString stringWithFormat:@"Wiederholt: %@", name] : @"Wiederholt")
                        : @"Nichts zu wiederholen"];
}

- (void)toggleMeasurements:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    BOOL on = !XSDebugOverlay.enabled;
    XSDebugOverlay.enabled = on;
    _debugOverlay.hidden = !on;
}

- (void)showHUD:(NSString *)text {
    if (!_hud) {
        _hud = [UILabel new];
        _hud.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        _hud.adjustsFontForContentSizeCategory = YES;
        _hud.textColor = UIColor.labelColor;
        _hud.backgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:0.95];
        _hud.textAlignment = NSTextAlignmentCenter;
        _hud.numberOfLines = 2;
        _hud.layer.cornerRadius = 14;
        _hud.clipsToBounds = YES;
        _hud.userInteractionEnabled = NO;
        _hud.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:_hud];
        UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [_hud.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
            [_hud.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],
            [_hud.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-32],
            [_hud.heightAnchor constraintGreaterThanOrEqualToConstant:32],
        ]];
    }
    _hud.text = [NSString stringWithFormat:@"   %@   ", text];
    [self.view bringSubviewToFront:_hud];
    [_hud.layer removeAllAnimations];
    _hud.alpha = 1;
    [UIView animateWithDuration:0.3 delay:1.2 options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ self->_hud.alpha = 0; } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
}

#pragma mark - Pencil hover

- (void)hovered:(UIHoverGestureRecognizer *)g {
    id<XSEditorTool> tool = self.tool;
    XSTool kind = self.settings.tool;
    BOOL ink = kind == XSToolPen || kind == XSToolPencil || kind == XSToolHighlighter || kind == XSToolEraser;
    XSPageView *page = [self pageAtContentPoint:[g locationInView:_content]];
    BOOL show = (g.state == UIGestureRecognizerStateBegan || g.state == UIGestureRecognizerStateChanged) && tool && ink && page &&
                !_writingTouch;
    if (!show) {
        [_hover hide];
        return;
    }
    CGFloat points = page.unit * _scroll.zoomScale;   // screen points per page unit
    double size = [self.settings sizeFor:kind];
    CGFloat diameter = kind == XSToolEraser ? 2 * size * points : size * points;
    UIColor *color = kind == XSToolEraser ? UIColor.systemGrayColor : [self.settings colorFor:kind];
    [_hover showAt:[g locationInView:_overlay] diameter:diameter color:color];
}

#pragma mark - Pencil double tap

- (void)pencilInteraction:(UIPencilInteraction *)interaction didReceiveTap:(UIPencilInteractionTap *)tap {
    if (![self editable]) return;
    XSToolSettings *s = self.settings;
    switch (UIPencilInteraction.preferredTapAction) {
        case UIPencilPreferredActionSwitchEraser:
            [self selectTool:s.tool == XSToolEraser ? s.previousTool : XSToolEraser];
            break;
        case UIPencilPreferredActionSwitchPrevious:
            [self selectTool:s.previousTool];
            break;
        default:
            break;   // palettes and shortcuts: the palette is always shown
    }
}

#pragma mark - Keyboard

- (BOOL)canBecomeFirstResponder { return YES; }

- (NSArray<UIKeyCommand *> *)keyCommands {
    UIKeyCommand *undo = [UIKeyCommand commandWithTitle:@"Rückgängig" image:nil action:@selector(undo) input:@"z"
                                          modifierFlags:UIKeyModifierCommand propertyList:nil];
    UIKeyCommand *redo = [UIKeyCommand commandWithTitle:@"Wiederholen" image:nil action:@selector(redo) input:@"z"
                                          modifierFlags:UIKeyModifierCommand | UIKeyModifierShift propertyList:nil];
    UIKeyCommand *remove = [UIKeyCommand commandWithTitle:@"Auswahl löschen" image:nil action:@selector(delete:)
                                                    input:UIKeyInputDelete modifierFlags:0 propertyList:nil];
    return @[undo, redo, remove];
}

- (XSLassoTool *)lasso {
    id<XSEditorTool> tool = self.tool;
    return [(NSObject *)tool isKindOfClass:XSLassoTool.class] ? (XSLassoTool *)tool : nil;
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    // while a text is written its box has the keyboard (and its own undo): the editor's commands wait
    if (action == @selector(undo)) return self.isFirstResponder && self.document.undoManager.canUndo;
    if (action == @selector(redo)) return self.isFirstResponder && self.document.undoManager.canRedo;
    if (action == @selector(copy:) || action == @selector(cut:) || action == @selector(delete:)) return self.lasso.hasSelection;
    if (action == @selector(paste:)) {
        return [self fullEditor] && ([UIPasteboard.generalPasteboard containsPasteboardTypes:@[XSClipPasteboardType]] ||
                                     [XSPicturePicker clipboardHasPicture]);
    }
    return [super canPerformAction:action withSender:sender];
}

- (void)copy:(id)sender { [self.lasso perform:XSSelectionCopy]; }
- (void)cut:(id)sender { [self.lasso perform:XSSelectionCut]; }
- (void)delete:(id)sender { [self.lasso perform:XSSelectionDelete]; }

// A copy of this app's (strokes, texts, pictures) is pasted in the middle of what is shown of the page in the middle of
// the screen and the lasso takes over; otherwise the clipboard's pictures go onto the page in sight (+Pictures).
- (void)paste:(id)sender {
    if (![self fullEditor]) return;
    if (![UIPasteboard.generalPasteboard containsPasteboardTypes:@[XSClipPasteboardType]]) {
        [self pastePictures];
        return;
    }
    CGRect visible = [_scroll convertRect:_scroll.bounds toView:_content];
    XSPageView *page = [self pageAtContentPoint:CGPointMake(CGRectGetMidX(visible), CGRectGetMidY(visible))];
    if (!page) return;
    [self selectTool:XSToolLasso];
    CGRect shown = CGRectIntersection([_content convertRect:visible toView:page], page.bounds);
    [self.lasso pasteAt:CGPointMake(CGRectGetMidX(shown) / page.unit, CGRectGetMidY(shown) / page.unit) onPage:page];
}

@end
