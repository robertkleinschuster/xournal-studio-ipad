// XSInsertPagesSheet - "Seiten aus PDF oder Notiz …": the library's PDFs and notes (the app's own list, searchable),
// then the chosen file's pages as thumbnails to tick; "Einfügen" hands them to XSDocument (insertPagesOf:...).
// docs/pdf.md
#import <UIKit/UIKit.h>

@class XSDocument;

NS_ASSUME_NONNULL_BEGIN

@interface XSInsertPagesSheet : NSObject
/// A sheet inserting into `document` so that the first page becomes page `index`; `done` (main thread) gets nil or why
/// nothing was inserted, after the sheet closed. Not called when cancelled.
+ (UIViewController *)sheetFor:(XSDocument *)document at:(NSInteger)index done:(void (^)(NSString *_Nullable error))done;
@end

NS_ASSUME_NONNULL_END
