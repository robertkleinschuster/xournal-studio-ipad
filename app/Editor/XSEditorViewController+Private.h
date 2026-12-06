// What the editor's files share: the main file (layout, writing), +Pages (page navigator, go to page, full screen),
// +Pictures (pictures onto a page: Photos, Files, paste, drag and drop) and +Commands (the bars, export).
#import "XSEditorViewController.h"

#import "XSDocument.h"

@class XSDocumentView, XSPageView, XSToolPalette, XSPageNavigator, XSPicturePicker;

@interface XSEditorViewController () {
  @package
    UIScrollView *_scroll;
    XSDocumentView *_content;
    XSToolPalette *_palette;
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
@end

@interface XSEditorViewController (Commands)
/// The bar buttons for the size class.
- (void)configureBars;
- (void)shareNote:(UIBarButtonItem *)sender;
@end
