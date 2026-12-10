// XSPageRenderer - draws a page's render list with Core Graphics: paper and ruling, the background PDF page, pictures,
// strokes (the core's StrokeShape parts: fills, dots, polylines with per-segment widths, dashes, caps) and
// texts (Core Text). Thread-safe: it reads only the immutable list and the PDF (Core Graphics' PDF objects may be
// drawn from several threads).
//
// The context's user space is the page's (points, y down); the caller sets the scale and clip of its tile.
#pragma once

#include "XSRenderList.h"

#include <CoreText/CoreText.h>

#include <cstdint>
#include <filesystem>
#include <memory>
#include <span>

namespace xs
{
    /// Everything of the page that intersects `clip` (page units).
    void DrawPage(CGContextRef ctx, PageRender const& page, CGPDFDocumentRef pdf, CGRect clip);

    /// Pictures, strokes and texts of the list that intersect `clip` (no paper): DrawPage's content, and a lifted selection.
    void DrawContent(CGContextRef ctx, PageRender const& page, CGRect clip);

    /// A picture's data decoded (PNG/JPEG through ImageIO; a one-page PDF as a PDF document); empty when unreadable.
    std::shared_ptr<Picture> DecodePicture(std::span<std::uint8_t const> data);
    /// A background PDF as the pages draw it: with its annotations drawn into the pages (core
    /// pdf::WithAnnotationsDrawn - Core Graphics draws none itself), else the file as it is. NULL when it cannot be
    /// read. The caller releases it.
    CGPDFDocumentRef OpenPdfForDrawing(std::filesystem::path const &file);

    /// One stroke (used to add a new stroke to tiles that are already drawn).
    void DrawStroke(CGContextRef ctx, xournal::StrokeShape const& shape);

    /// The font a text is drawn with (Core Text; the caller releases it).
    CTFontRef CreateFont(xournal::XoppText const& text);
    /// The area a text covers on the page as it is drawn (its lines' widths, line height x lines, placed by its transform).
    xournal::Rect MeasureText(xournal::XoppText const& text);
}
