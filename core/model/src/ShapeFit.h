#pragma once

// The measurements the shape recognizer (ShapeRecognizer.h) decides with - internal to the core, tested through the
// recognizer and directly.
//
// Inertia: the moments of a polyline taken as a curve of uniform density (each segment exactly: its length, the
// integrals of x, y, x^2, xy, y^2 along it), so they add and subtract segment by segment. From them come the center,
// the covariance and the normalized determinant `Det` = 4 det(C) / trace(C)^2: 0 for points on a line, 1 for a curve
// spread equally in every direction (a circle). This is the measure of Xournal++'s recognizer (Inertia, after the
// original Xournal's by Denis Auroux); the moments here are exact per segment where upstream weights each segment's
// first point.
//
// Polyline fitting: the stroke is split into at most `maxSides` straight pieces, each with Det below the line limit,
// grown greedily from a seed and then balanced at the breaks (upstream's findPolygonal / optimizePolygonal, same
// procedure).

#include "xournal/model/Geometry.h"

#include <vector>

namespace xournal::shapefit
{
    struct Inertia
    {
        double mass = 0, sx = 0, sy = 0, sxx = 0, sxy = 0, syy = 0;

        /// Adds (sign 1) or removes (sign -1) the segment a-b.
        void Add(Point a, Point b, double sign = 1);
        /// The moments of points[from .. to] (the segments between them).
        static Inertia Of(std::vector<Point> const& points, size_t from, size_t to);

        Point Center() const;
        double Xx() const; // covariance
        double Xy() const;
        double Yy() const;
        /// 4 det / trace^2 in [0, 1]; 0 without length.
        double Det() const;
        /// sqrt(trace): a circle's radius.
        double Radius() const;
    };

    /// A straight piece of the stroke: points[start .. end], its direction (angle in (-pi/2, pi/2], the inertia's main
    /// axis), its center, its half length (sqrt(3 variance): exact for a straight segment) and its ends - the extreme
    /// projections of its points on the axis, in the axis' direction (`first` before `second`).
    struct Segment
    {
        size_t start = 0, end = 0;
        Inertia inertia;
        Point center;
        double angle = 0;
        double radius = 0;
        Point first, second;

        static Segment Of(std::vector<Point> const& points, size_t start, size_t end, Inertia const& inertia);
        Point Direction() const;
    };

    /// The stroke as at most `maxSides` straight pieces (Det < `lineMaxDet` each), consecutive and covering every point
    /// (a piece ends where the next starts); empty when that is not possible.
    std::vector<Segment> FitPolyline(std::vector<Point> const& points, int maxSides, double lineMaxDet);

    /// Where the lines through two segments (center, direction) cross; false when they are parallel.
    bool Intersection(Segment const& a, Segment const& b, Point& at);

    /// Angle reduced to (-pi/2, pi/2] (a line's direction).
    double LineAngle(double angle);
}
