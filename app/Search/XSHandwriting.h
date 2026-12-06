// XSHandwriting - reads a page's handwriting on the device (Vision, VNRecognizeTextRequest, German and English): the
// written strokes (not highlighters) are drawn black on white - shapes, not colors, are read - and recognised.
// Synchronous: call it on a background queue (XSSearchIndexer runs one page at a time at background priority).
// Objective-C++ only.
#import <Foundation/Foundation.h>

#include "xournal/model/XoppPage.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSHandwriting : NSObject
/// The page's recognised text, one line per recognised line ("" when nothing legible); nil when recognition failed
/// (then it is tried again another time).
+ (nullable NSString *)textOfPage:(xournal::XoppPage const &)page;
@end

NS_ASSUME_NONNULL_END
