#pragma once

// The straight-piece shapes of the recognizer (ShapeRecognizer.h, rules 1: rectangle, arrow, closed polygon), shared by
// the one-stroke recognizer and the joining of consecutive strokes (ShapeQueue.h) - internal to the core.
//
// A piece is a straight part of what was drawn with its ends in drawing order (`from`, `to`). In one stroke the order
// is the stroke's; where strokes are joined, each stroke may have been drawn either way round (ShapeQueue orients
// them before asking these rules).

#include "ShapeFit.h"

#include "xournal/model/ShapeRecognizer.h"

#include <cmath>
#include <optional>
#include <vector>

namespace xournal::shapefit
{
    inline Point Plus(Point a, Point b) { return { a.x + b.x, a.y + b.y }; }
    inline Point Minus(Point a, Point b) { return { a.x - b.x, a.y - b.y }; }
    inline Point Times(Point a, double k) { return { a.x * k, a.y * k }; }
    inline double Dot(Point a, Point b) { return a.x * b.x + a.y * b.y; }
    inline double Cross(Point a, Point b) { return a.x * b.y - a.y * b.x; }
    inline double Distance(Point a, Point b) { return std::hypot(a.x - b.x, a.y - b.y); }

    struct Piece
    {
        Segment segment;
        Point from, to;

        /// The same piece drawn the other way round.
        Piece Reversed() const { return { segment, to, from }; }
    };

    /// The stroke's points relative to `origin` (the moments' squares stay small), repeated points dropped.
    std::vector<Point> LocalPoints(std::vector<Point> const& stroke, Point origin);
    /// The larger side of the points' bounding box.
    double Extent(std::vector<Point> const& points);

    /// The stroke as straight pieces (FitPolyline with the rules' limits), ends in drawing order; empty: not straight
    /// pieces.
    std::vector<Piece> StrokePieces(std::vector<Point> const& points, ShapeRules const& rules);
    /// A straight line drawn from `from` to `to` as a piece (a recognized line, queued for joining).
    Piece LinePiece(Point from, Point to);

    /// Rectangle, arrow, closed polygon - in that order, the first that matches - of 3 or 4 consecutive pieces (the
    /// last followed by the first for the closed shapes).
    std::optional<RecognizedShape> PolygonShape(std::vector<Piece> const& pieces, ShapeRules const& rules);

    /// Snaps a line's angle to the axes (0 or pi/2) within the tolerance.
    double Snapped(double angle, double tolerance);
}
