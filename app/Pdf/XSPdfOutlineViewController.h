// XSPdfOutlineViewController - the background PDF's outline (Inhaltsverzeichnis) as an expandable list; choosing an
// entry goes to the note's page that shows its PDF page. A popover on the iPad, a sheet on the iPhone.
#import <UIKit/UIKit.h>

@class XSPdfOutlineItem;

NS_ASSUME_NONNULL_BEGIN

@interface XSPdfOutlineViewController : UIViewController
/// `pageOf` gives the note's page (0-based) for a PDF page, NSNotFound when no page shows it; `go` goes there.
- (instancetype)initWithOutline:(NSArray<XSPdfOutlineItem *> *)outline pageOf:(NSInteger (^)(NSInteger pdfPage))pageOf
                              go:(void (^)(NSInteger page))go;
@end

NS_ASSUME_NONNULL_END
