// The platform's part of core/pdf/PdfExport.h on iOS: pages described in the model's terms (the Windows app's
// ExportPage) drawn into a Core Graphics PDF by the editor's renderer (XSPageRenderer) - the same drawing as the screen,
// the thumbnails and the PDF export. Used by the iPad markup export (core/import IpadExport): the pages' backgrounds,
// and each standard annotation's appearance (one element alone on a transparent page).
//
// Backgrounds: paper and ruling (BackgroundRuling), the background PDF's page (Core Graphics draws it as a form, its
// own annotations left out - the Windows export flattens them in), a picture background stretched to the page. Paper
// with no opacity draws nothing (an appearance's transparent page).
#include "xournal/base/Error.h"
#include "xournal/io/Files.h"
#include "xournal/model/BackgroundRuling.h"
#include "xournal/pdf/PdfExport.h"

#include "XSPageRenderer.h"

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

#include <cerrno>
#include <map>

namespace xournal::pdf
{
    namespace
    {
        struct PdfFiles
        {
            std::map<std::filesystem::path, CGPDFDocumentRef> open;
            ~PdfFiles()
            {
                for (auto& [path, doc] : open) CGPDFDocumentRelease(doc);
            }
            CGPDFDocumentRef Of(std::filesystem::path const& file)
            {
                auto it = open.find(file);
                if (it != open.end()) return it->second;
                return open[file] = xs::OpenPdfForDrawing(file);   // its annotations drawn in, as on screen
            }
        };

        xs::PlacedPicture Placed(std::shared_ptr<xs::Picture> picture, XoppImage::Placement placement)
        {
            Rect natural{ 0, 0, placement.size.width, placement.size.height };
            return { std::move(picture), placement, XoppImage::Transform(natural, placement.transform) };
        }

        void DrawPageOf(CGContextRef ctx, ExportPage const& page, ExportResult& result, PdfFiles& files)
        {
            xs::PageRender render;
            render.width = page.width;
            render.height = page.height;
            CGPDFDocumentRef pdf = nullptr;
            bool transparent = false;
            if (auto const* solid = std::get_if<SolidBackground>(&page.background))
            {
                render.paper = solid->paper;
                transparent = solid->paper.a == 0;
                if (!transparent)
                {
                    render.rulings = BackgroundRuling::For(solid->style, solid->config ? &*solid->config : nullptr, solid->paper,
                        page.width, page.height);
                }
            }
            else if (auto const* file = std::get_if<PdfPageBackground>(&page.background))
            {
                pdf = files.Of(file->file);
                size_t count = pdf ? CGPDFDocumentGetNumberOfPages(pdf) : 0;
                if (count == 0) ++result.missingBackgrounds;
                else render.pdfPage = std::min(file->pageIndex, static_cast<int>(count) - 1); // beyond the last: the last
            }
            else if (auto const* picture = std::get_if<PictureBackground>(&page.background))
            {
                std::vector<std::uint8_t> bytes;
                try { bytes = io::Files::ReadAll(picture->file); } catch (std::exception const&) {}
                auto decoded = xs::DecodePicture(bytes);
                if (!decoded->image && !decoded->pdf) ++result.missingBackgrounds;
                else render.pictures.push_back(Placed(decoded, { { page.width, page.height }, Matrix{} }));
            }
            else
            {
                ++result.missingBackgrounds;
            }
            for (auto const& element : page.elements)
            {
                if (auto const* stroke = std::get_if<StrokeShape>(&element)) render.strokes.push_back(*stroke);
                else if (auto const* text = std::get_if<XoppText>(&element)) render.texts.push_back(*text);
                else if (auto const* p = std::get_if<Picture>(&element)) render.pictures.push_back(Placed(xs::DecodePicture(p->data), p->placement));
            }
            CGRect box = CGRectMake(0, 0, page.width, page.height);
            if (transparent) xs::DrawContent(ctx, render, box);
            else xs::DrawPage(ctx, render, pdf, box);
        }
    }

    std::vector<std::uint8_t> ExportToMemory(std::span<ExportPage const> pages, ExportResult& result, ExportOptions const& options)
    {
        CFMutableDataRef data = CFDataCreateMutable(nullptr, 0);
        CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(data);
        NSDictionary* info = @{ (id)kCGPDFContextCreator: [NSString stringWithUTF8String:options.producer.c_str()] ?: @"Xournal Studio" };
        CGContextRef ctx = CGPDFContextCreate(consumer, nullptr, (__bridge CFDictionaryRef)info);
        CGDataConsumerRelease(consumer);
        if (!ctx)
        {
            CFRelease(data);
            throw Error("pdf export: no PDF context", ENOMEM);
        }
        PdfFiles files;
        try
        {
            for (auto const& page : pages)
            {
                @autoreleasepool
                {
                    CGRect box = CGRectMake(0, 0, page.width, page.height);
                    NSData* mediaBox = [NSData dataWithBytes:&box length:sizeof box];
                    CGPDFContextBeginPage(ctx, (__bridge CFDictionaryRef)@{ (id)kCGPDFContextMediaBox: mediaBox });
                    CGContextTranslateCTM(ctx, 0, page.height); // the renderer draws in page units, y down
                    CGContextScaleCTM(ctx, 1, -1);
                    DrawPageOf(ctx, page, result, files);
                    CGPDFContextEndPage(ctx);
                    ++result.pages;
                }
            }
        }
        catch (...)
        {
            CGPDFContextClose(ctx); // nothing of a failed export stays in memory
            CGContextRelease(ctx);
            CFRelease(data);
            throw;
        }
        CGPDFContextClose(ctx);
        CGContextRelease(ctx);
        auto const* bytes = CFDataGetBytePtr(data);
        std::vector<std::uint8_t> out(bytes, bytes + CFDataGetLength(data));
        CFRelease(data);
        return out;
    }

    ExportResult Export(std::span<ExportPage const> pages, std::filesystem::path const& target, ExportOptions const& options)
    {
        for (auto const& page : pages)
        {
            auto const* file = std::get_if<PdfPageBackground>(&page.background);
            if (file && std::filesystem::exists(target) && std::filesystem::equivalent(file->file, target))
            {
                throw Error("pdf export: the target is a background PDF of the pages", EACCES);
            }
        }
        ExportResult result;
        auto bytes = ExportToMemory(pages, result, options);
        io::Files::WriteReplacing(target, bytes);
        return result;
    }

    Rect TextArea(XoppText const& text) { return xs::MeasureText(text); }
}
