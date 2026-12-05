// XSRenderList - what one page draws, as an immutable snapshot of the model: built on the main thread from the shared
// core's types (StrokeShape, RulingLines, XoppText, picture placements), read by the tile renderer on any thread. A
// change of the page makes a new list; a tile being drawn keeps the one it started with.
#pragma once

#include "xournal/model/BackgroundRuling.h"
#include "xournal/model/StrokeShape.h"
#include "xournal/model/XoppImage.h"
#include "xournal/model/XoppText.h"

#include <CoreGraphics/CoreGraphics.h>

#include <memory>
#include <vector>

namespace xs
{
    /// A decoded picture (PNG/JPEG as a CGImage, or a one-page PDF of a <teximage>), shared by every list that shows it.
    struct Picture
    {
        CGImageRef image = nullptr;
        CGPDFDocumentRef pdf = nullptr;
        Picture() = default;
        Picture(Picture const&) = delete;
        Picture& operator=(Picture const&) = delete;
        ~Picture()
        {
            if (image) CGImageRelease(image);
            if (pdf) CGPDFDocumentRelease(pdf);
        }
    };

    struct PlacedPicture
    {
        std::shared_ptr<Picture> picture;
        xournal::XoppImage::Placement placement;
        xournal::Rect bounds;
    };

    struct PageRender
    {
        double width = 0, height = 0;
        xournal::Color paper = xournal::Colors::White;
        std::vector<xournal::RulingLines> rulings;
        int pdfPage = -1; // 0-based page of the document's PDF, -1: none
        std::vector<PlacedPicture> pictures;
        std::vector<xournal::StrokeShape> strokes; // bottom to top
        std::vector<xournal::XoppText> texts;
    };

    using PageRenderPtr = std::shared_ptr<PageRender const>;

    /// The area a stroke covers (its points widened by its widths), page units.
    xournal::Rect StrokeBounds(xournal::StrokeShape const& shape);
}
