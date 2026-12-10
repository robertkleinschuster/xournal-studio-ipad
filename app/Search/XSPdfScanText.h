// XSPdfScanText - the text of a PDF page without a text layer (a scan): the page drawn gray at about 300 dpi (at most
// 4096 px on the long edge) and read by Vision (XSTextRecognition), as pictures are. Synchronous: on the recognizer's
// queue (XSSearchIndexer), one page at a time.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSPdfScanText : NSObject
/// The page's text ("" when nothing legible or no such page); nil when recognition failed.
+ (nullable NSString *)textOfPage:(NSInteger)page inPDF:(NSURL *)pdf;
@end

NS_ASSUME_NONNULL_END
