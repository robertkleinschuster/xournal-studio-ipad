#import "XSHandwriting.h"

#import "XSTextRecognition.h"

#include "XSPageRenderer.h"

#include "xournal/model/Strokes.h"

static const CGFloat kPixelsPerUnit = 2;    // a 5 mm letter is ~28 px high: well inside what Vision reads
static const CGFloat kMaxPixels = 4096;

@implementation XSHandwriting

// The written strokes, black on white, in a gray bitmap.
+ (CGImageRef)copyInkOf:(xournal::XoppPage const &)page CF_RETURNS_RETAINED {
    double w = page.Width(), h = page.Height();
    if (w <= 0 || h <= 0) return nullptr;
    CGFloat scale = MIN(kPixelsPerUnit, kMaxPixels / MAX(w, h));
    size_t pw = (size_t)ceil(w * scale), ph = (size_t)ceil(h * scale);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, pw, ph, 8, 0, gray, (uint32_t)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx) return nullptr;
    CGContextSetGrayFillColor(ctx, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, pw, ph));
    CGContextTranslateCTM(ctx, 0, ph);
    CGContextScaleCTM(ctx, scale, -scale);
    for (auto const &layer : page.Layers()) {
        for (auto const &e : layer->Elements(L"stroke")) {
            if (e->AttributeOr(L"tool", L"pen") == L"highlighter") continue;
            auto shape = xournal::Strokes::ReadShape(*e);
            if (!shape) continue;
            shape->color = xournal::Colors::Black;
            if (shape->fill >= 0) shape->fill = 255;
            xs::DrawStroke(ctx, *shape);
        }
    }
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return image;
}

+ (nullable NSString *)textOfPage:(xournal::XoppPage const &)page {
    CGImageRef image = [self copyInkOf:page];
    if (!image) return @"";
    NSString *text = XSRecognizeText(image);
    CGImageRelease(image);
    return text;
}

@end
