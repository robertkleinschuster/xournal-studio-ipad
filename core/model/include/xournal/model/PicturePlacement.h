#pragma once

// Where a picture brought onto a page (import, paste, drag and drop) goes, as the Windows app places a pasted one: a
// pixel is a device-independent pixel (72/96 point), a picture larger than the page is made as large as the page fits
// (proportional), centered on the point it was put at and moved inside the page.

#include "xournal/model/Geometry.h"

namespace xournal
{
    constexpr double PointsPerPixel = 72.0 / 96;

    Rect PlacePicture(Size pixels, Size page, Point center);
}
