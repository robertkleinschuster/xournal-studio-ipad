// XSPdfBackground - what a note's background PDF holds beyond its drawing, read with PDFKit: the outline (table of
// contents), links and the text to select. Points and rectangles are in page units of the note's page that shows the
// PDF page (XSPdfPlacement: crop box, /Rotate, scaled to fit), so the editor never sees PDF coordinates. docs/pdf.md
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// An entry of the outline: its title, the PDF page it goes to (0-based, -1: none) and its entries.
@interface XSPdfOutlineItem : NSObject
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSInteger pdfPage;
@property (nonatomic, readonly) NSArray<XSPdfOutlineItem *> *children;
@end

/// A link: to a web address (url) or to a page of the same PDF (pdfPage, 0-based; -1: none).
@interface XSPdfLink : NSObject
@property (nonatomic, readonly, nullable) NSURL *url;
@property (nonatomic, readonly) NSInteger pdfPage;
@property (nonatomic, readonly) CGRect bounds;   // page units
@end

/// Selected text of one PDF page: the string and its lines' rectangles (page units).
@interface XSPdfText : NSObject
@property (nonatomic, readonly) NSString *string;
@property (nonatomic, readonly) NSArray<NSValue *> *rects;
/// Rectangles to mark that are not the PDF's (a search hit in a typed text).
+ (instancetype)textWithString:(NSString *)string rects:(NSArray<NSValue *> *)rects;
@end

/// The match `range` of `text` with up to 30 characters on each side, whitespace runs as one space, "…" where the
/// text goes on - what a hit list shows.
FOUNDATION_EXTERN NSString *XSSearchContext(NSString *text, NSRange range);

/// How a search compares: case, diacritics and width ignored.
FOUNDATION_EXTERN NSStringCompareOptions const XSSearchOptions;

@interface XSPdfBackground : NSObject

/// nil when the file cannot be read (missing, damaged, locked).
+ (nullable instancetype)backgroundWithURL:(NSURL *)url;

/// The outline's top entries (empty: the PDF has none).
@property (nonatomic, readonly) NSArray<XSPdfOutlineItem *> *outline;

/// The link under a point of the note's page (w x h page units) that shows PDF page `pdfPage`; nil: none there.
- (nullable XSPdfLink *)linkAt:(CGPoint)point pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size;
/// The word under a point (nil: no text there).
- (nullable XSPdfText *)wordAt:(CGPoint)point pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size;
/// The text between two points in reading order (from the start of the word under `from`); nil: none.
- (nullable XSPdfText *)textFrom:(CGPoint)from to:(CGPoint)to pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size;
/// The whole page's text (nil: none).
- (nullable XSPdfText *)textOfPdfPage:(NSInteger)pdfPage pageSize:(CGSize)size;
/// Every place `query` stands on the page (case, diacritics and width ignored, as the library's search): its lines'
/// rectangles, and as `string` the match with some text around it (XSSearchContext). Empty: none.
- (NSArray<XSPdfText *> *)find:(NSString *)query pdfPage:(NSInteger)pdfPage pageSize:(CGSize)size;

@end

NS_ASSUME_NONNULL_END
