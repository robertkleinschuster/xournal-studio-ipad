#include "xournal/model/StrokeCut.h"

#include "xournal/base/Text.h"
#include "xournal/model/XoppFormat.h"

#include <algorithm>
#include <cmath>
#include <string>

namespace xournal::StrokeCut
{
    namespace
    {
        constexpr double MinPieceLength = 0.01; // shorter remains would only be a dot

        // The stroke as read for cutting: points with their coordinates' text, the width tokens (the first is the
        // stroke's width; per-segment widths follow, as upstream reads "width" or MrWriter's "pressures").
        struct Source
        {
            std::vector<Point> points;
            std::vector<std::wstring> coordinates; // "x y" of each point, as in the file
            std::vector<std::wstring> widths;
            std::vector<double> widthValues;
            bool perSegment = false;

            // The drawn width of segment i (upstream: widths[min(i + 1, n - 1)] with per-segment widths).
            double SegmentWidth(size_t segment) const { return widthValues[WidthIndex(segment)]; }
            size_t WidthIndex(size_t segment) const { return perSegment ? std::min(segment + 1, widths.size() - 1) : 0; }
        };

        std::optional<Source> Read(XmlElement const& e)
        {
            Source s;
            std::wstring value = e.Value();
            auto tokens = SplitWhitespace(value);
            if (tokens.size() % 2 != 0)
            {
                return std::nullopt; // a stray number: never cut (it would be lost)
            }
            for (size_t i = 0; i + 1 < tokens.size(); i += 2)
            {
                auto x = XoppFormat::ReadNumber(tokens[i]), y = XoppFormat::ReadNumber(tokens[i + 1]);
                if (!x || !y)
                {
                    return std::nullopt;
                }
                s.points.push_back({ *x, *y });
                s.coordinates.push_back(std::wstring(tokens[i]) + L" " + std::wstring(tokens[i + 1]));
            }
            std::wstring width = e.AttributeOr(L"width", L"1");
            auto widthTokens = SplitWhitespace(width);
            if (auto pressures = e.Attribute(L"pressures"))
            {
                std::wstring first = widthTokens.empty() ? std::wstring(L"1") : std::wstring(widthTokens[0]);
                s.widths.push_back(first);
                for (auto t : SplitWhitespace(*pressures)) s.widths.emplace_back(t);
            }
            else
            {
                for (auto t : widthTokens) s.widths.emplace_back(t);
            }
            if (s.widths.empty())
            {
                s.widths.push_back(L"1");
            }
            for (auto const& w : s.widths)
            {
                auto v = XoppFormat::ReadNumber(w);
                if (!v)
                {
                    return std::nullopt;
                }
                s.widthValues.push_back(*v > 0 ? *v : 1);
            }
            s.perSegment = s.widths.size() > 1;
            if (s.points.empty())
            {
                return std::nullopt;
            }
            return s;
        }

        // A point of a piece: an original point (`source` >= 0) or a cut point; `segment` is the original segment that
        // starts at it (its width is the width of the piece's segment from here).
        struct Vertex
        {
            Point p;
            int source = -1;
            size_t segment = 0;
        };
        using Piece = std::vector<Vertex>;
        using Interval = std::optional<std::pair<double, double>>;

        double Distance(Point a, Point b) { return std::hypot(a.x - b.x, a.y - b.y); }

        // The part [t1, t2] of segment a->b inside the circle, or nothing.
        Interval InsideCircle(Point a, Point b, Point c, double r)
        {
            double dx = b.x - a.x, dy = b.y - a.y;
            double fx = a.x - c.x, fy = a.y - c.y;
            double qa = dx * dx + dy * dy;
            double qc = fx * fx + fy * fy - r * r;
            if (qa < 1e-12)
            {
                return qc < 0 ? Interval(std::pair(0.0, 1.0)) : std::nullopt; // a zero-length segment
            }
            double qb = 2 * (dx * fx + dy * fy);
            double disc = qb * qb - 4 * qa * qc;
            if (disc <= 0)
            {
                return std::nullopt; // passes by (or only touches)
            }
            double root = std::sqrt(disc);
            double t1 = (-qb - root) / (2 * qa), t2 = (-qb + root) / (2 * qa);
            if (t2 <= 0 || t1 >= 1)
            {
                return std::nullopt;
            }
            return std::pair(std::max(0.0, t1), std::min(1.0, t2));
        }

        // The part [t1, t2] of segment a->b inside the square of half side h around c (Liang-Barsky), or nothing.
        Interval InsideSquare(Point a, Point b, Point c, double h)
        {
            double dx = b.x - a.x, dy = b.y - a.y;
            double t1 = 0, t2 = 1;
            auto clip = [&](double p, double q) // p * t <= q
            {
                if (std::abs(p) < 1e-12) return q > 0;
                double t = q / p;
                if (p < 0) t1 = std::max(t1, t);
                else t2 = std::min(t2, t);
                return t1 < t2;
            };
            if (!clip(-dx, a.x - (c.x - h)) || !clip(dx, (c.x + h) - a.x) || !clip(-dy, a.y - (c.y - h)) ||
                !clip(dy, (c.y + h) - a.y))
            {
                return std::nullopt;
            }
            return std::pair(t1, t2);
        }

        Vertex At(Vertex const& a, Vertex const& b, double t)
        {
            return { { a.p.x + t * (b.p.x - a.p.x), a.p.y + t * (b.p.y - a.p.y) }, -1, a.segment };
        }

        void Close(Piece& piece, std::vector<Piece>& pieces)
        {
            double length = 0;
            for (size_t i = 1; i < piece.size(); ++i) length += Distance(piece[i - 1].p, piece[i].p);
            if (piece.size() >= 2 && length >= MinPieceLength)
            {
                pieces.push_back(std::move(piece));
            }
            piece.clear();
        }

        // Cuts one piece at one circle: nothing when it is not touched.
        std::optional<std::vector<Piece>> CutPiece(Piece const& v, Source const& s, Point c, double r, EraserShape shape)
        {
            auto insideOf = [&](Point a, Point b, double reach)
            {
                return shape == EraserShape::Square ? InsideSquare(a, b, c, reach) : InsideCircle(a, b, c, reach);
            };
            auto within = [&](Point p, double reach)
            {
                return shape == EraserShape::Square ? std::abs(p.x - c.x) < reach && std::abs(p.y - c.y) < reach
                                                    : Distance(p, c) < reach;
            };
            std::vector<Piece> pieces;
            Piece current;
            bool touched = false;
            auto padding = [&](size_t i) { return s.SegmentWidth(v[i].segment) / 2; };
            if (!within(v[0].p, r + padding(0)))
            {
                current.push_back(v[0]);
            }
            for (size_t i = 1; i < v.size(); ++i)
            {
                Vertex const& a = v[i - 1];
                Vertex const& b = v[i];
                auto inside = insideOf(a.p, b.p, r + padding(i - 1));
                if (current.empty() && (!inside || inside->first > 0))
                {
                    current.push_back(a);
                }
                if (!inside)
                {
                    current.push_back(b);
                    continue;
                }
                touched = true;
                auto [t1, t2] = *inside;
                if (t1 > 0)
                {
                    current.push_back(At(a, b, t1));
                }
                Close(current, pieces);
                if (t2 < 1)
                {
                    current.push_back(At(a, b, t2));
                    current.push_back(b);
                }
            }
            if (!touched)
            {
                return std::nullopt;
            }
            Close(current, pieces);
            return pieces;
        }

        XmlElementPtr Write(XmlElement const& original, Source const& s, Piece const& piece)
        {
            auto e = original.Clone();
            std::wstring coordinates;
            for (auto const& v : piece)
            {
                if (!coordinates.empty()) coordinates += L' ';
                coordinates += v.source >= 0 ? s.coordinates[static_cast<size_t>(v.source)]
                                             : XoppFormat::FormatNumber(v.p.x) + L" " + XoppFormat::FormatNumber(v.p.y);
            }
            e->SetValue(std::move(coordinates));
            if (s.perSegment)
            {
                std::wstring widths = s.widths[0];
                for (size_t i = 0; i + 1 < piece.size(); ++i) widths += L" " + s.widths[s.WidthIndex(piece[i].segment)];
                e->SetAttribute(L"width", std::move(widths));
                e->RemoveAttribute(L"pressures");
            }
            return e;
        }
    }

    std::optional<std::vector<XmlElementPtr>> Erase(XmlElement const& stroke, std::vector<Point> const& centers, double radius,
        EraserShape shape)
    {
        auto source = Read(stroke);
        if (!source)
        {
            return std::nullopt;
        }
        Source const& s = *source;
        if (s.points.size() == 1) // a dot
        {
            for (Point c : centers)
            {
                double reach = radius + s.SegmentWidth(0) / 2;
                bool hit = shape == EraserShape::Square
                    ? std::abs(s.points[0].x - c.x) < reach && std::abs(s.points[0].y - c.y) < reach
                    : Distance(s.points[0], c) < reach;
                if (hit) return std::vector<XmlElementPtr>{};
            }
            return std::nullopt;
        }
        Piece all;
        for (size_t i = 0; i < s.points.size(); ++i) all.push_back({ s.points[i], static_cast<int>(i), i });
        std::vector<Piece> pieces{ std::move(all) };
        bool touched = false;
        for (Point c : centers)
        {
            std::vector<Piece> next;
            for (Piece const& piece : pieces)
            {
                auto cut = CutPiece(piece, s, c, radius, shape);
                if (!cut)
                {
                    next.push_back(piece);
                    continue;
                }
                touched = true;
                next.insert(next.end(), cut->begin(), cut->end());
            }
            pieces = std::move(next);
            if (pieces.empty()) break;
        }
        if (!touched)
        {
            return std::nullopt;
        }
        std::vector<XmlElementPtr> result;
        for (auto const& piece : pieces) result.push_back(Write(stroke, s, piece));
        return result;
    }
}
