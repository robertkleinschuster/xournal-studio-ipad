#import "XSPageRangeText.h"

#include "xournal/base/Text.h"
#include "xournal/model/PageRange.h"

NSIndexSet *XSParsePageRange(NSString *text, NSInteger pageCount) {
    auto pages = xournal::ParsePageRange(xournal::FromUtf8(text.UTF8String ?: ""), (int)pageCount);
    if (!pages) return nil;
    NSMutableIndexSet *set = [NSMutableIndexSet new];
    for (int p : *pages) [set addIndex:(NSUInteger)p];
    return set;
}
