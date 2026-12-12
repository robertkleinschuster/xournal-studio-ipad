#pragma once

// Geometry of the editor's tools (pure, unit-tested; ported from the Windows app's InkPages model/Geometry and
// Xournal++'s selection rules): the lasso's hit test, the selection's frame with its corner handles and what dragging
// them does, and the outlines of the shapes.

#include "xournal/model/Geometry.h"

#include <vector>
#include <optional>

namespace xournal
{
    /// Whether a point is inside a polygon (even-odd rule; the polygon closes itself).
    bool InPolygon(std::vector<Point> const& polygon, Point p);

    /// Xournal++'s lasso rule (Element::isInSelection): a stroke is selected when all its points are inside the lasso,
    /// a text or picture when all four corners of its area are.
    bool AllInPolygon(std::vector<Point> const& polygon, std::vector<Point> const& points);
    bool RectInPolygon(std::vector<Point> const& polygon, Rect const& r);

    /// The rectangle around both (an empty `a` is no rectangle: then `b`).
    Rect Union(Rect const& a, Rect const& b);
    bool Intersects(Rect const& a, Rect const& b);

    enum class Handle { None, Move, TopLeft, TopRight, BottomRight, BottomLeft };

    /// The selection's frame: what is selected with a margin, and the corner handles (scaling); sizes in page units
    /// (the caller makes them a constant size on the screen by dividing by the zoom).
    struct SelectionFrame
    {
        Rect bounds;          // what is selected
        double margin = 4;    // the frame around it
        double handle = 10;   // a corner handle's side

        Rect Frame() const;
        Rect HandleRect(Handle h) const;
        /// What a point grabs: a corner handle (a little more than drawn: easy to hit with a pen), the inside, nothing.
        Handle At(Point p) const;
        /// The transform of dragging `grabbed` from `from` to `to`: a move, or a proportional scale around the opposite
        /// corner (the corner follows the pointer's larger relative change; never smaller than a few units, never mirrored).
        Matrix Drag(Handle grabbed, Point from, Point to) const;
        /// Drag a picture with its actual edges snapping to the page within `distance` (page units).
        /// Moving snaps each axis independently; scaling snaps the dragged corner's nearest edge, keeping proportions
        /// and the opposite frame corner fixed. Beyond the distance it is a free drag, not a page clamp.
        Matrix DragOnPage(Handle grabbed, Point from, Point to, Size page, double distance) const;
    };

    /// A single line or arrow: endpoint handles and a narrow hit area along its shaft.
    /// TopLeft/BottomRight name the start/end; sizes are page units at the current zoom.
    struct LineFrame
    {
        Point start, end;
        double radius = 10;
        Handle At(Point p) const;
        Matrix Drag(Handle grabbed, Point from, Point to) const;
    };
    /// Exact straight strokes and the five-point arrow outline; never approximate handwriting.
    std::optional<LineFrame> LineFrameOf(std::vector<Point> const& points);

    enum class ShapeKind { Line, Arrow, Rectangle, Ellipse };

    /// The outline of a shape dragged from `start` to `end`, as Xournal++'s shape tools write it (one stroke each): a line
    /// two points, an arrow line and head as one polyline (the head grows with the pen's width), a rectangle closed, an
    /// ellipse in the box closed exactly.
    std::vector<Point> ShapeOutline(ShapeKind kind, Point start, Point end, double penWidth);

    /// An ellipse around `center` with radii `rx` (along `angle`, radians) and `ry`, closed exactly in 73 points.
    std::vector<Point> EllipseOutline(Point center, double rx, double ry, double angle = 0);
}
