// The core's page range (PageRange.h) for Objective-C: "1–3, 5" -> the 0-based pages, nil when it is no range of a
// document with that many pages.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSIndexSet *_Nullable XSParsePageRange(NSString *text, NSInteger pageCount);
NS_ASSUME_NONNULL_END
