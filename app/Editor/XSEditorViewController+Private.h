// What the editor's files share: the main file (layout, tools), +Input (the Pencil, gestures, keyboard, Pencil double
// tap), +Pages (page navigator, go to page, full screen), +Pictures (pictures onto a page: Photos, Files, paste, drag
// and drop) and +Commands (the bars, export).
#import "XSEditorViewController.h"

#import "XSDocument.h"
#import "XSEditorTool.h"
#import "XSToolSettings.h"

@class XSDebugOverlay, XSPageView, XSToolPalette, XSPageNavigator, XSPicturePicker;

NS_ASSUME_NONNULL_BEGIN

/// The scroll view's content: routes Apple Pencil touches to the editor (fingers belong to the scroll view).
@interface XSDocumentView : UIView
@property (nonatomic, weak) XSEditorViewController *editor;
@end

@interface XSEditorViewController () <XSEditorHost> {
  @package
    UIScrollView *_scroll;
    XSDocumentView *_content;
    UIView *_overlay;              // above the pages, not zoomed: the tools' chrome (XSEditorHost.overlayView)
    XSToolPalette *_palette;
    XSToolSettings *_settings;
    NSMutableDictionary<NSNumber *, id<XSEditorTool>> *_tools;   // made when first used
    XSDebugOverlay *_debugOverlay;
    __weak UITouch *_pencilTouch;  // the Pencil touch routed to the tool (one at a time)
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
}
/// Writing is offered in regular width; compact width is the viewer.
- (BOOL)editable;
/// Lays the pages out again (pages inserted, removed, moved; the width changed).
- (void)relayout;
- (void)updateUndo;
/// The page's frame in the scroll view's content at the current zoom.
- (CGRect)frameOfPage:(NSInteger)index;
/// The current tool (nil in compact width: the viewer).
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

@interface XSEditorViewController (Input) <UIPencilInteractionDelegate, UIGestureRecognizerDelegate>
- (void)installInput;
- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event;
- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event;
- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled;
/// Forgets the Pencil touch in progress (the tool was finished under it).
- (void)resetPencil;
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

@interface XSEditorViewController (Commands)
/// The bar buttons for the size class.
- (void)configureBars;
- (void)shareNote:(UIBarButtonItem *)sender;
@end

NS_ASSUME_NONNULL_END
