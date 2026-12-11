#include "xournal/model/ToolGeometry.h"

#include <algorithm>
#include <cmath>
#include <numbers>

namespace xournal
{
    bool InPolygon(std::vector<Point> const& polygon, Point p)
    {
        if (polygon.size() < 3)
        {
            return false;
        }
        bool in = false;
        for (size_t i = 0, j = polygon.size() - 1; i < polygon.size(); j = i++)
        {
            Point a = polygon[i], b = polygon[j];
            if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x)
            {
                in = !in;
            }
        }
        return in;
    }

    bool AllInPolygon(std::vector<Point> const& polygon, std::vector<Point> const& points)
    {
        if (points.empty())
        {
            return false;
        }
        return std::all_of(points.begin(), points.end(), [&](Point p) { return InPolygon(polygon, p); });
    }

    bool RectInPolygon(std::vector<Point> const& polygon, Rect const& r)
    {
        return AllInPolygon(polygon, { { r.x, r.y }, { r.Right(), r.y }, { r.Right(), r.Bottom() }, { r.x, r.Bottom() } });
    }

    Rect Union(Rect const& a, Rect const& b)
    {
        if (a.width <= 0 && a.height <= 0)
        {
            return b;
        }
        if (b.width <= 0 && b.height <= 0)
        {
            return a;
        }
        return Rect::FromCorners({ std::min(a.x, b.x), std::min(a.y, b.y) }, { std::max(a.Right(), b.Right()), std::max(a.Bottom(), b.Bottom()) });
    }

    bool Intersects(Rect const& a, Rect const& b)
    {
        return a.x <= b.Right() && b.x <= a.Right() && a.y <= b.Bottom() && b.y <= a.Bottom();
    }

    Rect SelectionFrame::Frame() const
    {
        return { bounds.x - margin, bounds.y - margin, bounds.width + 2 * margin, bounds.height + 2 * margin };
    }

    Rect SelectionFrame::HandleRect(Handle h) const
    {
        Rect f = Frame();
        Point c;
        switch (h)
        {
        case Handle::TopLeft: c = { f.x, f.y }; break;
        case Handle::TopRight: c = { f.Right(), f.y }; break;
        case Handle::BottomRight: c = { f.Right(), f.Bottom() }; break;
        case Handle::BottomLeft: c = { f.x, f.Bottom() }; break;
        default: return {};
        }
        return { c.x - handle / 2, c.y - handle / 2, handle, handle };
    }

    Handle SelectionFrame::At(Point p) const
    {
        for (Handle h : { Handle::TopLeft, Handle::TopRight, Handle::BottomRight, Handle::BottomLeft })
        {
            Rect r = HandleRect(h);
            double grow = handle / 2;
            if (p.x >= r.x - grow && p.x <= r.Right() + grow && p.y >= r.y - grow && p.y <= r.Bottom() + grow)
            {
                return h;
            }
        }
        Rect f = Frame();
        return p.x >= f.x && p.x <= f.Right() && p.y >= f.y && p.y <= f.Bottom() ? Handle::Move : Handle::None;
    }

    Matrix SelectionFrame::Drag(Handle grabbed, Point from, Point to) const
    {
        if (grabbed == Handle::Move)
        {
            return Matrix::Translation(to.x - from.x, to.y - from.y);
        }
        if (grabbed == Handle::None)
        {
            return {};
        }
        Rect f = Frame();
        Point anchor, corner; // the opposite corner stays; the grabbed one follows the pointer, keeping the proportions
        switch (grabbed)
        {
        case Handle::TopLeft: anchor = { f.Right(), f.Bottom() }, corner = { f.x, f.y }; break;
        case Handle::TopRight: anchor = { f.x, f.Bottom() }, corner = { f.Right(), f.y }; break;
        case Handle::BottomRight: anchor = { f.x, f.y }, corner = { f.Right(), f.Bottom() }; break;
        default: anchor = { f.Right(), f.y }, corner = { f.x, f.Bottom() }; break;
        }
        Point moved{ corner.x + (to.x - from.x), corner.y + (to.y - from.y) };
        double w = corner.x - anchor.x, h = corner.y - anchor.y;
        double sx = w != 0 ? (moved.x - anchor.x) / w : 1, sy = h != 0 ? (moved.y - anchor.y) / h : 1;
        double s = std::abs(sx - 1) > std::abs(sy - 1) ? sx : sy;
        double extent = std::max(std::abs(w), std::abs(h));
        s = std::max(s, extent > 0 ? 4 / extent : 1);
        return Matrix::Scale(s, anchor);
    }

    Matrix SelectionFrame::DragOnPage(Handle grabbed, Point from, Point to, Size page, double distance) const
    {
        Matrix m = Drag(grabbed, from, to);
        if (from == to || grabbed == Handle::None || distance <= 0 || bounds.width <= 0 || bounds.height <= 0)
        {
            return m;
        }
        if (grabbed == Handle::Move)
        {
            auto correction = [distance](double first, double last, double edge)
            {
                double d = std::abs(first) <= std::abs(edge - last) ? -first : edge - last;
                return std::abs(d) <= distance ? d : 0;
            };
            Point top = m.Apply({ bounds.x, bounds.y }), bottom = m.Apply({ bounds.Right(), bounds.Bottom() });
            return m * Matrix::Translation(correction(top.x, bottom.x, page.width), correction(top.y, bottom.y, page.height));
        }
        bool left = grabbed == Handle::TopLeft || grabbed == Handle::BottomLeft;
        bool top = grabbed == Handle::TopLeft || grabbed == Handle::TopRight;
        Rect f = Frame();
        Point anchor{ left ? f.Right() : f.x, top ? f.Bottom() : f.y };
        Point corner{ left ? bounds.x : bounds.Right(), top ? bounds.y : bounds.Bottom() };
        Point moved = m.Apply(corner);
        double best = distance, scale = m.m11;
        double minimum = 4 / std::max(f.width, f.height); // the same minimum as a free drag
        auto tryEdge = [&](double value, double original, double fixed, double target)
        {
            double delta = std::abs(target - value);
            double candidate = (target - fixed) / (original - fixed);
            if (delta <= best && candidate >= minimum)
            {
                best = delta;
                scale = candidate;
            }
        };
        tryEdge(moved.x, corner.x, anchor.x, left ? 0 : page.width);
        tryEdge(moved.y, corner.y, anchor.y, top ? 0 : page.height);
        return Matrix::Scale(scale, anchor);
    }

    std::vector<Point> EllipseOutline(Point c, double rx, double ry, double angle)
    {
        constexpr int Steps = 72;
        double ca = std::cos(angle), sa = std::sin(angle);
        std::vector<Point> points;
        for (int i = 0; i <= Steps; ++i)
        {
            double t = 2 * std::numbers::pi * i / Steps;
            double u = rx * std::cos(t), v = ry * std::sin(t);
            points.push_back({ c.x + u * ca - v * sa, c.y + u * sa + v * ca });
        }
        points.back() = points.front(); // closed exactly
        return points;
    }

    std::vector<Point> ShapeOutline(ShapeKind kind, Point start, Point end, double penWidth)
    {
        switch (kind)
        {
        case ShapeKind::Line: return { start, end };
        case ShapeKind::Rectangle: return { start, { end.x, start.y }, end, { start.x, end.y }, start };
        case ShapeKind::Ellipse:
            return EllipseOutline({ (start.x + end.x) / 2, (start.y + end.y) / 2 }, std::abs(end.x - start.x) / 2, std::abs(end.y - start.y) / 2);
        case ShapeKind::Arrow:
        {
            double length = std::hypot(end.x - start.x, end.y - start.y);
            if (length == 0)
            {
                return { start, end };
            }
            double head = std::min(std::max(8.0, 4 * penWidth), length * 0.4);
            double angle = std::atan2(end.y - start.y, end.x - start.x);
            constexpr double Spread = 25 * std::numbers::pi / 180;
            auto side = [&](double a) { return Point{ end.x - head * std::cos(a), end.y - head * std::sin(a) }; };
            return { start, end, side(angle - Spread), end, side(angle + Spread) };
        }
        }
        return {};
    }
}
