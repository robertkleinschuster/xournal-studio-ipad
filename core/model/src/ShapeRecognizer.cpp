#include "xournal/model/ShapeRecognizer.h"

#include "ShapePolygon.h"

#include "xournal/model/ToolGeometry.h"

#include <algorithm>
#include <cmath>

namespace xournal
{
    using namespace shapefit;

    namespace
    {
        constexpr double Pi = std::numbers::pi;

        std::optional<RecognizedShape> Line(Piece const& piece, ShapeRules const& r)
        {
            Point from = piece.from, to = piece.to;
            Segment const& s = piece.segment;
            double angle = LineAngle(s.angle);
            if (std::abs(angle) < r.slantTolerance) from.y = to.y = s.center.y;
            else if (std::abs(angle) > Pi / 2 - r.slantTolerance) from.x = to.x = s.center.x;
            return RecognizedShape{ RecognizedKind::Line, { from, to } };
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
            auto pieces = StrokePieces(p, r);
            if (!pieces.empty())
            {
                if (auto shape = PolygonShape(pieces, r)) return shape;
                if (pieces.size() == 1) return Line(pieces.front(), r);
            }
            Inertia all = Inertia::Of(p, 0, p.size() - 1);
            if (auto shape = Circle(p, all, r)) return shape;
            return Ellipse(p, all, r);
        }
    }

    std::optional<RecognizedShape> RecognizeShape(std::vector<Point> const& stroke, ShapeRules const& rules)
    {
        if (stroke.empty()) return std::nullopt;
        Point origin = stroke.front();
        std::vector<Point> p = LocalPoints(stroke, origin);
        if (p.size() < 3 || Extent(p) < rules.minSize) return std::nullopt;
        auto shape = Recognize(p, rules);
        if (shape)
        {
            for (auto& q : shape->points) q = Plus(q, origin);
        }
        return shape;
    }
}
