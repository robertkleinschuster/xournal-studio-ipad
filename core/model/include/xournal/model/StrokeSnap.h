#pragma once

// Snapping a finished stroke (TestFlight feedback 2026-12-10: "Gezeichnete Linien automatisch verbinden und Snapping auf
// horizontal/vertikal, alles ein- und ausschaltbar"): two independent aids, each a switch of the pen.
//
// - Ends: a stroke's first and last point that lie within `radius` of another stroke are moved onto it - onto that
//   stroke's end when one is within reach (an axis corner closes exactly), else onto the nearest point of its line (a
//   line ending on another one). A freehand stroke bends smoothly towards the new end: the move fades out along the
//   stroke over at most four radii (and half its length), so the rest of the writing stays where it was drawn.
// - Axes: a straight line (two points: held to straighten, or along nothing else) within `axisDegrees` of horizontal or
//   vertical becomes exactly that, turning about the end that is connected (else its start, where the Pencil came down).
//   A line connected at both ends stays as connected.
//
// Ends first, then axes. Pure geometry in page units; the app passes the strokes near the ends (Neighbours).

#include "xournal/model/Geometry.h"
#include "xournal/model/InkStore.h"

#include <vector>

namespace xournal
{
    namespace StrokeSnap
    {
        struct Options
        {
            bool ends = false;
            bool axes = false;
            double radius = 0;        // page units: how far an end reaches for another stroke
            double axisDegrees = 6;   // how far from horizontal/vertical a line is still taken as meant to be
        };

        /// `points` snapped; `straight`: the stroke is a line of two points (only lines snap to the axes).
        std::vector<Point> Apply(std::vector<Point> points, bool straight, std::vector<std::vector<Point>> const& others,
            Options const& options);

        /// The drawn lines of the page's strokes that reach within `radius` of `a` or `b` (the new stroke's ends).
        std::vector<std::vector<Point>> Neighbours(InkStore const& ink, Point a, Point b, double radius);
    }
}
