#import "XSColorPalette+Core.h"
// XSDocument's pictures: a picture put on a page (import, paste, drag and drop) and a new note made of a picture.
// Pictures are written as upstream writes them: <image> with left/top/right/bottom and the encoded data (base64).
#import "XSDocument+Internal.h"

#import "XSPdfPlacement.h"

#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include "xournal/io/DocumentFile.h"
#include "xournal/io/XmlText.h"
#include "xournal/model/XoppClip.h"
#include "xournal/model/XoppFormat.h"
#include "xournal/model/XoppImage.h"

#include <span>

using namespace xournal;

static std::span<std::uint8_t const> Bytes(NSData *data) {
    return {static_cast<std::uint8_t const *>(data.bytes), data.length};
}

@implementation XSDocument (Pictures)

+ (BOOL)createNoteAt:(NSURL *)url withPicture:(NSData *)data pixelSize:(CGSize)pixels error:(NSError **)error {
    if (pixels.width <= 0 || pixels.height <= 0) {
        if (error) *error = [NSError errorWithDomain:@"XournalStudio" code:4
                                            userInfo:@{NSLocalizedDescriptionKey: @"Das Bild lässt sich nicht lesen."}];
        return NO;
    }
    bool landscape = pixels.width > pixels.height;
    double boxW = landscape ? XoppFormat::A4Height : XoppFormat::A4Width, boxH = landscape ? XoppFormat::A4Width : XoppFormat::A4Height;
    double scale = std::min(boxW / pixels.width, boxH / pixels.height);
    double w = pixels.width * scale, h = pixels.height * scale;
    auto doc = XoppDocument::CreateNew();
    auto page = XmlElement::Make(L"page", {{L"width", XoppFormat::FormatShortest(w)}, {L"height", XoppFormat::FormatShortest(h)}});
    page->Append(Background::Solid(L"plain"));
    page->Append(XmlElement::Make(L"layer"));
    auto xopp = XoppPage::FromXml(page);
    xopp->AddToTopLayer({XoppImage::Create({0, 0, w, h}, Bytes(data), (int)pixels.width, (int)pixels.height)});
    doc->Pages() = {xopp};
    try {
        XSSetDefaultPalette(doc->Root());
        io::DocumentFile::Save(*doc, std::filesystem::path(url.fileSystemRepresentation));
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = [NSError errorWithDomain:@"XournalStudio" code:1
                                            userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:e.what()] ?: @"Fehler"}];
        return NO;
    }
}

- (void)addPicture:(NSData *)data pixelSize:(CGSize)pixels bounds:(CGRect)bounds toPage:(NSInteger)index {
    if (index < 0 || index >= self.pageCount || pixels.width <= 0 || pixels.height <= 0) return;
    auto element = XoppImage::Create({bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height}, Bytes(data),
                                     (int)pixels.width, (int)pixels.height);
    [self.undoManager beginUndoGrouping];
    [self putPictures:{element} onPage:[self idOfPage:index] bounds:bounds];
    [self.undoManager setActionName:@"Bild einfügen"];
    [self.undoManager endUndoGrouping];
}

- (void)putPictures:(std::vector<XmlElementPtr>)images onPage:(uint64_t)pageID bounds:(CGRect)bounds {
    NSInteger index = [self indexOfPageID:pageID];
    if (index == NSNotFound) return;
    _doc->Pages()[(size_t)index]->Images().Add(images);
    __weak XSDocument *weakSelf = self;
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        [weakSelf takePictures:images fromPage:pageID bounds:bounds];
    }];
    [self pageChanged:index rect:bounds added:NO];
}

- (void)takePictures:(std::vector<XmlElementPtr>)images fromPage:(uint64_t)pageID bounds:(CGRect)bounds {
    NSInteger index = [self indexOfPageID:pageID];
    if (index == NSNotFound) return;
    auto places = _doc->Pages()[(size_t)index]->Images().Remove(images);
    for (auto const &e : images) _pictures.erase(e.get());
    __weak XSDocument *weakSelf = self;
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:pageID];
        if (now == NSNotFound) return;
        s->_doc->Pages()[(size_t)now]->Images().Restore(places);
        [s pageChanged:now rect:bounds added:NO];
        [s.undoManager registerUndoWithTarget:s handler:^(XSDocument *t) { [t takePictures:images fromPage:pageID bounds:bounds]; }];
    }];
    [self pageChanged:index rect:bounds added:NO];
}

static const CGFloat kAreaPixelsPerUnit = 4;   // about 290 dpi: sharp when pasted at its size
static const CGFloat kAreaMaxPixels = 4096;

- (NSData *)clipOfPdfArea:(CGRect)rect onPage:(NSInteger)index png:(NSData **)png {
    if (index < 0 || index >= self.pageCount || !self.pdf) return nil;
    NSInteger pdfPage = [self pdfPageOfPage:index];
    if (pdfPage < 0 || pdfPage >= self.pdfPageCount) return nil;
    CGSize size = [self sizeOfPage:index];
    rect = CGRectIntersection(CGRectStandardize(rect), CGRectMake(0, 0, size.width, size.height));
    if (CGRectIsEmpty(rect) || rect.size.width < 1 || rect.size.height < 1) return nil;
    CGFloat ppu = MIN(kAreaPixelsPerUnit, kAreaMaxPixels / MAX(rect.size.width, rect.size.height));
    size_t w = (size_t)ceil(rect.size.width * ppu), h = (size_t)ceil(rect.size.height * ppu);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, w, h, 8, 0, rgb, (uint32_t)kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(rgb);
    if (!ctx) return nil;
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);   // the PDF's paper
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
    CGContextTranslateCTM(ctx, 0, h);            // page units, y down, the rectangle at the origin
    CGContextScaleCTM(ctx, ppu, -ppu);
    CGContextTranslateCTM(ctx, -rect.origin.x, -rect.origin.y);
    CGPDFPageRef page = CGPDFDocumentGetPage(self.pdf, (size_t)pdfPage + 1);
    CGContextConcatCTM(ctx, XSPdfPageTransform(page, size.width, size.height));
    CGContextClipToRect(ctx, CGPDFPageGetBoxRect(page, kCGPDFCropBox));
    CGContextDrawPDFPage(ctx, page);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!image) return nil;
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,
                                                                  (__bridge CFStringRef)UTTypePNG.identifier, 1, nullptr);
    BOOL ok = NO;
    if (dest) {
        CGImageDestinationAddImage(dest, image, nullptr);
        ok = CGImageDestinationFinalize(dest);
        CFRelease(dest);
    }
    CGImageRelease(image);
    if (!ok) return nil;
    if (png) *png = data;
    // a picture as Windows' "PDF-Bereich als Bild kopieren" pastes it: an upstream <image> of the rectangle's size
    xournal::Rect bounds{rect.origin.x, rect.origin.y, rect.size.width, rect.size.height};
    auto element = XoppImage::Create(bounds, Bytes(data), (int)w, (int)h);
    auto bytes = io::SerializeXml(*XoppClip::Create(bounds, {element}));
    return [NSData dataWithBytes:bytes.data() length:bytes.size()];
}

@end
