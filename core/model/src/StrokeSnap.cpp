#include "xournal/model/StrokeSnap.h"

#include <algorithm>
#include <cmath>
#include <numbers>
#include <optional>
#include <set>

namespace xournal
{
    namespace
    {
        double Distance(Point a, Point b) { return std::hypot(a.x - b.x, a.y - b.y); }

        Point NearestOnSegment(Point p, Point a, Point b)
        {
            double dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy;
            if (len2 <= 0) return a;
            double t = std::clamp(((p.x - a.x) * dx + (p.y - a.y) * dy) / len2, 0.0, 1.0);
            return { a.x + t * dx, a.y + t * dy };
        }

        // Where an end goes: the nearest end of another stroke within reach, else the nearest point of a line.
        std::optional<Point> Target(Point end, std::vector<std::vector<Point>> const& others, double radius)
        {
            std::optional<Point> best;
            double bestDistance = radius;
            for (auto const& line : others)
            {
                if (line.empty()) continue;
                for (Point candidate : { line.front(), line.back() })
                {
                    double d = Distance(end, candidate);
                    if (d <= bestDistance) bestDistance = d, best = candidate;
                }
            }
            if (best) return best;
            for (auto const& line : others)
            {
                for (size_t i = 1; i < line.size(); ++i)
                {
                    Point candidate = NearestOnSegment(end, line[i - 1], line[i]);
                    double d = Distance(end, candidate);
                    if (d <= bestDistance) bestDistance = d, best = candidate;
                }
            }
            return best;
        }

        // Moves the first (atStart) or last point by `shift`, fading out along the stroke over `reach`.
        void Bend(std::vector<Point>& points, bool atStart, Point shift, double reach)
        {
            std::vector<Point> const drawn = points; // distances along the stroke as drawn, not as it is being moved
            size_t n = points.size();
            double walked = 0;
            for (size_t k = 0; k < n; ++k)
            {
                size_t i = atStart ? k : n - 1 - k;
                if (k > 0)
                {
                    size_t previous = atStart ? i - 1 : i + 1;
                    walked += Distance(drawn[i], drawn[previous]);
                }
                double w = reach > 0 ? 1 - walked / reach : (k == 0 ? 1 : 0);
                if (w <= 0) break;
                points[i].x += shift.x * w;
                points[i].y += shift.y * w;
            }
        }

        double Length(std::vector<Point> const& points)
        {
            double length = 0;
            for (size_t i = 1; i < points.size(); ++i) length += Distance(points[i - 1], points[i]);
            return length;
        }
    }

    std::vector<Point> StrokeSnap::Apply(std::vector<Point> points, bool straight, std::vector<std::vector<Point>> const& others,
        Options const& options)
    {
        if (points.size() < 2) return points;
        bool startHeld = false, endHeld = false;
        if (options.ends && options.radius > 0)
        {
            // Both targets from the stroke as drawn: moving one end never decides where the other goes.
            auto startTarget = Target(points.front(), others, options.radius);
            auto endTarget = Target(points.back(), others, options.radius);
            double reach = std::min(4 * options.radius, Length(points) / 2);
            if (straight && startTarget && endTarget && Distance(*startTarget, *endTarget) < options.radius)
            {
                endTarget.reset(); // both ends onto (nearly) one point: the line would vanish
            }
            if (straight)
            {
                if (startTarget) points.front() = *startTarget;
                if (endTarget) points.back() = *endTarget;
            }
            else
            {
                if (startTarget) Bend(points, true, { startTarget->x - points.front().x, startTarget->y - points.front().y }, reach);
                if (endTarget) Bend(points, false, { endTarget->x - points.back().x, endTarget->y - points.back().y }, reach);
                if (startTarget) points.front() = *startTarget; // exactly, whatever the other end's fading added
                if (endTarget) points.back() = *endTarget;
            }
            startHeld = startTarget.has_value();
            endHeld = endTarget.has_value();
        }
        if (options.axes && straight && points.size() == 2 && !(startHeld && endHeld))
        {
            Point& a = points.front();
            Point& b = points.back();
            double angle = std::atan2(std::abs(b.y - a.y), std::abs(b.x - a.x)) * 180 / std::numbers::pi; // 0 = horizontal
            Point anchor = endHeld ? b : a;
            Point& moving = endHeld ? a : b;
            double length = Distance(a, b);
            if (angle <= options.axisDegrees)
            {
                moving = { anchor.x + (moving.x >= anchor.x ? length : -length), anchor.y };
            }
            else if (angle >= 90 - options.axisDegrees)
            {
                moving = { anchor.x, anchor.y + (moving.y >= anchor.y ? length : -length) };
            }
        }
        return points;
    }

    bool StrokeSnap::IsDrawing(std::vector<Point> const& points, double radius)
    {
        if (points.size() < 2) return false;
        double minX = points[0].x, maxX = minX, minY = points[0].y, maxY = minY;
        for (Point p : points)
        {
            minX = std::min(minX, p.x), maxX = std::max(maxX, p.x);
            minY = std::min(minY, p.y), maxY = std::max(maxY, p.y);
        }
        double w = maxX - minX, h = maxY - minY;
        return std::max(w, h) >= 5 * radius && Length(points) <= 2 * (w + h);
    }

    std::vector<std::vector<Point>> StrokeSnap::Neighbours(InkStore const& ink, Point a, Point b, double radius)
    {
        std::set<StrokeId> ids;
        for (Point p : { a, b })
        {
            for (StrokeId id : ink.Near(p, radius)) ids.insert(id);
        }
        std::vector<std::vector<Point>> lines;
        for (StrokeId id : ink.Order()) // drawing order: the same result whatever Near's order
        {
            if (ids.contains(id)) lines.push_back(ink.Get(id).shape.points);
        }
        return lines;
    }
}
