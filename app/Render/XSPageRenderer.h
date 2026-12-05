// XSPageRenderer - draws a page's render list with Core Graphics: paper and ruling, the background PDF page, pictures,
// strokes (the shared core's StrokeShape parts: fills, dots, polylines with per-segment widths, dashes, caps) and
// texts (Core Text). Thread-safe: it reads only the immutable list and the PDF (Core Graphics' PDF objects may be
// drawn from several threads).
//
// The context's user space is the page's (points, y down); the caller sets the scale and clip of its tile.
#pragma once

#include "XSRenderList.h"

namespace xs
{
    /// Everything of the page that intersects `clip` (page units).
    void DrawPage(CGContextRef ctx, PageRender const& page, CGPDFDocumentRef pdf, CGRect clip);

    /// One stroke (used to add a new stroke to tiles that are already drawn).
    void DrawStroke(CGContextRef ctx, xournal::StrokeShape const& shape);
}
