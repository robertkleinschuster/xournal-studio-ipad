// XSEditorViewController - one document: its pages one below the other in a scroll view (fingers pan and pinch,
// the Apple Pencil writes), the tool palette, undo/redo, the page indicator. Only the pages in sight have views.
//
// Size classes decide what it offers: regular width (iPad) writes; compact width (iPhone, narrow split view) is the
// viewer - the same view without the palette, ready for light editing later (XSEditorViewController.editable).
#import <UIKit/UIKit.h>

@class XSDocument;

NS_ASSUME_NONNULL_BEGIN

@interface XSEditorViewController : UIViewController
- (instancetype)initWithDocument:(XSDocument *)document;
@property (nonatomic, readonly) XSDocument *document;
@end

NS_ASSUME_NONNULL_END
