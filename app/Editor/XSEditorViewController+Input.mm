// The editor's input: the Apple Pencil to the current tool (one touch at a time; fingers scroll and zoom), a finger tap
// for the text tool, the three-finger long press for the measurements (XSDebugOverlay), the Pencil's double tap
// (UIPencilInteraction: Apple Pencil 2nd generation and Pro - the 1st generation and the USB-C Pencil have none), and
// the hardware keyboard (undo, redo, copy, cut, paste, delete).
#import "XSEditorViewController+Private.h"

#import "XSDebugOverlay.h"
#import "XSDocument.h"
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
    [self.view addGestureRecognizer:measure];

    UIPencilInteraction *pencil = [UIPencilInteraction new];
    pencil.delegate = self;
    [self.view addInteraction:pencil];
}

#pragma mark - Pencil

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event {
    if (_pencilTouch) return;
    id<XSEditorTool> tool = self.tool;
    XSPageView *page = [self pageAtContentPoint:[touch locationInView:_content]];
    if (!tool || !page) return;
    _pencilTouch = touch;
    [_debugOverlay writingBegan];
    [tool pencilBegan:touch event:event onPage:page];
}

- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch == _pencilTouch) [self.tool pencilMoved:touch event:event];
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _pencilTouch) return;
    _pencilTouch = nil;
    [_debugOverlay writingEnded];
    [self.tool pencilEnded:touch event:event cancelled:cancelled];
}

- (void)resetPencil {
    _pencilTouch = nil;
    [_debugOverlay writingEnded];
}

#pragma mark - Gestures

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    return [self.tool respondsToSelector:@selector(fingerTapAt:onPage:)];   // only the text tool takes finger taps
}

- (void)fingerTapped:(UITapGestureRecognizer *)tap {
    id<XSEditorTool> tool = self.tool;
    XSPageView *page = [self pageAtContentPoint:[tap locationInView:_content]];
    if (page && [tool respondsToSelector:@selector(fingerTapAt:onPage:)]) [tool fingerTapAt:[tap locationInView:page] onPage:page];
}

- (void)toggleMeasurements:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    BOOL on = !XSDebugOverlay.enabled;
    XSDebugOverlay.enabled = on;
    _debugOverlay.hidden = !on;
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
        return [self editable] && ([UIPasteboard.generalPasteboard containsPasteboardTypes:@[XSClipPasteboardType]] ||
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
    if (![self editable]) return;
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
