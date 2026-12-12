// The editor's modes, driven by the size class (never by the device):
//
//  - Regular width (iPad, wide Split View): the full editor - the vertical palette with every tool, page editing,
//    pictures, paste. The Pencil writes; fingers select with the lasso, else write by XSInputPolicy's rule.
//  - Compact width (iPhone, narrow Split View, Slide Over): the viewer by default. "Bearbeiten" switches to light
//    editing - the horizontal palette (Stift, Textmarker, Radierer, color and size, undo, redo) where one finger writes
//    and two fingers scroll and zoom; "Fertig" goes back to viewing. A quick note opens editing at once.
//
// Switching modes never lays the pages out again (their width depends only on the size class), so nothing jumps.
#import "XSEditorViewController+Private.h"

#import "XSInputPolicy.h"
#import "XSLassoTool.h"
#import "XSToast.h"
#import "XSToolPalette.h"

@interface XSEditorViewController (ModesPalette) <XSToolPaletteDelegate>
@end

@interface XSEditorViewController (ModesToast) <XSToastPlacement>
@end

@implementation XSEditorViewController (Modes)

- (BOOL)regular { return self.traitCollection.horizontalSizeClass != UIUserInterfaceSizeClassCompact; }
- (BOOL)fullEditor { return [self regular]; }
- (BOOL)editable { return [self regular] || _compactEditing; }

- (BOOL)fingerWrites {
    if (![self editable]) return NO;
    if (_settings.tool == XSToolLasso) return YES;   // selecting and moving is independent of finger drawing
    return [self regular] ? XSInputPolicy.shared.fingerWrites : YES;   // light editing on a compact width is for fingers
}

- (void)installPalettes {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    _palette = [[XSToolPalette alloc] initWithSettings:_settings compact:NO];
    _palette.delegate = self;
    _palette.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_palette];
    _compactPalette = [[XSToolPalette alloc] initWithSettings:_settings compact:YES];
    _compactPalette.delegate = self;
    _compactPalette.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_compactPalette];
    [NSLayoutConstraint activateConstraints:@[
        // regular: at the leading edge, centered; never taller than the window (it scrolls then)
        [_palette.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [_palette.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [_palette.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:8],
        [_palette.bottomAnchor constraintLessThanOrEqualToAnchor:safe.bottomAnchor constant:-8],
        // compact: at the bottom, centered; never wider than the window
        [_compactPalette.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
        [_compactPalette.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_compactPalette.leadingAnchor constraintGreaterThanOrEqualToAnchor:safe.leadingAnchor constant:8],
        [_compactPalette.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor constant:-8],
    ]];
    // the page label sits above the compact palette while it is shown
    _labelAtBottom = [_pageLabel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10];
    _labelAbovePalette = [_pageLabel.bottomAnchor constraintEqualToAnchor:_compactPalette.topAnchor constant:-8];
}

- (void)applySizeClass {
    BOOL regular = [self regular];
    if (regular) _compactEditing = NO;   // the full editor; coming back to compact width starts as the viewer again
    BOOL compactEditing = !regular && _compactEditing;
    if (compactEditing && ![_compactPalette.tools containsObject:@(_settings.tool)]) [self selectTool:XSToolPen];
    if (![self editable]) [self finishTool];
    if (!regular && self.protractorShown) [self toggleProtractor];
    if (!regular && self.rulerShown) [self toggleRuler];   // the ruler is the full editor's
    _palette.hidden = !regular;
    _compactPalette.hidden = !compactEditing;
    _labelAtBottom.active = !compactEditing;
    _labelAbovePalette.active = compactEditing;
    [_palette refresh];
    [_compactPalette refresh];
    [self updateUndo];
    [self applyInputPolicy];
    [self updateContentPop];
    [self configureBars];
    [self layoutSidebar];
    [self.view setNeedsLayout];
}

- (void)setCompactEditing:(BOOL)on {
    if (on == _compactEditing) return;
    [self finishTool];
    _compactEditing = on;
    [self applySizeClass];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, on ? _compactPalette : nil);
}

- (void)toggleCompactEditing { [self setCompactEditing:!_compactEditing]; }

// iOS 26's swipe back from anywhere in the content would take every stroke to the right (Pencil or finger) for "back":
// off while writing is possible; the edge swipe and the back button stay.
- (void)updateContentPop {
    UIGestureRecognizer *pop = self.navigationController.interactiveContentPopGestureRecognizer;
    pop.enabled = ![self editable];
}

/// The bottom inset the pages need so the last one can scroll above the compact palette.
- (CGFloat)paletteInset {
    return _compactPalette.hidden ? 0 : _compactPalette.bounds.size.height + 16;
}

@end

@implementation XSEditorViewController (ModesPalette)

- (void)paletteChanged:(XSToolPalette *)palette {
    [self applyInputPolicy];
    [(palette == _palette ? _compactPalette : _palette) refresh];
    id<XSEditorTool> current = self.tool;
    for (id<XSEditorTool> t in _tools.allValues) {
        if (t != current) [t finish];
    }
    if ([current respondsToSelector:@selector(settingsChanged)]) [current settingsChanged];
}

- (void)paletteChangedColorPalette:(XSToolPalette *)palette {
    self.document.colorPalette = _settings.colorPalette;
}

- (void)paletteChangedFingerDrawing:(XSToolPalette *)palette {
    [self applyInputPolicy];
    NSString *text = _settings.tool == XSToolLasso ? @"Auswählen mit einem Finger – zwei Finger scrollen" : XSInputPolicy.shared.fingerWrites ? @"Finger zeichnen – zwei Finger scrollen"
                                                       : @"Nur der Apple Pencil zeichnet – Finger scrollen";
    [self showHUD:text];
}

- (void)palette:(XSToolPalette *)palette choseColor:(UIColor *)color {
    id<XSEditorTool> tool = self.tool;
    if (![tool isKindOfClass:XSLassoTool.class]) return;
    XSLassoTool *lasso = (XSLassoTool *)tool;
    if (lasso.hasSelection) [lasso recolor:color];
    else [self showHUD:@"Erst mit dem Lasso auswählen – dann färbt die Farbe die Auswahl um"];
}

- (void)paletteUndo:(XSToolPalette *)palette { [self undo]; }
- (void)paletteRedo:(XSToolPalette *)palette { [self redo]; }

@end

@implementation XSEditorViewController (ModesToast)

// Toasts (sync messages, "kein Bild") stay above the compact palette while light editing shows it.
- (nullable UIView *)toastAvoidedView { return _compactPalette.hidden ? nil : _compactPalette; }

@end
