// What the editor's files share: the main file (layout, tools), +Modes (size classes: the full editor, the compact
// viewer and its light editing; the palettes), +Input (the Pencil and writing fingers, palm rejection, gestures, hover,
// keyboard, Pencil double tap), +Pages (page navigator, go to page, full screen), +Pictures (pictures onto a page: Photos, Files, paste, drag
// and drop) and +Commands (the bars, export).
#import "XSEditorViewController.h"

#import "XSDocument.h"
#import "XSEditorTool.h"
#import "XSToolSettings.h"

@class XSRuler, XSProtractor;
@class XSDebugOverlay, XSHoverIndicator, XSPageView, XSToolPalette, XSPageNavigator, XSPicturePicker, XSPdfBackground,
    XSPdfLink, XSPdfSelectionView, XSViewHistory;

NS_ASSUME_NONNULL_BEGIN

/// The scroll view's content: routes Apple Pencil touches to the editor, and fingers when they write (XSInputPolicy);
/// otherwise fingers belong to the scroll view.
@interface XSDocumentView : UIView
@property (nonatomic, weak) XSEditorViewController *editor;
@end

@interface XSEditorViewController () <XSEditorHost> {
  @package
    UIScrollView *_scroll;
    XSDocumentView *_content;
    UIView *_overlay;              // above the pages, not zoomed: the tools' chrome (XSEditorHost.overlayView)
    XSToolPalette *_palette;         // regular width
    XSToolPalette *_compactPalette;  // compact width while editing (+Modes)
    BOOL _compactEditing;            // compact width: light editing instead of the viewer
    NSLayoutConstraint *_labelAtBottom, *_labelAbovePalette;
    XSToolSettings *_settings;
    NSMutableDictionary<NSNumber *, id<XSEditorTool>> *_tools;   // made when first used
    XSDebugOverlay *_debugOverlay;
    __weak UITouch *_writingTouch; // the touch routed to the tool (one at a time): the Pencil, or a writing finger
    BOOL _scrollHeld;              // the scroll view's gestures are off while the Pencil writes (a resting palm)
    XSHoverIndicator *_hover;      // where the hovering Pencil would write (Pencil hover: M2 iPads and later)
    UILabel *_hud;                 // a short confirmation in the middle (finger drawing, PDF links, copied text)
    UILabel *_pageLabel;
    NSMutableDictionary<NSNumber *, XSPageView *> *_pageViews;
    NSArray<NSValue *> *_frames;   // each page's frame in the content, zoom 1
    CGFloat _unit;                 // points per page unit at zoom 1
    CGFloat _laidOutWidth;
    NSInteger _currentPage;        // the page most in sight
    NSInteger _pendingPage;        // to show once laid out (opened at a page), -1: none
    UIBarButtonItem *_undo, *_redo;
    // page navigator and full screen (+Pages)
    XSPageNavigator *_navigator;
    BOOL _sidebarShown, _fullScreen;
    UIButton *_exitFullScreen;
    XSPicturePicker *_picturePicker; // while a picture is being chosen (+Pictures)
    // the background PDF (+Pdf): read once when first needed; the text selection while one is shown
    XSPdfBackground *_pdfBackground;
    BOOL _pdfLoaded;
    UILongPressGestureRecognizer *_pdfHold;
    UIEditMenuInteraction *_pdfMenu;
    XSPdfSelectionView *_pdfSelection;
    CGPoint _pdfAnchor;            // where the selection started (page units)
    uint64_t _pdfAnchorPage;
    XSProtractor *_protractor;     // while shown (Winkelmesser), exclusive with the ruler
    XSRuler *_ruler;               // while shown (Lineal)
    XSPdfSelectionView *_searchMark; // the chosen search hit, marked for a moment (+Search)
    XSViewHistory *_history;         // Zurück / Vorwärts over jumps (+Navigation)
    UIButton *_backButton;           // "Zurück zu Seite n" after a jump
    NSUInteger _backGeneration;
}
/// Lays the pages out again (pages inserted, removed, moved; the width changed).
- (void)relayout;
- (void)updateUndo;
/// Lineal: shown or put away (regular width).
- (void)toggleRuler;
@property (nonatomic, readonly) BOOL rulerShown;
- (void)toggleProtractor;
@property (nonatomic, readonly) BOOL protractorShown;
- (void)updateRulerScale;
/// The page's frame in the scroll view's content at the current zoom.
- (CGRect)frameOfPage:(NSInteger)index;
/// The current tool (nil in the viewer).
@property (nonatomic, readonly, nullable) id<XSEditorTool> tool;
/// Finishes what every tool has open (a text being written, a selection, a drag): before undo, sync, leaving, layout.
- (void)finishTool;
/// Finishes the current tool's work and makes `tool` current (the palette follows).
- (void)selectTool:(XSTool)tool;
- (void)undo;
- (void)redo;
/// The page view at a point of the scroll view's content (nil: none in sight there).
- (nullable XSPageView *)pageAtContentPoint:(CGPoint)point;
@end

@interface XSEditorViewController (Modes)
/// Regular width: the full editor (every tool, page editing, pictures, paste).
- (BOOL)regular;
- (BOOL)fullEditor;
/// Writing is possible: regular width, or compact width while editing.
- (BOOL)editable;
/// One finger edits now (selection preference for Auswählen, otherwise XSInputPolicy or compact editing).
- (BOOL)fingerWrites;
- (void)installPalettes;
- (void)applySizeClass;
- (void)setCompactEditing:(BOOL)on;
- (void)toggleCompactEditing;
- (CGFloat)paletteInset;
/// The navigation controller's content swipe back: off while writing is possible (on again when leaving).
- (void)updateContentPop;
@end

@interface XSEditorViewController (Input) <UIPencilInteractionDelegate, UIGestureRecognizerDelegate>
- (void)installInput;
/// A touch on the pages (from XSDocumentView): selection input preference applies to Pencil and finger; otherwise fingerWrites.
- (void)touchBegan:(UITouch *)touch event:(UIEvent *)event;
- (void)touchMoved:(UITouch *)touch event:(UIEvent *)event;
- (void)touchEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled;
/// Takes back an unfinished tool action when a finger becomes a gesture.
- (void)abandonWriting:(nullable UIEvent *)event;
/// Forgets the touch in progress (the tool was finished under it).
- (void)resetPencil;
/// Fingers scroll or write after the rule changed (XSInputPolicy, the mode).
- (void)applyInputPolicy;
/// Set the pan threshold before a new touch is delivered, using its initial location.
- (void)preparePanAtOverlayPoint:(CGPoint)point event:(nullable UIEvent *)event;
/// A short confirmation in the middle of the screen (also announced to VoiceOver).
- (void)showHUD:(NSString *)text;
@end

@interface XSEditorViewController (Pages)
/// The width the page navigator takes at the side (0: not shown as a sidebar).
- (CGFloat)sidebarWidth;
- (void)showNavigator;
- (void)toggleFullScreen;
- (void)layoutSidebar;
@end

@interface XSEditorViewController (Pictures)
- (void)setupPictureDrop;
- (UIMenu *)pictureMenu;
/// The clipboard's pictures onto the page in sight (the menu; Cmd-V when the clipboard holds no copy of this app's).
- (void)pastePictures;
@end

@interface XSEditorViewController (Pdf) <UIEditMenuInteractionDelegate>
- (void)installPdfInput;
/// "Inhaltsverzeichnis" when the background PDF has an outline (nil: none).
- (nullable UIBarButtonItem *)outlineItem;
/// The PDF link under a point of the content (nil: none) and following it.
- (nullable XSPdfLink *)pdfLinkAt:(CGPoint)contentPoint;
- (void)followPdfLink:(XSPdfLink *)link;
/// Whether a finger held here starts selecting PDF text (a word is under it, no Pencil is writing).
- (BOOL)pdfHoldShouldBeginAt:(CGPoint)contentPoint;
- (BOOL)hasPdfSelection;
- (void)clearPdfSelection;
@end

@interface XSEditorViewController (Tasks)
/// The bar's "Mehr" menu items: "Aufgabe zu dieser Seite …" (a task linked to the page in sight) and "Aufgaben" (the
/// note's task list; a linked page of this note is scrolled to, another note opens in its place). docs/tasks.md
- (NSArray<UIMenuElement *> *)taskMenuElements;
@end

@interface XSEditorViewController (Navigation)
/// A jump (a link, the outline, the navigator, a search hit, "Gehe zu Seite"): remembered for Zurück.
- (void)jumpToPage:(NSInteger)page;
- (void)goBack;
- (void)goForward;
/// The "Zurück zu Seite n" capsule hidden (its place is gone or taken).
- (void)updateBackButton;
/// Zurück / Vorwärts, Gehe zu Seite, Zoom - for the Mehr menu.
- (UIMenu *)viewMenu;
- (NSArray<UIKeyCommand *> *)navigationKeyCommands;
/// Zoomed out below the width: the pages in the middle.
- (void)centerContent;
/// The scroll view's left plus right safe-area insets (without the centering insets).
- (CGFloat)safeSideInsets;
@end

@interface XSEditorViewController (Search)
/// "In Notiz suchen" (the bar's magnifier, Cmd+F).
- (void)showNoteSearch:(nullable id)sender;
@end

@interface XSEditorViewController (Commands)
/// The bar buttons for the size class.
- (void)configureBars;
- (void)shareNote:(UIBarButtonItem *)sender;
@end

NS_ASSUME_NONNULL_END
