#include "xournal/pdf/PdfAreaRenderer.h"

#include "xournal/base/Error.h"
#include "xournal/io/Files.h"

#include <qpdf/Buffer.hh>
#include <qpdf/BufferInputSource.hh>
#include <qpdf/QPDF.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>
#include <qpdf/QPDFWriter.hh>

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>

#include <algorithm>
#include <cerrno>
#include <cmath>
#include <format>
#include <string>

namespace xournal::pdf
{
    struct PdfAreaRenderer::Impl
    {
        CGPDFDocumentRef document = nullptr;
        ~Impl() { CGPDFDocumentRelease(document); }
    };

    namespace
    {
        // The PDF with every shown annotation's appearance in its page content (as a viewer shows it).
        std::string Flattened(std::string bytes)
        {
            try
            {
                QPDF pdf;
                pdf.setSuppressWarnings(true);
                pdf.processInputSource(std::make_shared<BufferInputSource>("pictures", bytes));
                QPDFPageDocumentHelper(pdf).flattenAnnotations();
                QPDFWriter writer(pdf);
                writer.setOutputMemory();
                writer.write();
                std::unique_ptr<Buffer> buffer(writer.getBuffer());
                return std::string(reinterpret_cast<char const*>(buffer->getBuffer()), buffer->getSize());
            }
            catch (std::exception const& e)
            {
                throw Error(std::format("pdf pictures: {}", e.what()), EINVAL);
            }
        }

        CGPDFDocumentRef Open(std::string const& bytes)
        {
            CFDataRef data = CFDataCreate(nullptr, reinterpret_cast<UInt8 const*>(bytes.data()), static_cast<CFIndex>(bytes.size()));
            CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
            CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
            CGDataProviderRelease(provider);
            CFRelease(data);
            if (!document) throw Error("pdf pictures: Core Graphics cannot read the PDF", EINVAL);
            return document;
        }
    }

    PdfAreaRenderer::PdfAreaRenderer(std::filesystem::path const& pdf) : impl(std::make_unique<Impl>())
    {
        auto bytes = io::Files::ReadAll(pdf);
        impl->document = Open(Flattened(std::string(bytes.begin(), bytes.end())));
    }

    PdfAreaRenderer::PdfAreaRenderer(std::span<std::uint8_t const> pdf) : impl(std::make_unique<Impl>())
    {
        impl->document = Open(Flattened(std::string(pdf.begin(), pdf.end())));
    }

    PdfAreaRenderer::~PdfAreaRenderer() = default;

    RenderedArea PdfAreaRenderer::Render(int pageIndex, Rect area, double pixelsPerPoint)
    {
        CGPDFPageRef page = CGPDFDocumentGetPage(impl->document, static_cast<size_t>(pageIndex + 1));
        if (!page) throw Error(std::format("pdf pictures: no page {}", pageIndex + 1), EINVAL);
        if (!std::isfinite(area.width) || !std::isfinite(area.height) || area.width <= 0 || area.height <= 0)
        {
            throw Error("pdf pictures: no area", EINVAL);
        }
        // At most 16 megapixels (64 MB): a huge annotation is drawn coarser instead of ending the app.
        constexpr double MaxPixels = 16.0 * 1024 * 1024;
        double pixels = area.width * pixelsPerPoint * area.height * pixelsPerPoint;
        if (pixels > MaxPixels) pixelsPerPoint *= std::sqrt(MaxPixels / pixels);
        int width = std::max(1, static_cast<int>(std::ceil(area.width * pixelsPerPoint)));
        int height = std::max(1, static_cast<int>(std::ceil(area.height * pixelsPerPoint)));
        CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(nullptr, static_cast<size_t>(width), static_cast<size_t>(height), 8, 0, rgb,
            static_cast<CGBitmapInfo>(kCGImageAlphaPremultipliedLast) | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(rgb);
        if (!ctx) throw Error("pdf pictures: no bitmap", ENOMEM);
        CGContextClearRect(ctx, CGRectMake(0, 0, width, height));
        // The shown page's points, y down, the area's corner at the origin.
        CGContextTranslateCTM(ctx, 0, height);
        CGContextScaleCTM(ctx, pixelsPerPoint, -pixelsPerPoint);
        CGContextTranslateCTM(ctx, -area.x, -area.y);
        // The shown page (crop box turned by /Rotate) from the PDF's user space: y up over the shown size.
        CGRect crop = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
        int rotate = ((CGPDFPageGetRotationAngle(page) % 360) + 360) % 360;
        CGSize shown = rotate == 90 || rotate == 270 ? CGSizeMake(crop.size.height, crop.size.width) : crop.size;
        CGContextTranslateCTM(ctx, 0, shown.height);
        CGContextScaleCTM(ctx, 1, -1);
        CGContextConcatCTM(ctx, CGPDFPageGetDrawingTransform(page, kCGPDFCropBox, CGRectMake(0, 0, shown.width, shown.height), 0, true));
        CGContextClipToRect(ctx, crop);
        CGContextDrawPDFPage(ctx, page);
        CGImageRef image = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);

        RenderedArea rendered;
        rendered.width = width;
        rendered.height = height;
        CFMutableDataRef png = CFDataCreateMutable(nullptr, 0);
        CGImageDestinationRef destination = CGImageDestinationCreateWithData(png, CFSTR("public.png"), 1, nullptr);
        bool written = false;
        if (destination && image)
        {
            CGImageDestinationAddImage(destination, image, nullptr);
            written = CGImageDestinationFinalize(destination);
        }
        if (destination) CFRelease(destination);
        if (image) CGImageRelease(image);
        if (written)
        {
            auto const* bytes = CFDataGetBytePtr(png);
            rendered.png.assign(bytes, bytes + CFDataGetLength(png));
        }
        CFRelease(png);
        if (!written) throw Error("pdf pictures: PNG not written", EIO);
        return rendered;
    }
}
