#import "XSPdfScanText.h"

#import "XSPdfPlacement.h"
#import "XSTextRecognition.h"

static const CGFloat kPixelsPerPoint = 300.0 / 72;   // a scan's usual resolution
static const CGFloat kMaxPixels = 4096;

@implementation XSPdfScanText

+ (NSString *)textOfPage:(NSInteger)index inPDF:(NSURL *)url {
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)url);
    if (!pdf) return @"";
    NSString *text = @"";
    if (index >= 0 && (size_t)index < CGPDFDocumentGetNumberOfPages(pdf)) {
        CGPDFPageRef page = CGPDFDocumentGetPage(pdf, (size_t)index + 1);
        CGRect box = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
        int rotation = CGPDFPageGetRotationAngle(page);
        double w = rotation % 180 ? box.size.height : box.size.width, h = rotation % 180 ? box.size.width : box.size.height;
        if (w > 0 && h > 0) {
            CGFloat scale = MIN(kPixelsPerPoint, kMaxPixels / MAX(w, h));
            size_t pw = (size_t)ceil(w * scale), ph = (size_t)ceil(h * scale);
            CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
            CGContextRef ctx = CGBitmapContextCreate(nullptr, pw, ph, 8, 0, gray, (uint32_t)kCGImageAlphaNone);
            CGColorSpaceRelease(gray);
            if (ctx) {
                CGContextSetGrayFillColor(ctx, 1, 1);
                CGContextFillRect(ctx, CGRectMake(0, 0, pw, ph));
                // page units (y down) as the note draws the page, scaled to pixels
                CGContextTranslateCTM(ctx, 0, ph);
                CGContextScaleCTM(ctx, scale, -scale);
                CGContextConcatCTM(ctx, XSPdfPageTransform(page, w, h));
                CGContextClipToRect(ctx, box);
                CGContextDrawPDFPage(ctx, page);
                CGImageRef image = CGBitmapContextCreateImage(ctx);
                CGContextRelease(ctx);
                text = image ? XSRecognizeText(image) : @"";
                if (image) CGImageRelease(image);
            }
        }
    }
    CGPDFDocumentRelease(pdf);
    return text;
}

@end
