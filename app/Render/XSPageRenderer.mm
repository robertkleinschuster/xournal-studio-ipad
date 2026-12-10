#include "XSPageRenderer.h"
#include "XSPdfPlacement.h"

#include "xournal/base/Text.h"
#include "xournal/pdf/PdfAnnotations.h"

#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import <Foundation/Foundation.h>

#include <algorithm>
#include <cmath>

using namespace xournal;

namespace xs
{
    namespace
    {
        CGColorRef MakeColor(Color c, double alphaOverride = -1)
        {
            CGFloat comps[4] = { c.r / 255.0, c.g / 255.0, c.b / 255.0, alphaOverride >= 0 ? alphaOverride : c.a / 255.0 };
            static CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
            return CGColorCreate(rgb, comps);
        }

        void SetStroke(CGContextRef ctx, Color c)
        {
            CGColorRef color = MakeColor(c);
            CGContextSetStrokeColorWithColor(ctx, color);
            CGColorRelease(color);
        }

        void SetFill(CGContextRef ctx, Color c, double alpha = -1)
        {
            CGColorRef color = MakeColor(c, alpha);
            CGContextSetFillColorWithColor(ctx, color);
            CGColorRelease(color);
        }

        bool Intersects(xournal::Rect r, CGRect clip) { return CGRectIntersectsRect(CGRectMake(r.x, r.y, r.width, r.height), clip); }

        void DrawRulings(CGContextRef ctx, PageRender const& page)
        {
            for (auto const& ruling : page.rulings)
            {
                SetStroke(ctx, ruling.color);
                SetFill(ctx, ruling.color);
                CGContextSetLineWidth(ctx, ruling.width);
                CGContextSetLineCap(ctx, kCGLineCapButt);
                for (auto const& [a, b] : ruling.lines)
                {
                    CGContextMoveToPoint(ctx, a.x, a.y);
                    CGContextAddLineToPoint(ctx, b.x, b.y);
                }
                CGContextStrokePath(ctx);
                for (auto const& d : ruling.dots)
                {
                    CGContextAddEllipseInRect(ctx, CGRectMake(d.x - ruling.width / 2, d.y - ruling.width / 2, ruling.width, ruling.width));
                }
                CGContextFillPath(ctx);
            }
        }

        // A PDF page into the box (0, 0, w, h) of page units, y down (XSPdfPageTransform), clipped to its crop box.
        void DrawPdfPage(CGContextRef ctx, CGPDFPageRef pdfPage, double w, double h)
        {
            CGContextSaveGState(ctx);
            CGContextConcatCTM(ctx, XSPdfPageTransform(pdfPage, w, h));
            CGContextClipToRect(ctx, CGPDFPageGetBoxRect(pdfPage, kCGPDFCropBox));
            CGContextDrawPDFPage(ctx, pdfPage);
            CGContextRestoreGState(ctx);
        }

        void DrawPicture(CGContextRef ctx, PlacedPicture const& p)
        {
            Matrix const& m = p.placement.transform;
            double w = p.placement.size.width, h = p.placement.size.height;
            if (w <= 0 || h <= 0)
            {
                return;
            }
            CGContextSaveGState(ctx);
            CGContextConcatCTM(ctx, CGAffineTransformMake(m.m11, m.m12, m.m21, m.m22, m.m31, m.m32));
            if (p.picture->image)
            {
                CGContextTranslateCTM(ctx, 0, h); // CGContextDrawImage draws y up
                CGContextScaleCTM(ctx, 1, -1);
                CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
                CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), p.picture->image);
            }
            else if (p.picture->pdf && CGPDFDocumentGetNumberOfPages(p.picture->pdf) > 0)
            {
                DrawPdfPage(ctx, CGPDFDocumentGetPage(p.picture->pdf, 1), w, h);
            }
            CGContextRestoreGState(ctx);
        }

        CGLineCap CapOf(StrokeCap cap)
        {
            switch (cap)
            {
            case StrokeCap::Butt: return kCGLineCapButt;
            case StrokeCap::Square: return kCGLineCapSquare;
            default: return kCGLineCapRound;
            }
        }

        // Pango font families as Xournal++ writes them, to iOS fonts.
        NSString* FontName(XoppText const& t)
        {
            std::wstring family = t.family;
            for (auto& c : family) c = static_cast<wchar_t>(towlower(c));
            NSString* base = family == L"serif" ? @"Times New Roman"
                : family == L"monospace" || family == L"mono" ? @"Courier"
                : family == L"sans" || family == L"sans-serif" || family.empty() ? @"Helvetica"
                : [NSString stringWithUTF8String:ToUtf8(t.family).c_str()];
            return base;
        }

        void DrawText(CGContextRef ctx, XoppText const& t)
        {
            CTFontRef font = CreateFont(t);
            CGColorRef color = MakeColor(t.color);
            NSDictionary* attributes = @{ (id)kCTFontAttributeName: (__bridge id)font, (id)kCTForegroundColorAttributeName: (__bridge id)color };
            CGContextSaveGState(ctx);
            Matrix const& m = t.transform;
            CGContextConcatCTM(ctx, CGAffineTransformMake(m.m11, m.m12, m.m21, m.m22, m.m31, m.m32));
            CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1, -1)); // glyphs upright in a y-down context
            double ascent = CTFontGetAscent(font), lineHeight = ascent + CTFontGetDescent(font) + CTFontGetLeading(font);
            double y = ascent;
            for (auto const& paragraph : t.Paragraphs())
            {
                NSString* text = [NSString stringWithUTF8String:ToUtf8(paragraph).c_str()] ?: @"";
                NSAttributedString* line = [[NSAttributedString alloc] initWithString:text attributes:attributes];
                CTLineRef ct = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)line);
                CGContextSetTextPosition(ctx, 0, y);
                CTLineDraw(ct, ctx);
                CFRelease(ct);
                y += lineHeight;
            }
            CGContextRestoreGState(ctx);
            CGColorRelease(color);
            CFRelease(font);
        }
    }

    CTFontRef CreateFont(XoppText const& t)
    {
        NSString* name = FontName(t);
        CTFontSymbolicTraits traits = (t.bold ? kCTFontTraitBold : 0) | (t.italic ? kCTFontTraitItalic : 0);
        CTFontRef plain = CTFontCreateWithName((__bridge CFStringRef)name, t.size, nullptr);
        CTFontRef font = traits ? CTFontCreateCopyWithSymbolicTraits(plain, t.size, nullptr, traits, traits) : nullptr;
        if (!font) font = (CTFontRef)CFRetain(plain);
        CFRelease(plain);
        return font;
    }

    xournal::Rect MeasureText(XoppText const& t)
    {
        CTFontRef font = CreateFont(t);
        NSDictionary* attributes = @{ (id)kCTFontAttributeName: (__bridge id)font };
        double width = 0;
        auto paragraphs = t.Paragraphs();
        for (auto const& paragraph : paragraphs)
        {
            NSString* text = [NSString stringWithUTF8String:ToUtf8(paragraph).c_str()] ?: @"";
            CTLineRef line = CTLineCreateWithAttributedString(
                (__bridge CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text attributes:attributes]);
            width = std::max(width, CTLineGetTypographicBounds(line, nullptr, nullptr, nullptr));
            CFRelease(line);
        }
        double lineHeight = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font);
        CFRelease(font);
        double height = lineHeight * static_cast<double>(paragraphs.size());
        // the box placed by the text's transform (axis-aligned around a turned one)
        Matrix const& m = t.transform;
        xournal::Point corners[] = { m.Apply({ 0, 0 }), m.Apply({ width, 0 }), m.Apply({ width, height }), m.Apply({ 0, height }) };
        double left = corners[0].x, right = left, top = corners[0].y, bottom = top;
        for (xournal::Point c : corners)
        {
            left = std::min(left, c.x), right = std::max(right, c.x), top = std::min(top, c.y), bottom = std::max(bottom, c.y);
        }
        return { left, top, right - left, bottom - top };
    }

    void DrawStroke(CGContextRef ctx, StrokeShape const& s)
    {
        CGContextSetLineJoin(ctx, kCGLineJoinRound);
        CGContextSetLineCap(ctx, CapOf(s.cap));
        SetStroke(ctx, s.color);
        for (auto const& part : s.Parts())
        {
            if (auto const* fill = std::get_if<StrokeFill>(&part))
            {
                if (fill->points.size() < 3) continue;
                CGContextMoveToPoint(ctx, fill->points[0].x, fill->points[0].y);
                for (size_t i = 1; i < fill->points.size(); i++) CGContextAddLineToPoint(ctx, fill->points[i].x, fill->points[i].y);
                CGContextClosePath(ctx);
                SetFill(ctx, s.color, (s.fill < 0 ? 255 : s.fill) / 255.0);
                CGContextFillPath(ctx);
            }
            else if (auto const* dot = std::get_if<StrokeDot>(&part))
            {
                SetFill(ctx, s.color);
                CGRect r = CGRectMake(dot->center.x - dot->size / 2, dot->center.y - dot->size / 2, dot->size, dot->size);
                if (dot->square) CGContextFillRect(ctx, r);
                else CGContextFillEllipseInRect(ctx, r);
            }
            else if (auto const* line = std::get_if<StrokeLine>(&part))
            {
                if (line->points.size() < 2 || line->width <= 0) continue;
                CGContextSetLineWidth(ctx, line->width);
                if (auto dashes = s.DashesFor(line->width))
                {
                    std::vector<CGFloat> lengths;
                    for (double d : *dashes) lengths.push_back(d * line->width);
                    CGContextSetLineDash(ctx, line->dashOffset, lengths.data(), lengths.size());
                }
                else
                {
                    CGContextSetLineDash(ctx, 0, nullptr, 0);
                }
                CGContextMoveToPoint(ctx, line->points[0].x, line->points[0].y);
                for (size_t i = 1; i < line->points.size(); i++) CGContextAddLineToPoint(ctx, line->points[i].x, line->points[i].y);
                CGContextStrokePath(ctx);
            }
        }
        CGContextSetLineDash(ctx, 0, nullptr, 0);
    }

    CGPDFDocumentRef OpenPdfForDrawing(std::filesystem::path const &file)
    {
        if (auto drawn = xournal::pdf::WithAnnotationsDrawn(file)) {
            CFDataRef data = CFDataCreate(nullptr, drawn->data(), (CFIndex)drawn->size());
            CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
            CGPDFDocumentRef doc = CGPDFDocumentCreateWithProvider(provider);
            CGDataProviderRelease(provider);
            CFRelease(data);
            if (doc) return doc;
        }
        CFURLRef url = CFURLCreateFromFileSystemRepresentation(nullptr, reinterpret_cast<UInt8 const *>(file.c_str()),
                                                               (CFIndex)file.native().size(), false);
        if (!url) return nullptr;
        CGPDFDocumentRef doc = CGPDFDocumentCreateWithURL(url);
        CFRelease(url);
        return doc;
    }

    std::shared_ptr<Picture> DecodePicture(std::span<std::uint8_t const> data)
    {
        auto picture = std::make_shared<Picture>();
        if (data.empty()) return picture;
        CFDataRef cf = CFDataCreate(nullptr, data.data(), static_cast<CFIndex>(data.size()));
        if (xournal::XoppImage::IsPdf(data)) {
            CGDataProviderRef provider = CGDataProviderCreateWithCFData(cf);
            picture->pdf = CGPDFDocumentCreateWithProvider(provider);
            CGDataProviderRelease(provider);
        } else if (CGImageSourceRef source = CGImageSourceCreateWithData(cf, nullptr)) {
            picture->image = CGImageSourceCreateImageAtIndex(source, 0, nullptr);
            CFRelease(source);
        }
        CFRelease(cf);
        return picture;
    }

    void DrawPage(CGContextRef ctx, PageRender const& page, CGPDFDocumentRef pdf, CGRect clip)
    {
        CGContextSaveGState(ctx);
        CGContextClipToRect(ctx, clip);
        SetFill(ctx, page.paper, 1);
        CGContextFillRect(ctx, CGRectMake(0, 0, page.width, page.height));
        if (page.pdfPage >= 0 && pdf && static_cast<size_t>(page.pdfPage) < CGPDFDocumentGetNumberOfPages(pdf))
        {
            DrawPdfPage(ctx, CGPDFDocumentGetPage(pdf, static_cast<size_t>(page.pdfPage) + 1), page.width, page.height);
        }
        DrawRulings(ctx, page);
        DrawContent(ctx, page, clip);
        CGContextRestoreGState(ctx);
    }

    void DrawContent(CGContextRef ctx, PageRender const& page, CGRect clip)
    {
        for (auto const& p : page.pictures)
        {
            if (Intersects(p.bounds, clip)) DrawPicture(ctx, p);
        }
        for (auto const& s : page.strokes)
        {
            if (Intersects(s.Bounds(), clip)) DrawStroke(ctx, s);
        }
        for (auto const& t : page.texts) DrawText(ctx, t);
    }
}
