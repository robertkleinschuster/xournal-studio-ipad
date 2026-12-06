#pragma once

// Strokes as a hand draws them, for the shape recognizer's tests: a path sampled as the Apple Pencil samples it (every
// 1-3 points, the speed changing along the way), wobbling sideways by a few tenths of a percent to about two percent
// of the shape, its corners rounded (a moving mean over a few samples, as a hand slows down and turns). Deterministic:
// the same arguments give the same points, so every expectation is reproducible.

#include "xournal/model/Geometry.h"

#include <algorithm>
#include <cmath>
#include <numbers>
#include <vector>

namespace xournal::tests::hand
{
    struct Style
    {
        double wobble = 1.0;  // sideways amplitude (page points)
        double step = 1.5;    // mean distance between samples
        int rounding = 3;     // samples on either side averaged at every point (corners)
        double phase = 0;     // varies the wobble between strokes
    };

    /// The path through `vertices` as drawn.
    inline std::vector<Point> Through(std::vector<Point> const& vertices, Style const& style = {})
    {
        std::vector<Point> raw;
        double travelled = 0;
        for (size_t i = 0; i + 1 < vertices.size(); ++i)
        {
            Point a = vertices[i], b = vertices[i + 1];
            double length = std::hypot(b.x - a.x, b.y - a.y);
            if (length == 0) continue;
            Point n{ -(b.y - a.y) / length, (b.x - a.x) / length };
            for (double s = 0; s < length;)
            {
                double t = travelled + s;
                double side = style.wobble * (0.6 * std::sin(t / 13 + style.phase) + 0.4 * std::sin(t / 5.1 + 2.1 + 2 * style.phase));
                raw.push_back({ a.x + (b.x - a.x) * s / length + n.x * side, a.y + (b.y - a.y) * s / length + n.y * side });
                s += style.step * (1 + 0.5 * std::sin(t / 40 + style.phase));
            }
            travelled += length;
        }
        raw.push_back(vertices.back());
        if (style.rounding <= 0) return raw;
        std::vector<Point> out;
        int n = static_cast<int>(raw.size());
        for (int i = 0; i < n; ++i)
        {
            Point sum{};
            int count = 0, w = std::min({ style.rounding, i, n - 1 - i }); // symmetric: the ends stay where they are
            for (int k = i - w; k <= i + w; ++k, ++count)
            {
                sum.x += raw[static_cast<size_t>(k)].x;
                sum.y += raw[static_cast<size_t>(k)].y;
            }
            out.push_back({ sum.x / count, sum.y / count });
        }
        return out;
    }

    /// An elliptic arc around `c` (radii along the turned axes), from `from` degrees over `sweep` degrees, its radius
    /// wobbling by `style.wobble`.
    inline std::vector<Point> Arc(Point c, double rx, double ry, double turn, double from, double sweep, Style const& style = {})
    {
        constexpr double Degree = std::numbers::pi / 180;
        std::vector<Point> out;
        double ct = std::cos(turn * Degree), st = std::sin(turn * Degree);
        double perimeter = std::numbers::pi * (rx + ry) * std::abs(sweep) / 360;
        int count = std::max(8, static_cast<int>(perimeter / style.step));
        for (int i = 0; i <= count; ++i)
        {
            double t = (from + sweep * i / count) * Degree;
            double s = perimeter * i / count;
            double k = 1 + style.wobble / std::max(rx, ry) * (0.6 * std::sin(s / 13 + style.phase) + 0.4 * std::sin(s / 5.1 + 2.1));
            double u = rx * k * std::cos(t), v = ry * k * std::sin(t);
            out.push_back({ c.x + u * ct - v * st, c.y + u * st + v * ct });
        }
        return out;
    }
}
