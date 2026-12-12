// The editor's input:
//
//  - Writing: the Apple Pencil writes with the current tool (unless selection is finger-only) (one touch at a time); a finger writes when
//    fingers write (XSInputPolicy; selection preference for the lasso; always while editing in compact width) - then two fingers scroll and zoom.
//  - Palm rejection, by rules: while the Pencil writes the scroll view's gestures are off (a resting palm neither
//    scrolls nor zooms); when the Pencil touches while a finger writes, that finger was the palm - its stroke is taken
//    back (XSEditorTool -abandon); a second finger takes a writing finger's stroke back (it is a scroll, zoom or tap);
//    the first Pencil touch on a device turns finger writing off unless the user chose otherwise.
//  - Gestures: a finger tap places a text with the text tool, else follows a PDF link; a finger held on PDF text
//    selects it (+Pdf); a three-finger long press toggles the measurements (XSDebugOverlay). Undo and redo are the bar's
//    buttons only (user, 2026-12-10: the two/three-finger taps fired by accident when zooming and from the resting hand
//    - removed: "es reicht der Button").
//  - Pencil hover (M2 iPads and later; never reported on the iPad 10th generation): where the Pencil would write
//    (XSHoverIndicator). The Pencil's double tap (UIPencilInteraction: 2nd generation and Pro). The keyboard.
#import "XSEditorViewController+Private.h"

#import "XSDebugOverlay.h"
#import "XSDocument.h"
#import "XSHoverIndicator.h"
#import "XSEraserGeometry.h"
#import "XSInputPolicy.h"
#import "XSLassoTool.h"
#import "XSPageView.h"
#import "XSPicturePicker.h"
#import "XSToolPalette.h"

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
    measure.delegate = self;   // never while the Pencil writes: a resting hand is not three fingers held on purpose
    [self.view addGestureRecognizer:measure];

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
    // The first touch's hit test sets two fingers only for editing on a page; margins always take one.
    _scroll.panGestureRecognizer.minimumNumberOfTouches = 1;
    if ((!finger && _writingTouch.type == UITouchTypeDirect) ||
        (_settings.tool == XSToolLasso && !XSSelectionAllowsPencil(_settings.selectionInput) &&
         _writingTouch.type == UITouchTypePencil)) [self abandonWriting:nil];
}

- (void)preparePanAtOverlayPoint:(CGPoint)point event:(UIEvent *)event {
    if (!event || event.type != UIEventTypeTouches || _writingTouch ||
        _scroll.panGestureRecognizer.state != UIGestureRecognizerStatePossible) return;
    for (UITouch *touch in event.allTouches) {
        // Keep the initial threshold until every finger lifts, even after crossing a page edge.
        if (touch.phase == UITouchPhaseMoved || touch.phase == UITouchPhaseStationary) return;
        if (touch.type == UITouchTypeIndirectPointer) {
            _scroll.panGestureRecognizer.minimumNumberOfTouches = 1;
            return;
        }
    }
    BOOL onPage = [self pageAtContentPoint:[_overlay convertPoint:point toView:_content]] != nil;
    _scroll.panGestureRecognizer.minimumNumberOfTouches = XSScrollTouches([self fingerWrites], onPage);
}

#pragma mark - Writing touches

- (NSUInteger)fingersDownIn:(UIEvent *)event {
    NSUInteger n = 0;
    for (UITouch *t in event.allTouches) {
        if (t.type == UITouchTypeDirect && t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) n++;
    }
    return n;
}

- (void)touchBegan:(UITouch *)touch event:(UIEvent *)event {
    BOOL isPencil = touch.type == UITouchTypePencil;
    if (isPencil) {
        if (_settings.tool == XSToolLasso && !XSSelectionAllowsPencil(_settings.selectionInput)) return;
        // The Pencil takes over from a held finger; end its gesture before holding scrolling for writing.
        _pdfHold.enabled = NO;
        _pdfHold.enabled = YES;
        [self clearPdfSelection];
        if (!XSInputPolicy.shared.pencilSeen) {   // the first Pencil on this device: fingers scroll from now on (automatic)
            [XSInputPolicy.shared notePencil];
            [self applyInputPolicy];
            [_palette refresh];
        }
        if (_writingTouch.type == UITouchTypeDirect) [self abandonWriting:event];   // the finger was the palm
    } else {
        if ([self hasPdfSelection]) return;   // a finger tap dismisses text selection without writing
        if (touch.type != UITouchTypeDirect || ![self fingerWrites]) return;
        if ([self fingersDownIn:event] > 1) {   // two fingers: scrolling, zooming or a tap - not writing
            if (_writingTouch.type == UITouchTypeDirect) [self abandonWriting:event];
            return;
        }
    }
    if (_writingTouch) return;
    id<XSEditorTool> tool = self.tool;
    // A selection's frame can extend into the margin (a page-wide picture's corners, for example).
    XSPageView *page = [self pageAtContentPoint:[touch locationInView:_content]];
    // Fingers starting outside paper always scroll, including over a selection frame in the margin.
    if (isPencil) {
        XSPageView *selectionPage = [[self lasso] selectionPageAtOverlayPoint:[touch locationInView:_overlay]];
        if (selectionPage) page = selectionPage;
    }
    if (!tool || !page) return;
    _writingTouch = touch;
    [_hover hide];
    if (isPencil) [self holdScrolling:YES];
    [_debugOverlay writingBegan];
    [tool pencilBegan:touch event:event onPage:page];
}

- (void)touchMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch == _writingTouch) [self.tool pencilMoved:touch event:event];
}

- (void)touchEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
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
    if ([g isKindOfClass:UILongPressGestureRecognizer.class] && ((UILongPressGestureRecognizer *)g).numberOfTouchesRequired == 3) {
        return self.tool.activePage < 0;   // the measurements: not while a stroke is being written
    }
    if (g == _pdfHold) return [self pdfHoldShouldBeginAt:[g locationInView:_content]];   // PDF text (+Pdf)
    if ([self hasPdfSelection]) return YES;
    // single finger taps: the text tool, a PDF link, dropping the PDF text selection - when fingers write, the
    // finger's own touch writes (and places the text)
    if ([self fingerWrites]) return NO;
    return [self.tool respondsToSelector:@selector(fingerTapAt:onPage:)] || [self hasPdfSelection] ||
           [self pdfLinkAt:[g locationInView:_content]] != nil;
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
    CGFloat diameter = kind == XSToolEraser
        ? 2 * XSEraserRadius(size, self.settings.preciseEraser, points) * points : size * points;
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
    UIKeyCommand *find = [UIKeyCommand commandWithTitle:@"In Notiz suchen" image:nil action:@selector(showNoteSearch:) input:@"f"
                                          modifierFlags:UIKeyModifierCommand propertyList:nil];
    UIKeyCommand *duplicate = [UIKeyCommand commandWithTitle:@"Duplizieren" image:nil action:@selector(duplicateSelection)
                                                       input:@"d" modifierFlags:UIKeyModifierCommand propertyList:nil];
    UIKeyCommand *escape = [UIKeyCommand commandWithTitle:@"Auswahl aufheben" image:nil action:@selector(clearSelection)
                                                    input:UIKeyInputEscape modifierFlags:0 propertyList:nil];
    return [@[undo, redo, remove, find, duplicate, escape] arrayByAddingObjectsFromArray:[self navigationKeyCommands]];
}

- (XSLassoTool *)lasso {
    id<XSEditorTool> tool = self.tool;
    return [(NSObject *)tool isKindOfClass:XSLassoTool.class] ? (XSLassoTool *)tool : nil;
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    // while a text is written its box has the keyboard (and its own undo): the editor's commands wait
    if (action == @selector(undo)) return self.isFirstResponder && self.document.undoManager.canUndo;
    if (action == @selector(redo)) return self.isFirstResponder && self.document.undoManager.canRedo;
    if (action == @selector(copy:) || action == @selector(cut:) || action == @selector(delete:) ||
        action == @selector(duplicateSelection) || action == @selector(clearSelection)) return self.lasso.hasSelection;
    if (action == @selector(paste:)) {
        return [self fullEditor] && ([UIPasteboard.generalPasteboard containsPasteboardTypes:@[XSClipPasteboardType]] ||
                                     [XSPicturePicker clipboardHasPicture]);
    }
    return [super canPerformAction:action withSender:sender];
}

- (void)copy:(id)sender { [self.lasso perform:XSSelectionCopy]; }
- (void)cut:(id)sender { [self.lasso perform:XSSelectionCut]; }
- (void)delete:(id)sender { [self.lasso perform:XSSelectionDelete]; }
- (void)duplicateSelection { [self.lasso perform:XSSelectionDuplicate]; }   // Cmd+D, as the Windows app's Strg+D
- (void)clearSelection { [self finishTool]; }                                // Esc: the selection is put down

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
