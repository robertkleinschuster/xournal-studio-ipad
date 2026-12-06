#include "ShapePolygon.h"

#include <algorithm>
#include <numbers>

namespace xournal::shapefit
{
    namespace
    {
        constexpr double Pi = std::numbers::pi;

        Segment WithAngle(Segment s, double angle)
        {
            s.angle = angle;
            return s;
        }

        std::optional<RecognizedShape> Rectangle(std::vector<Piece> const& s, ShapeRules const& r)
        {
            if (s.size() != 4) return std::nullopt;
            double sin4 = 0, cos4 = 0;
            for (size_t i = 0; i < 4; ++i)
            {
                Piece const& a = s[i];
                Piece const& b = s[(i + 1) % 4];
                double corner = std::abs(LineAngle(a.segment.angle - b.segment.angle));
                if (std::abs(corner - Pi / 2) > r.rectangleAngleTolerance) return std::nullopt;
                if (Distance(a.to, b.from) > r.rectangleGapTolerance * (a.segment.radius + b.segment.radius)) return std::nullopt;
                sin4 += std::sin(4 * a.segment.angle); // the sides' directions modulo 90 degrees, averaged
                cos4 += std::cos(4 * a.segment.angle);
            }
            double slant = std::atan2(sin4, cos4) / 4;
            if (std::abs(slant) < r.slantTolerance) slant = 0;
            std::vector<Segment> sides;
            for (auto const& side : s)
            {
                // the side's direction: the slant or the slant + 90 degrees, whichever it is drawn closer to
                bool across = std::abs(LineAngle(side.segment.angle - slant)) > Pi / 4;
                sides.push_back(WithAngle(side.segment, across ? slant + Pi / 2 : slant));
            }
            std::vector<Point> corners;
            for (size_t i = 0; i < 4; ++i)
            {
                Point c;
                if (!Intersection(sides[(i + 3) % 4], sides[i], c)) return std::nullopt;
                corners.push_back(c);
            }
            corners.push_back(corners.front());
            return RecognizedShape{ RecognizedKind::Rectangle, corners };
        }

        std::optional<RecognizedShape> ClosedPolygon(std::vector<Piece> const& s, ShapeRules const& r)
        {
            size_t n = s.size();
            if (n != 3 && n != 4) return std::nullopt;
            std::vector<Point> corners;
            for (size_t i = 0; i < n; ++i)
            {
                Piece const& a = s[(i + n - 1) % n];
                Piece const& b = s[i];
                Point c;
                if (!Intersection(a.segment, b.segment, c)) return std::nullopt;
                double tolerance = r.polygonGapTolerance * (a.segment.radius + b.segment.radius);
                if (Distance(a.to, c) > tolerance || Distance(b.from, c) > tolerance) return std::nullopt;
                corners.push_back(c);
            }
            corners.push_back(corners.front());
            return RecognizedShape{ n == 3 ? RecognizedKind::Triangle : RecognizedKind::Quadrilateral, corners };
        }

        std::optional<RecognizedShape> Arrow(std::vector<Piece> const& pieces, ShapeRules const& r)
        {
            size_t n = pieces.size();
            if (n != 3 && n != 4) return std::nullopt;
            size_t shaftIndex = 0;
            for (size_t i = 1; i < n; ++i) if (pieces[i].segment.radius > pieces[shaftIndex].segment.radius) shaftIndex = i;
            if (shaftIndex != 0 && shaftIndex != n - 1) return std::nullopt; // the shaft is drawn first or last
            Segment const& shaft = pieces[shaftIndex].segment;
            std::vector<Segment const*> legs;
            for (size_t i = 0; i < n; ++i) if (i != shaftIndex) legs.push_back(&pieces[i].segment);

            // the tip: the shaft's end the legs are at (all of them)
            int atSecond = 0;
            for (auto leg : legs) atSecond += Distance(leg->center, shaft.second) < Distance(leg->center, shaft.first);
            if (atSecond != 0 && atSecond != static_cast<int>(legs.size())) return std::nullopt;
            Point tip = atSecond ? shaft.second : shaft.first, tail = atSecond ? shaft.first : shaft.second;
            double length = Distance(tip, tail);
            if (length <= 0) return std::nullopt;
            Point dir = Times(Minus(tip, tail), 1 / length);
            double heading = std::atan2(dir.y, dir.x);

            // one leg per side of the shaft (a leg drawn there and back may be two pieces: the longer one counts)
            Segment const* side[2] = { nullptr, nullptr };
            double alpha[2] = { 0, 0 };
            for (auto leg : legs)
            {
                if (leg->radius > r.arrowMaxHead * shaft.radius) return std::nullopt;
                double a = LineAngle(leg->angle - heading);
                if (std::abs(a) < r.arrowAngleMin || std::abs(a) > r.arrowAngleMax) return std::nullopt;
                double cross = Cross(dir, Minus(leg->center, tip));
                if (cross == 0) return std::nullopt;
                int k = cross > 0 ? 0 : 1;
                if (!side[k] || leg->radius > side[k]->radius) side[k] = leg, alpha[k] = a;
            }
            if (!side[0] || !side[1]) return std::nullopt;
            if (alpha[0] * alpha[1] > 0 || std::abs(alpha[0] + alpha[1]) > r.arrowMaxAsymmetry) return std::nullopt;
            if (side[0]->radius > r.arrowMaxLengthRatio * side[1]->radius || side[1]->radius > r.arrowMaxLengthRatio * side[0]->radius)
            {
                return std::nullopt;
            }
            for (auto leg : side)
            {
                Point cross;
                if (!Intersection(shaft, *leg, cross)) return std::nullopt;
                double along = Dot(Minus(cross, tip), dir); // > 0: the legs meet beyond the shaft's end
                if (along < r.arrowShaftGapMin * leg->radius || along > r.arrowShaftGapMax * leg->radius) return std::nullopt;
                Point nearEnd = Distance(leg->first, cross) <= Distance(leg->second, cross) ? leg->first : leg->second;
                if (Distance(nearEnd, cross) > r.arrowTipGap * leg->radius) return std::nullopt;
                if (std::abs(Cross(dir, Minus(nearEnd, tip))) > r.arrowSidewaysGap * leg->radius) return std::nullopt;
            }

            // clean: the shaft (snapped to the axes around its middle), legs of their mean length and spread
            double angle = Snapped(heading, r.slantTolerance);
            if (angle != LineAngle(heading)) // snapped: keep the drawn direction (snapping works on lines)
            {
                Point mid = Times(Plus(tip, tail), 0.5);
                Point d{ std::cos(angle), std::sin(angle) };
                if (Dot(d, dir) < 0) d = Times(d, -1);
                tail = Minus(mid, Times(d, length / 2));
                tip = Plus(mid, Times(d, length / 2));
                heading = std::atan2(d.y, d.x);
            }
            double head = side[0]->radius + side[1]->radius; // the legs' mean full length
            double spread = (std::abs(alpha[0]) + std::abs(alpha[1])) / 2;
            auto wing = [&](double a) { return Point{ tip.x - head * std::cos(a), tip.y - head * std::sin(a) }; };
            return RecognizedShape{ RecognizedKind::Arrow, { tail, tip, wing(heading + spread), tip, wing(heading - spread) } };
        }
    }

    std::vector<Point> LocalPoints(std::vector<Point> const& stroke, Point origin)
    {
        std::vector<Point> p;
        p.reserve(stroke.size());
        for (Point q : stroke)
        {
            Point local = Minus(q, origin);
            if (!p.empty() && local == p.back()) continue;
            p.push_back(local);
        }
        return p;
    }

    double Extent(std::vector<Point> const& points)
    {
        if (points.empty()) return 0;
        double left = points[0].x, right = left, top = points[0].y, bottom = top;
        for (Point q : points)
        {
            left = std::min(left, q.x), right = std::max(right, q.x);
            top = std::min(top, q.y), bottom = std::max(bottom, q.y);
        }
        return std::max(right - left, bottom - top);
    }

    std::vector<Piece> StrokePieces(std::vector<Point> const& p, ShapeRules const& rules)
    {
        std::vector<Piece> pieces;
        for (auto const& s : FitPolyline(p, rules.maxSides, rules.lineMaxDet))
        {
            // the ends in drawing order: by where the piece's first and last points project on its axis
            Point d = s.Direction();
            bool forward = Dot(Minus(p[s.start], s.center), d) <= Dot(Minus(p[s.end], s.center), d);
            pieces.push_back(forward ? Piece{ s, s.first, s.second } : Piece{ s, s.second, s.first });
        }
        return pieces;
    }

    Piece LinePiece(Point from, Point to)
    {
        std::vector<Point> ends{ from, to };
        return { Segment::Of(ends, 0, 1, Inertia::Of(ends, 0, 1)), from, to };
    }

    std::optional<RecognizedShape> PolygonShape(std::vector<Piece> const& pieces, ShapeRules const& rules)
    {
        if (auto shape = Rectangle(pieces, rules)) return shape;
        if (auto shape = Arrow(pieces, rules)) return shape;
        return ClosedPolygon(pieces, rules);
    }

    double Snapped(double angle, double tolerance)
    {
        angle = LineAngle(angle);
        if (std::abs(angle) < tolerance) return 0;
        if (std::abs(angle) > Pi / 2 - tolerance) return Pi / 2;
        return angle;
    }
}
