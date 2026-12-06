#include "ShapeFit.h"

#include <algorithm>
#include <cmath>
#include <numbers>

namespace xournal::shapefit
{
    void Inertia::Add(Point a, Point b, double sign)
    {
        double length = sign * std::hypot(b.x - a.x, b.y - a.y);
        mass += length;
        sx += length * (a.x + b.x) / 2;
        sy += length * (a.y + b.y) / 2;
        sxx += length * (a.x * a.x + a.x * b.x + b.x * b.x) / 3;
        syy += length * (a.y * a.y + a.y * b.y + b.y * b.y) / 3;
        sxy += length * (2 * a.x * a.y + a.x * b.y + b.x * a.y + 2 * b.x * b.y) / 6;
    }

    Inertia Inertia::Of(std::vector<Point> const& points, size_t from, size_t to)
    {
        Inertia s;
        for (size_t i = from; i < to; ++i) s.Add(points[i], points[i + 1]);
        return s;
    }

    Point Inertia::Center() const { return mass > 0 ? Point{ sx / mass, sy / mass } : Point{}; }

    double Inertia::Xx() const { return mass > 0 ? sxx / mass - (sx / mass) * (sx / mass) : 0; }
    double Inertia::Xy() const { return mass > 0 ? sxy / mass - (sx / mass) * (sy / mass) : 0; }
    double Inertia::Yy() const { return mass > 0 ? syy / mass - (sy / mass) * (sy / mass) : 0; }

    double Inertia::Det() const
    {
        double xx = Xx(), yy = Yy(), xy = Xy();
        if (mass <= 0 || xx + yy <= 0) return 0;
        return 4 * (xx * yy - xy * xy) / ((xx + yy) * (xx + yy));
    }

    double Inertia::Radius() const
    {
        double trace = Xx() + Yy();
        return trace > 0 ? std::sqrt(trace) : 0;
    }

    double LineAngle(double angle)
    {
        while (angle <= -std::numbers::pi / 2) angle += std::numbers::pi;
        while (angle > std::numbers::pi / 2) angle -= std::numbers::pi;
        return angle;
    }

    Point Segment::Direction() const { return { std::cos(angle), std::sin(angle) }; }

    Segment Segment::Of(std::vector<Point> const& points, size_t start, size_t end, Inertia const& inertia)
    {
        Segment s;
        s.start = start;
        s.end = end;
        s.inertia = inertia;
        s.center = inertia.Center();
        double xx = inertia.Xx(), xy = inertia.Xy(), yy = inertia.Yy();
        s.angle = LineAngle(std::atan2(2 * xy, xx - yy) / 2); // the main axis of the quadratic form
        s.radius = std::sqrt(std::max(0.0, 3 * (xx + yy)));
        Point d = s.Direction();
        double low = 0, high = 0;
        for (size_t i = start; i <= end; ++i)
        {
            double l = (points[i].x - s.center.x) * d.x + (points[i].y - s.center.y) * d.y;
            low = std::min(low, l);
            high = std::max(high, l);
        }
        s.first = { s.center.x + low * d.x, s.center.y + low * d.y };
        s.second = { s.center.x + high * d.x, s.center.y + high * d.y };
        return s;
    }

    namespace
    {
        struct Piece
        {
            size_t start, end;
            Inertia inertia;
        };

        // Splits points[start .. end] into at most `sides` straight pieces: a straight seed among `sides` equal parts,
        // grown point by point to the side that stays straightest, then the rest on either side recursively.
        bool Split(std::vector<Point> const& p, size_t start, size_t end, int sides, double maxDet, std::vector<Piece>& out)
        {
            if (end == start || sides <= 0) return false;
            if (end - start < 5) sides = 1; // too few points for more than one piece
            size_t i1 = start, i2 = end;
            Inertia s;
            int k = 0;
            for (; k < sides; ++k)
            {
                i1 = start + (k * (end - start)) / static_cast<size_t>(sides);
                i2 = start + ((k + 1) * (end - start)) / static_cast<size_t>(sides);
                s = Inertia::Of(p, i1, i2);
                if (s.Det() < maxDet) break;
            }
            if (k == sides) return false;
            while (true)
            {
                Inertia left = s, right = s;
                double detLeft = 1, detRight = 1;
                if (i1 > start)
                {
                    left.Add(p[i1 - 1], p[i1]);
                    detLeft = left.Det();
                }
                if (i2 < end)
                {
                    right.Add(p[i2], p[i2 + 1]);
                    detRight = right.Det();
                }
                if (detLeft <= detRight && detLeft < maxDet) --i1, s = left;
                else if (detRight < maxDet) ++i2, s = right;
                else break;
            }
            size_t before = out.size();
            if (i1 > start && !Split(p, start, i1, i2 == end ? sides - 1 : sides - 2, maxDet, out)) return false;
            int used = static_cast<int>(out.size() - before);
            out.push_back({ i1, i2, s });
            if (i2 < end && !Split(p, i2, end, sides - used - 1, maxDet, out)) return false;
            return true;
        }

        double Cost(Inertia const& a, Inertia const& b) { return a.Det() * a.Det() + b.Det() * b.Det(); }

        // Moves each break between two pieces while that makes both straighter (the sum of their squared Det smaller):
        // first towards the start, and only if that did not help, towards the end.
        void Balance(std::vector<Point> const& p, std::vector<Piece>& pieces)
        {
            for (size_t i = 1; i < pieces.size(); ++i)
            {
                Piece& a = pieces[i - 1];
                Piece& b = pieces[i];
                double cost = Cost(a.inertia, b.inertia);
                bool moved = false;
                while (b.start > a.start + 1)
                {
                    Inertia sa = a.inertia, sb = b.inertia;
                    sa.Add(p[b.start - 1], p[b.start], -1);
                    sb.Add(p[b.start - 1], p[b.start], 1);
                    double now = Cost(sa, sb);
                    if (now >= cost) break;
                    cost = now, moved = true;
                    a.inertia = sa, b.inertia = sb;
                    --b.start, --a.end;
                }
                if (moved) continue;
                while (b.start + 1 < b.end)
                {
                    Inertia sa = a.inertia, sb = b.inertia;
                    sa.Add(p[b.start], p[b.start + 1], 1);
                    sb.Add(p[b.start], p[b.start + 1], -1);
                    double now = Cost(sa, sb);
                    if (now >= cost) break;
                    cost = now;
                    a.inertia = sa, b.inertia = sb;
                    ++b.start, ++a.end;
                }
            }
        }
    }

    std::vector<Segment> FitPolyline(std::vector<Point> const& points, int maxSides, double lineMaxDet)
    {
        std::vector<Segment> segments;
        if (points.size() < 2) return segments;
        std::vector<Piece> pieces;
        if (!Split(points, 0, points.size() - 1, maxSides, lineMaxDet, pieces)) return segments;
        Balance(points, pieces);
        for (auto const& piece : pieces)
        {
            // measured afresh: the balancing added and removed moments, which leaves rounding behind
            segments.push_back(Segment::Of(points, piece.start, piece.end, Inertia::Of(points, piece.start, piece.end)));
        }
        return segments;
    }

    bool Intersection(Segment const& a, Segment const& b, Point& at)
    {
        Point d = a.Direction(), e = b.Direction();
        double cross = d.x * e.y - d.y * e.x;
        if (std::abs(cross) < 1e-9) return false;
        double t = ((b.center.x - a.center.x) * e.y - (b.center.y - a.center.y) * e.x) / cross;
        at = { a.center.x + t * d.x, a.center.y + t * d.y };
        return true;
    }
}
