// XSEditorViewController - one document: its pages one below the other in a scroll view (fingers pan and pinch,
// the Apple Pencil writes), the tool palette, undo/redo, the page indicator. Only the pages in sight have views.
// The page navigator, full screen, pictures and export live in its categories (XSEditorViewController+Private.h).
//
// Size classes decide what it offers: regular width (iPad) writes; compact width (iPhone, narrow split view) is the
// viewer - the same view without the palette, ready for light editing later (XSEditorViewController.editable).
#import <UIKit/UIKit.h>

@class XSDocument;

NS_ASSUME_NONNULL_BEGIN

@interface XSEditorViewController : UIViewController
- (instancetype)initWithDocument:(XSDocument *)document;
/// Opens the document at a page (a search hit).
- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page;
@property (nonatomic, readonly) XSDocument *document;
/// The page most in sight.
@property (nonatomic, readonly) NSInteger currentPage;
/// Scrolls so that the page's top is in sight.
- (void)goToPage:(NSInteger)index animated:(BOOL)animated;
@end

NS_ASSUME_NONNULL_END
