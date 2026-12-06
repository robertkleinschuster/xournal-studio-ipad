#include "xournal/model/PicturePlacement.h"

#include <algorithm>

namespace xournal
{
    Rect PlacePicture(Size pixels, Size page, Point center)
    {
        double w = pixels.width * PointsPerPixel, h = pixels.height * PointsPerPixel;
        if (w <= 0 || h <= 0 || page.width <= 0 || page.height <= 0) return {};
        double fit = std::min({ 1.0, page.width / w, page.height / h });
        w *= fit, h *= fit;
        double x = std::clamp(center.x - w / 2, 0.0, page.width - w);
        double y = std::clamp(center.y - h / 2, 0.0, page.height - h);
        return { x, y, w, h };
    }
}
