#include "XSPageRenderer.h"

#include "xournal/base/Text.h"

#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>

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

        // A PDF page into the box (0, 0, w, h) of page units, y down: its crop box, turned by /Rotate, scaled to fit.
        void DrawPdfPage(CGContextRef ctx, CGPDFPageRef pdfPage, double w, double h)
        {
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, 0, h);
            CGContextScaleCTM(ctx, 1, -1);
            CGAffineTransform t = CGPDFPageGetDrawingTransform(pdfPage, kCGPDFCropBox, CGRectMake(0, 0, w, h), 0, true);
            CGRect box = CGPDFPageGetBoxRect(pdfPage, kCGPDFCropBox);
            int rotation = CGPDFPageGetRotationAngle(pdfPage);
            double bw = rotation % 180 ? box.size.height : box.size.width, bh = rotation % 180 ? box.size.width : box.size.height;
            // GetDrawingTransform never scales up; scale it to fill the page as Xournal does
            double s = std::min(w / bw, h / bh);
            if (s > 1)
            {
                CGContextScaleCTM(ctx, s, s);
                t = CGPDFPageGetDrawingTransform(pdfPage, kCGPDFCropBox, CGRectMake(0, 0, w / s, h / s), 0, true);
            }
            CGContextConcatCTM(ctx, t);
            CGContextClipToRect(ctx, box);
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
            NSString* name = FontName(t);
            CTFontSymbolicTraits traits = (t.bold ? kCTFontTraitBold : 0) | (t.italic ? kCTFontTraitItalic : 0);
            CTFontRef plain = CTFontCreateWithName((__bridge CFStringRef)name, t.size, nullptr);
            CTFontRef font = traits ? CTFontCreateCopyWithSymbolicTraits(plain, t.size, nullptr, traits, traits) : nullptr;
            if (!font) font = (CTFontRef)CFRetain(plain);
            CFRelease(plain);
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
        for (auto const& p : page.pictures)
        {
            if (Intersects(p.bounds, clip)) DrawPicture(ctx, p);
        }
        for (auto const& s : page.strokes)
        {
            if (Intersects(StrokeBounds(s), clip)) DrawStroke(ctx, s);
        }
        for (auto const& t : page.texts) DrawText(ctx, t);
        CGContextRestoreGState(ctx);
    }
}
