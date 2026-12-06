#include "xournal/model/InkStore.h"

#include "xournal/model/Strokes.h"

#include <algorithm>
#include <cmath>

namespace xournal
{
    StrokeId InkStore::Insert(Entry entry)
    {
        StrokeId id = next++;
        entry.bounds = entry.shape.Bounds();
        entries.emplace(id, std::move(entry));
        order.push_back(id);
        return id;
    }

    StrokeId InkStore::AddFromElement(StrokeInk ink, XmlElement const& element)
    {
        auto shape = Strokes::ReadShape(element);
        return Insert({ std::move(ink), {}, shape ? *shape : StrokeShape{}, {} });
    }

    std::optional<StrokeId> InkStore::AddNew(StrokeInk ink)
    {
        if (ink.samples.empty())
        {
            return std::nullopt;
        }
        auto element = Strokes::ToXml(ink);
        auto shape = Strokes::ReadShape(*element);
        if (!shape)
        {
            return std::nullopt;
        }
        return Insert({ std::move(ink), {}, *shape, {} });
    }

    void InkStore::Restore(StrokeId id, Entry entry, size_t index)
    {
        entries[id] = std::move(entry);
        order.insert(order.begin() + static_cast<std::ptrdiff_t>(std::min(index, order.size())), id);
    }

    std::pair<InkStore::Entry, size_t> InkStore::Remove(StrokeId id)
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

    void InkStore::Transform(StrokeId id, Matrix const& m)
    {
        Entry& e = entries.at(id);
        e.transform = e.transform * m;
        for (auto& p : e.shape.points)
        {
            p = m.Apply(p);
        }
        e.bounds = e.shape.Bounds();
    }

    void InkStore::Replace(StrokeId id, Entry entry) { entries.at(id) = std::move(entry); }

    namespace
    {
        double DistanceToSegment(Point p, Point a, Point b)
        {
            double dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy;
            double t = len2 > 0 ? std::clamp(((p.x - a.x) * dx + (p.y - a.y) * dy) / len2, 0.0, 1.0) : 0;
            double x = a.x + t * dx - p.x, y = a.y + t * dy - p.y;
            return std::sqrt(x * x + y * y);
        }
    }

    std::vector<StrokeId> InkStore::Near(Point p, double radius) const
    {
        std::vector<StrokeId> hits;
        for (auto it = order.rbegin(); it != order.rend(); ++it)
        {
            Entry const& e = entries.at(*it);
            Rect const& b = e.bounds;
            if (p.x < b.x - radius || p.x > b.Right() + radius || p.y < b.y - radius || p.y > b.Bottom() + radius)
            {
                continue;
            }
            auto const& pts = e.shape.points;
            double reach = radius + e.shape.width / 2;
            bool hit = pts.size() == 1 && DistanceToSegment(p, pts[0], pts[0]) <= reach;
            for (size_t i = 0; !hit && i + 1 < pts.size(); ++i)
            {
                double w = i < e.shape.segmentWidths.size() ? e.shape.segmentWidths[i] : e.shape.width;
                hit = DistanceToSegment(p, pts[i], pts[i + 1]) <= radius + w / 2;
            }
            if (hit)
            {
                hits.push_back(*it);
            }
        }
        return hits;
    }
}
