#pragma once

// Renders areas of a PDF's pages as PNG pictures (the iPad import's pictures: pasted screenshots, stamps). The Windows
// app's pdf/PdfAreaRenderer.h, the same interface; iOS/macOS: qpdf flattens the pages' annotations into their content
// first (Core Graphics draws no annotations; Windows.Data.Pdf does - hidden ones left out as there), then Core Graphics
// draws the area into a transparent bitmap and ImageIO writes the PNG. Any thread.

#include "xournal/model/Geometry.h"

#include <cstdint>
#include <filesystem>
#include <memory>
#include <span>
#include <vector>

namespace xournal::pdf
{
    struct RenderedArea
    {
        std::vector<std::uint8_t> png;
        int width = 0, height = 0; // pixels
    };

    class PdfAreaRenderer
    {
    public:
        /// Loads the PDF (its annotations flattened). Throws xournal::Error.
        explicit PdfAreaRenderer(std::filesystem::path const& pdf);
        /// The same for a PDF in memory.
        explicit PdfAreaRenderer(std::span<std::uint8_t const> pdf);
        ~PdfAreaRenderer();
        PdfAreaRenderer(PdfAreaRenderer const&) = delete;
        PdfAreaRenderer& operator=(PdfAreaRenderer const&) = delete;

        /// `area` of page `pageIndex` (points, top left, as the page is shown: crop box, turned by /Rotate) at
        /// `pixelsPerPoint`; transparent where the page draws nothing.
        RenderedArea Render(int pageIndex, Rect area, double pixelsPerPoint);

    private:
        struct Impl;
        std::unique_ptr<Impl> impl;
    };
}
