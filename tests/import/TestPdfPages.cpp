#include "TestPdfPages.h"

#include "xournal/io/Files.h"
#include "xournal/pdf/PdfExport.h"

#include <qpdf/Buffer.hh>
#include <qpdf/QPDF.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>
#include <qpdf/QPDFPageObjectHelper.hh>
#include <qpdf/QPDFWriter.hh>

#include <algorithm>
#include <format>
#include <sstream>

namespace xournal::tests
{
    std::vector<std::uint8_t> ReadBytes(std::filesystem::path const& file) { return io::Files::ReadAll(file); }
}

namespace xournal::pdf
{
    namespace
    {
        std::string Content(ExportPage const& page)
        {
            std::ostringstream out;
            for (auto const& element : page.elements)
            {
                auto const* stroke = std::get_if<StrokeShape>(&element);
                if (!stroke || stroke->points.empty()) continue;
                out << std::format("q {:.3f} w {:.3f} {:.3f} {:.3f} RG 1 J ", stroke->width, stroke->color.r / 255.0,
                    stroke->color.g / 255.0, stroke->color.b / 255.0);
                for (size_t i = 0; i < stroke->points.size(); ++i)
                {
                    out << std::format("{:.3f} {:.3f} {} ", stroke->points[i].x, page.height - stroke->points[i].y, i ? "l" : "m");
                }
                out << "S Q\n";
            }
            return out.str();
        }
    }

    std::vector<std::uint8_t> ExportToMemory(std::span<ExportPage const> pages, ExportResult& result, ExportOptions const& options)
    {
        QPDF pdf;
        pdf.emptyPDF();
        QPDFPageDocumentHelper helper(pdf);
        for (auto const& page : pages)
        {
            auto dict = QPDFObjectHandle::newDictionary();
            dict.replaceKey("/Type", QPDFObjectHandle::newName("/Page"));
            dict.replaceKey("/MediaBox", QPDFObjectHandle::newArray(std::vector<QPDFObjectHandle>{ QPDFObjectHandle::newInteger(0),
                QPDFObjectHandle::newInteger(0), QPDFObjectHandle::newReal(page.width, 3), QPDFObjectHandle::newReal(page.height, 3) }));
            dict.replaceKey("/Contents", pdf.newStream(Content(page)));
            dict.replaceKey("/Resources", QPDFObjectHandle::newDictionary());
            helper.addPage(QPDFPageObjectHelper(pdf.makeIndirectObject(dict)), false);
            ++result.pages;
        }
        auto info = QPDFObjectHandle::newDictionary();
        info.replaceKey("/Producer", QPDFObjectHandle::newUnicodeString(options.producer));
        pdf.getTrailer().replaceKey("/Info", pdf.makeIndirectObject(info));
        QPDFWriter writer(pdf);
        writer.setOutputMemory();
        writer.setStaticID(true);
        writer.write();
        std::unique_ptr<Buffer> buffer(writer.getBuffer());
        return { buffer->getBuffer(), buffer->getBuffer() + buffer->getSize() };
    }

    ExportResult Export(std::span<ExportPage const> pages, std::filesystem::path const& target, ExportOptions const& options)
    {
        ExportResult result;
        auto bytes = ExportToMemory(pages, result, options);
        io::Files::WriteReplacing(target, bytes);
        return result;
    }

    // Roughly as a sans font: half the size per character, 1.2 lines.
    Rect TextArea(XoppText const& text)
    {
        size_t longest = 0, lines = 1, run = 0;
        for (wchar_t c : text.content)
        {
            if (c == L'\n') { ++lines; run = 0; continue; }
            longest = std::max(longest, ++run);
        }
        double width = std::max(1.0, 0.5 * text.size * static_cast<double>(longest)), height = 1.2 * text.size * static_cast<double>(lines);
        Rect box{};
        bool first = true;
        for (Point corner : { Point{ 0, 0 }, Point{ width, 0 }, Point{ 0, height }, Point{ width, height } })
        {
            Point p = text.transform.Apply(corner);
            if (first) box = { p.x, p.y, 0, 0 };
            double l = std::min(box.x, p.x), t = std::min(box.y, p.y), r = std::max(box.Right(), p.x), b = std::max(box.Bottom(), p.y);
            box = { l, t, r - l, b - t };
            first = false;
        }
        return box;
    }
}
