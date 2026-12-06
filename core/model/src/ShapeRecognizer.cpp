#include "xournal/model/ShapeRecognizer.h"

#include "ShapeFit.h"

#include "xournal/model/ToolGeometry.h"

#include <algorithm>
#include <cmath>

namespace xournal
{
    using namespace shapefit;

    namespace
    {
        constexpr double Pi = std::numbers::pi;

        Point Plus(Point a, Point b) { return { a.x + b.x, a.y + b.y }; }
        Point Minus(Point a, Point b) { return { a.x - b.x, a.y - b.y }; }
        Point Times(Point a, double k) { return { a.x * k, a.y * k }; }
        double Dot(Point a, Point b) { return a.x * b.x + a.y * b.y; }
        double Cross(Point a, Point b) { return a.x * b.y - a.y * b.x; }
        double Distance(Point a, Point b) { return std::hypot(a.x - b.x, a.y - b.y); }

        /// A piece's ends in the order it was drawn (by where its first and last points project on its axis).
        struct Drawn
        {
            Point from, to;
        };

        Drawn DrawnEnds(Segment const& s, std::vector<Point> const& p)
        {
            Point d = s.Direction();
            bool forward = Dot(Minus(p[s.start], s.center), d) <= Dot(Minus(p[s.end], s.center), d);
            return forward ? Drawn{ s.first, s.second } : Drawn{ s.second, s.first };
        }

        Segment WithAngle(Segment s, double angle)
        {
            s.angle = angle;
            return s;
        }

        /// Snaps a line's angle to the axes (0 or pi/2) within the tolerance.
        double Snapped(double angle, double tolerance)
        {
            angle = LineAngle(angle);
            if (std::abs(angle) < tolerance) return 0;
            if (std::abs(angle) > Pi / 2 - tolerance) return Pi / 2;
            return angle;
        }

        std::optional<RecognizedShape> Line(Segment const& s, std::vector<Point> const& p, ShapeRules const& r)
        {
            Drawn ends = DrawnEnds(s, p);
            double angle = LineAngle(s.angle);
            if (std::abs(angle) < r.slantTolerance) ends.from.y = ends.to.y = s.center.y;
            else if (std::abs(angle) > Pi / 2 - r.slantTolerance) ends.from.x = ends.to.x = s.center.x;
            return RecognizedShape{ RecognizedKind::Line, { ends.from, ends.to } };
        }

        std::optional<RecognizedShape> Rectangle(std::vector<Segment> const& s, std::vector<Point> const& p, ShapeRules const& r)
        {
            if (s.size() != 4) return std::nullopt;
            double sin4 = 0, cos4 = 0;
            for (size_t i = 0; i < 4; ++i)
            {
                Segment const& a = s[i];
                Segment const& b = s[(i + 1) % 4];
                double corner = std::abs(LineAngle(a.angle - b.angle));
                if (std::abs(corner - Pi / 2) > r.rectangleAngleTolerance) return std::nullopt;
                if (Distance(DrawnEnds(a, p).to, DrawnEnds(b, p).from) > r.rectangleGapTolerance * (a.radius + b.radius)) return std::nullopt;
                sin4 += std::sin(4 * a.angle); // the sides' directions modulo 90 degrees, averaged
                cos4 += std::cos(4 * a.angle);
            }
            double slant = std::atan2(sin4, cos4) / 4;
            if (std::abs(slant) < r.slantTolerance) slant = 0;
            std::vector<Segment> sides;
            for (auto const& side : s)
            {
                // the side's direction: the slant or the slant + 90 degrees, whichever it is drawn closer to
                bool across = std::abs(LineAngle(side.angle - slant)) > Pi / 4;
                sides.push_back(WithAngle(side, across ? slant + Pi / 2 : slant));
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

        std::optional<RecognizedShape> ClosedPolygon(std::vector<Segment> const& s, std::vector<Point> const& p, ShapeRules const& r)
        {
            size_t n = s.size();
            if (n != 3 && n != 4) return std::nullopt;
            std::vector<Point> corners;
            for (size_t i = 0; i < n; ++i)
            {
                Segment const& a = s[(i + n - 1) % n];
                Segment const& b = s[i];
                Point c;
                if (!Intersection(a, b, c)) return std::nullopt;
                double tolerance = r.polygonGapTolerance * (a.radius + b.radius);
                if (Distance(DrawnEnds(a, p).to, c) > tolerance || Distance(DrawnEnds(b, p).from, c) > tolerance) return std::nullopt;
                corners.push_back(c);
            }
            corners.push_back(corners.front());
            return RecognizedShape{ n == 3 ? RecognizedKind::Triangle : RecognizedKind::Quadrilateral, corners };
        }

        std::optional<RecognizedShape> Arrow(std::vector<Segment> const& s, ShapeRules const& r)
        {
            size_t n = s.size();
            if (n != 3 && n != 4) return std::nullopt;
            size_t shaftIndex = 0;
            for (size_t i = 1; i < n; ++i) if (s[i].radius > s[shaftIndex].radius) shaftIndex = i;
            if (shaftIndex != 0 && shaftIndex != n - 1) return std::nullopt; // the shaft is drawn first or last
            Segment const& shaft = s[shaftIndex];
            std::vector<Segment const*> legs;
            for (size_t i = 0; i < n; ++i) if (i != shaftIndex) legs.push_back(&s[i]);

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

        /// The mean of f over the stroke, each segment weighted by its length (f at its middle).
        template <class F> double AlongStroke(std::vector<Point> const& p, F f)
        {
            double sum = 0, mass = 0;
            for (size_t i = 0; i + 1 < p.size(); ++i)
            {
                double l = Distance(p[i], p[i + 1]);
                sum += l * f(Times(Plus(p[i], p[i + 1]), 0.5));
                mass += l;
            }
            return mass > 0 ? sum / mass : 0;
        }

        std::optional<RecognizedShape> Circle(std::vector<Point> const& p, Inertia const& all, ShapeRules const& r)
        {
            double radius = all.Radius();
            if (all.Det() < r.circleMinDet || radius <= 0) return std::nullopt;
            Point c = all.Center();
            double score = AlongStroke(p, [&](Point m) { return std::abs(Distance(m, c) / radius - 1); });
            if (score >= r.circleMaxScore) return std::nullopt;
            return RecognizedShape{ RecognizedKind::Circle, EllipseOutline(c, radius, radius) };
        }

        std::optional<RecognizedShape> Ellipse(std::vector<Point> const& p, Inertia const& all, ShapeRules const& r)
        {
            if (all.Det() < r.ellipseMinDet) return std::nullopt;
            Point c = all.Center();
            double turn = 0; // how far the stroke goes around its center
            for (size_t i = 0; i + 1 < p.size(); ++i)
            {
                Point a = Minus(p[i], c), b = Minus(p[i + 1], c);
                turn += std::atan2(Cross(a, b), Dot(a, b));
            }
            if (std::abs(turn) < r.ellipseMinTurn * 2 * Pi) return std::nullopt;
            double angle = LineAngle(std::atan2(2 * all.Xy(), all.Xx() - all.Yy()) / 2);
            Point u{ std::cos(angle), std::sin(angle) }, v{ -u.y, u.x };
            double uLow = 0, uHigh = 0, vLow = 0, vHigh = 0;
            for (Point q : p)
            {
                double pu = Dot(Minus(q, c), u), pv = Dot(Minus(q, c), v);
                uLow = std::min(uLow, pu), uHigh = std::max(uHigh, pu);
                vLow = std::min(vLow, pv), vHigh = std::max(vHigh, pv);
            }
            double a = (uHigh - uLow) / 2, b = (vHigh - vLow) / 2;
            if (a <= 0 || b <= 0) return std::nullopt;
            Point center = Plus(c, Plus(Times(u, (uHigh + uLow) / 2), Times(v, (vHigh + vLow) / 2)));
            double score = AlongStroke(p, [&](Point m) {
                Point d = Minus(m, center);
                return std::abs(std::hypot(Dot(d, u) / a, Dot(d, v) / b) - 1);
            });
            if (score >= r.ellipseMaxScore) return std::nullopt;
            double snapped = Snapped(angle, r.slantTolerance);
            if (snapped == 0) return RecognizedShape{ RecognizedKind::Ellipse, EllipseOutline(center, a, b) };
            if (snapped == Pi / 2) return RecognizedShape{ RecognizedKind::Ellipse, EllipseOutline(center, b, a) };
            return RecognizedShape{ RecognizedKind::Ellipse, EllipseOutline(center, a, b, angle) };
        }

        std::optional<RecognizedShape> Recognize(std::vector<Point> const& p, ShapeRules const& r)
        {
            auto pieces = FitPolyline(p, r.maxSides, r.lineMaxDet);
            if (!pieces.empty())
            {
                if (auto shape = Rectangle(pieces, p, r)) return shape;
                if (auto shape = Arrow(pieces, r)) return shape;
                if (auto shape = ClosedPolygon(pieces, p, r)) return shape;
                if (pieces.size() == 1) return Line(pieces.front(), p, r);
            }
            Inertia all = Inertia::Of(p, 0, p.size() - 1);
            if (auto shape = Circle(p, all, r)) return shape;
            return Ellipse(p, all, r);
        }
    }

    std::optional<RecognizedShape> RecognizeShape(std::vector<Point> const& stroke, ShapeRules const& rules)
    {
        // measured from the first point (the moments' squares stay small), repeated points dropped
        if (stroke.empty()) return std::nullopt;
        Point origin = stroke.front();
        std::vector<Point> p;
        double left = 0, right = 0, top = 0, bottom = 0;
        for (Point q : stroke)
        {
            Point local = Minus(q, origin);
            if (!p.empty() && local == p.back()) continue;
            p.push_back(local);
            left = std::min(left, local.x), right = std::max(right, local.x);
            top = std::min(top, local.y), bottom = std::max(bottom, local.y);
        }
        if (p.size() < 3 || std::max(right - left, bottom - top) < rules.minSize) return std::nullopt;
        auto shape = Recognize(p, rules);
        if (shape)
        {
            for (auto& q : shape->points) q = Plus(q, origin);
        }
        return shape;
    }
}
