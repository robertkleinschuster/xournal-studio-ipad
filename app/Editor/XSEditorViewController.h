// XSEditorViewController - one document: its pages one below the other in a scroll view (fingers pan and pinch,
// the Apple Pencil writes), the tool palette, undo/redo, the page indicator. Only the pages in sight have views.
// The page navigator, full screen, pictures and export live in its categories (XSEditorViewController+Private.h).
//
// Size classes decide what it offers (+Modes): regular width (iPad) is the full editor; compact width (iPhone, narrow
// Split View, Slide Over) is the viewer, with light editing ("Bearbeiten": pen, highlighter, eraser by finger).
#import <UIKit/UIKit.h>

@class XSDocument;

NS_ASSUME_NONNULL_BEGIN

@interface XSEditorViewController : UIViewController
- (instancetype)initWithDocument:(XSDocument *)document;
/// Opens the document at a page (a search hit).
- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page;
/// `editing`: in compact width it opens with light editing instead of the viewer (a quick note).
- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page editing:(BOOL)editing;
@property (nonatomic, readonly) XSDocument *document;
/// The page most in sight.
@property (nonatomic, readonly) NSInteger currentPage;
/// Scrolls so that the page's top is in sight.
- (void)goToPage:(NSInteger)index animated:(BOOL)animated;
/// The editor showing a note in any window (one note is open in one window at a time: its autosave and undo are one).
+ (nullable XSEditorViewController *)editorShowing:(NSURL *)note;
@end

NS_ASSUME_NONNULL_END
