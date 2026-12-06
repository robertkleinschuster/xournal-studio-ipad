// XSPictureText - reads the text in a page's pictures on the device (XSTextRecognition: Vision, German and English),
// the fourth source of full-text search: every <image> of the page, bottom to top, decoded as the page draws it (the
// pixels as stored, no EXIF turn - what is read is what is seen) at most kMaxPixels on its long edge. <teximage>s are
// not read (typed formulas, copied PDF areas). Synchronous: call it on a background queue (XSSearchIndexer runs one
// page at a time at background priority, one picture at a time). Objective-C++ only.
#import <Foundation/Foundation.h>

#include "xournal/model/XoppPage.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSPictureText : NSObject
/// The text read in the page's pictures, one line per recognised line, picture after picture ("" when nothing
/// legible or no picture can be decoded); nil when recognition failed.
+ (nullable NSString *)textOfPage:(xournal::XoppPage const &)page;
@end

NS_ASSUME_NONNULL_END
