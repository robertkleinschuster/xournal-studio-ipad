#import "XSPdfBackground.h"

#import "XSPdfPlacement.h"

#import <PDFKit/PDFKit.h>

@interface XSPdfOutlineItem ()
@property (nonatomic, readwrite) NSString *title;
@property (nonatomic, readwrite) NSInteger pdfPage;
@property (nonatomic, readwrite) NSArray<XSPdfOutlineItem *> *children;
@end
@implementation XSPdfOutlineItem
@end

@interface XSPdfLink ()
@property (nonatomic, readwrite, nullable) NSURL *url;
@property (nonatomic, readwrite) NSInteger pdfPage;
@property (nonatomic, readwrite) CGRect bounds;
@end
@implementation XSPdfLink
@end

@interface XSPdfText ()
@property (nonatomic, readwrite) NSString *string;
@property (nonatomic, readwrite) NSArray<NSValue *> *rects;
@end
@implementation XSPdfText
+ (instancetype)textWithString:(NSString *)string rects:(NSArray<NSValue *> *)rects {
    XSPdfText *t = [self new];
    t.string = string;
    t.rects = rects;
    return t;
}
@end

NSStringCompareOptions const XSSearchOptions = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch;

NSString *XSSearchContext(NSString *text, NSRange range) {
    const NSUInteger around = 30;
    NSUInteger from = range.location > around ? range.location - around : 0;
    NSUInteger to = MIN(text.length, NSMaxRange(range) + around);
    from = [text rangeOfComposedCharacterSequenceAtIndex:from].location;
    if (to < text.length) to = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:to]);
    NSString *part = [text substringWithRange:NSMakeRange(from, to - from)];
    NSArray *words = [part componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    part = [[words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]] componentsJoinedByString:@" "];
    return [NSString stringWithFormat:@"%@%@%@", from > 0 ? @"…" : @"", part, to < text.length ? @"…" : @""];
}

@implementation XSPdfBackground {
    PDFDocument *_pdf;
    NSArray<XSPdfOutlineItem *> *_outline;
}

+ (instancetype)backgroundWithURL:(NSURL *)url {
    PDFDocument *pdf = [[PDFDocument alloc] initWithURL:url];
    if (!pdf || pdf.isLocked || pdf.pageCount == 0) return nil;
    XSPdfBackground *b = [self new];
    b->_pdf = pdf;
    return b;
}

#pragma mark - Outline

- (NSInteger)indexOfDestination:(PDFDestination *)d {
    return d.page ? (NSInteger)[_pdf indexForPage:d.page] : -1;
}

- (NSInteger)pageOfAction:(PDFAction *)action {
    if ([action isKindOfClass:PDFActionGoTo.class]) return [self indexOfDestination:((PDFActionGoTo *)action).destination];
    return -1;
}

- (NSArray<XSPdfOutlineItem *> *)itemsOf:(PDFOutline *)node depth:(int)depth {
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < node.numberOfChildren; i++) {
        PDFOutline *child = [node childAtIndex:i];
        XSPdfOutlineItem *item = [XSPdfOutlineItem new];
        item.title = [child.label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
        item.pdfPage = child.destination ? [self indexOfDestination:child.destination] : [self pageOfAction:child.action];
        // a damaged outline can be a cycle: depth bounded
        item.children = depth < 16 ? [self itemsOf:child depth:depth + 1] : @[];
        if (item.title.length || item.children.count) [items addObject:item];
    }
    return items;
}

- (NSArray<XSPdfOutlineItem *> *)outline {
    if (!_outline) _outline = _pdf.outlineRoot ? [self itemsOf:_pdf.outlineRoot depth:0] : @[];
    return _outline;
}

#pragma mark - Page units

- (PDFPage *)page:(NSInteger)index {
    return index >= 0 && index < (NSInteger)_pdf.pageCount ? [_pdf pageAtIndex:(NSUInteger)index] : nil;
}

static CGAffineTransform ToPage(PDFPage *page, CGSize size) {
    return XSPdfPageTransform(page.pageRef, size.width, size.height);
}

static CGPoint ToPdf(PDFPage *page, CGSize size, CGPoint p) {
    return CGPointApplyAffineTransform(p, CGAffineTransformInvert(ToPage(page, size)));
}

- (XSPdfText *)textOf:(PDFSelection *)selection page:(PDFPage *)page size:(CGSize)size {
    NSString *string = selection.string;
    if (!string.length) return nil;
    NSMutableArray *rects = [NSMutableArray array];
    CGAffineTransform t = ToPage(page, size);
    for (PDFSelection *line in selection.selectionsByLine) {
        CGRect r = [line boundsForPage:page];
        if (!CGRectIsEmpty(r)) [rects addObject:[NSValue valueWithCGRect:CGRectApplyAffineTransform(r, t)]];
    }
    XSPdfText *text = [XSPdfText new];
    text.string = string;
    text.rects = rects;
    return text;
}

#pragma mark - Links

- (XSPdfLink *)linkAt:(CGPoint)point pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size {
    PDFPage *page = [self page:pdfPage];
    if (!page || !page.pageRef) return nil;
    CGPoint p = ToPdf(page, size, point);
    // a finger is not a cursor: a link within a few points counts (PDF units, about the page's)
    const CGFloat slop = 4;
    for (PDFAnnotation *a in page.annotations.reverseObjectEnumerator) {
        if (![a.type isEqualToString:PDFAnnotationSubtypeLink]) continue;
        if (!CGRectContainsPoint(CGRectInset(a.bounds, -slop, -slop), p)) continue;
        XSPdfLink *link = [XSPdfLink new];
        link.pdfPage = -1;
        if (a.URL) link.url = a.URL;
        else if ([a.action isKindOfClass:PDFActionURL.class]) link.url = ((PDFActionURL *)a.action).URL;
        else if (a.destination) link.pdfPage = [self indexOfDestination:a.destination];
        else link.pdfPage = [self pageOfAction:a.action];
        if (!link.url && link.pdfPage < 0) continue;
        link.bounds = CGRectApplyAffineTransform(a.bounds, ToPage(page, size));
        return link;
    }
    return nil;
}

#pragma mark - Text

- (XSPdfText *)wordAt:(CGPoint)point pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size {
    PDFPage *page = [self page:pdfPage];
    if (!page || !page.pageRef) return nil;
    CGPoint p = ToPdf(page, size, point);
    // only text under the finger: selectionForWordAtPoint takes the nearest word anywhere
    NSInteger i = [page characterIndexAtPoint:p];
    if (i < 0) return nil;
    PDFSelection *word = [page selectionForWordAtPoint:p];
    return word ? [self textOf:word page:page size:size] : nil;
}

- (XSPdfText *)textFrom:(CGPoint)from to:(CGPoint)to pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size {
    PDFPage *page = [self page:pdfPage];
    if (!page || !page.pageRef) return nil;
    CGPoint a = ToPdf(page, size, from), b = ToPdf(page, size, to);
    PDFSelection *s = [page selectionFromPoint:a toPoint:b];
    PDFSelection *word = [page selectionForWordAtPoint:a];
    if (word && s) [s addSelection:word];
    else if (word) s = word;
    return s ? [self textOf:s page:page size:size] : nil;
}

- (NSArray<XSPdfText *> *)find:(NSString *)query pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size {
    PDFPage *page = [self page:pdfPage];
    NSString *string = page.string;
    if (!page || !page.pageRef || !query.length || !string.length) return @[];
    NSMutableArray *found = [NSMutableArray new];
    NSRange rest = NSMakeRange(0, string.length);
    while (rest.length) {
        NSRange r = [string rangeOfString:query options:XSSearchOptions range:rest];
        if (r.location == NSNotFound) break;
        PDFSelection *s = [page selectionForRange:r];
        XSPdfText *text = s ? [self textOf:s page:page size:size] : nil;
        if (text) {
            text.string = XSSearchContext(string, r);
            [found addObject:text];
        }
        rest = NSMakeRange(NSMaxRange(r), string.length - NSMaxRange(r));
        if (found.count >= 200) break;   // a page full of one word: enough to show
    }
    return found;
}

- (XSPdfText *)textOfPdfPage:(NSInteger)pdfPage pageSize:(CGSize)size {
    PDFPage *page = [self page:pdfPage];
    if (!page || !page.pageRef) return nil;
    PDFSelection *all = [page selectionForRange:NSMakeRange(0, (NSUInteger)page.numberOfCharacters)];
    return all ? [self textOf:all page:page size:size] : nil;
}

@end
