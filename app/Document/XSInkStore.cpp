#include "XSInkStore.h"
#include "XSRenderList.h"

#include "xournal/model/Strokes.h"

#include <algorithm>
#include <cmath>

namespace xs
{
    xournal::Rect StrokeBounds(xournal::StrokeShape const& s)
    {
        if (s.points.empty())
        {
            return {};
        }
        double maxWidth = s.width;
        for (double w : s.segmentWidths)
        {
            maxWidth = std::max(maxWidth, w);
        }
        double left = s.points[0].x, top = s.points[0].y, right = left, bottom = top;
        for (auto const& p : s.points)
        {
            left = std::min(left, p.x), right = std::max(right, p.x);
            top = std::min(top, p.y), bottom = std::max(bottom, p.y);
        }
        double m = maxWidth / 2 + 1; // square caps reach half the width further; one point of margin for antialiasing
        if (s.cap == xournal::StrokeCap::Square)
        {
            m = maxWidth * M_SQRT1_2 + 1;
        }
        return { left - m, top - m, right - left + 2 * m, bottom - top + 2 * m };
    }

    xournal::StrokeId InkStore::Insert(Entry entry)
    {
        xournal::StrokeId id = next++;
        entry.bounds = StrokeBounds(entry.shape);
        entries.emplace(id, std::move(entry));
        order.push_back(id);
        return id;
    }

    xournal::StrokeId InkStore::AddFromFile(xournal::StrokeInk ink, xournal::XmlElement const& element)
    {
        auto shape = xournal::Strokes::ReadShape(element);
        return Insert({ std::move(ink), shape ? *shape : xournal::StrokeShape{}, {} });
    }

    std::optional<xournal::StrokeId> InkStore::AddNew(xournal::StrokeInk ink)
    {
        if (ink.samples.empty())
        {
            return std::nullopt;
        }
        auto element = xournal::Strokes::ToXml(ink);
        auto shape = xournal::Strokes::ReadShape(*element);
        if (!shape)
        {
            return std::nullopt;
        }
        return Insert({ std::move(ink), *shape, {} });
    }

    void InkStore::Restore(xournal::StrokeId id, Entry entry, size_t index)
    {
        entries[id] = std::move(entry);
        order.insert(order.begin() + static_cast<std::ptrdiff_t>(std::min(index, order.size())), id);
    }

    std::pair<InkStore::Entry, size_t> InkStore::Remove(xournal::StrokeId id)
    {
        auto it = std::find(order.begin(), order.end(), id);
        size_t index = static_cast<size_t>(it - order.begin());
        if (it != order.end())
        {
            order.erase(it);
        }
        Entry entry = std::move(entries.at(id));
        entries.erase(id);
        return { std::move(entry), index };
    }

    namespace
    {
        double DistanceToSegment(xournal::Point p, xournal::Point a, xournal::Point b)
        {
            double dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy;
            double t = len2 > 0 ? std::clamp(((p.x - a.x) * dx + (p.y - a.y) * dy) / len2, 0.0, 1.0) : 0;
            double x = a.x + t * dx - p.x, y = a.y + t * dy - p.y;
            return std::sqrt(x * x + y * y);
        }
    }

    std::vector<xournal::StrokeId> InkStore::Near(xournal::Point p, double radius) const
    {
        std::vector<xournal::StrokeId> hits;
        for (auto it = order.rbegin(); it != order.rend(); ++it)
        {
            Entry const& e = entries.at(*it);
            xournal::Rect const& b = e.bounds;
            if (p.x < b.x - radius || p.x > b.Right() + radius || p.y < b.y - radius || p.y > b.Bottom() + radius)
            {
                continue;
            }
            auto const& pts = e.shape.points;
            double reach = radius + e.shape.width / 2;
            bool hit = pts.size() == 1 && DistanceToSegment(p, pts[0], pts[0]) <= reach;
            for (size_t i = 0; !hit && i + 1 < pts.size(); ++i)
            {
                hit = DistanceToSegment(p, pts[i], pts[i + 1]) <= reach;
            }
            if (hit)
            {
                hits.push_back(*it);
            }
        }
        return hits;
    }
}
