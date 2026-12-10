#include "xournal/pdf/PdfAnnotations.h"

#include "xournal/base/Log.h"
#include "xournal/io/Files.h"

#include <qpdf/Buffer.hh>
#include <qpdf/BufferInputSource.hh>
#include <qpdf/QPDF.hh>
#include <qpdf/QPDFAnnotationObjectHelper.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>
#include <qpdf/QPDFWriter.hh>

#include <format>
#include <string>

namespace xournal::pdf
{
    std::optional<std::vector<std::uint8_t>> WithAnnotationsDrawn(std::filesystem::path const& file, std::uintmax_t limit)
    {
        try
        {
            std::error_code ec;
            auto size = std::filesystem::file_size(file, ec);
            if (ec || size > limit) return std::nullopt;
            auto bytes = io::Files::ReadAll(file);
            QPDF pdf;
            pdf.setSuppressWarnings(true);
            pdf.processInputSource(std::make_shared<BufferInputSource>(
                "background", std::string(reinterpret_cast<char const*>(bytes.data()), bytes.size())));
            QPDFPageDocumentHelper pages(pdf);
            bool any = false;
            for (auto& page : pages.getAllPages())
            {
                for (auto& annotation : page.getAnnotations())
                {
                    if (annotation.getAppearanceStream("/N").isStream()) any = true;
                }
                if (any) break;
            }
            if (!any) return std::nullopt;
            pages.flattenAnnotations();
            QPDFWriter writer(pdf);
            writer.setOutputMemory();
            writer.write();
            std::unique_ptr<Buffer> buffer(writer.getBuffer());
            auto const* data = buffer->getBuffer();
            return std::vector<std::uint8_t>(data, data + buffer->getSize());
        }
        catch (std::exception const& e)
        {
            Log(std::format("pdf: annotations of {} not drawn in: {}", file.filename().string(), e.what()));
            return std::nullopt;
        }
    }
}
