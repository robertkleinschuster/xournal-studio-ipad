#pragma once

// Freehand shape recognition: a stroke drawn as a line, rectangle, triangle, quadrilateral, circle, ellipse or arrow
// becomes that shape, drawn clean - in the spirit of Xournal++'s shape recognizer (src/core/control/shaperecognizer,
// after the original Xournal's by Denis Auroux), reimplemented here. Pure and deterministic: the same points give the
// same answer, by the rules below and nothing else.
//
// The measure is the stroke's inertia (ShapeFit.h): its normalized determinant Det is 0 on a line and 1 on a circle.
// The rules, in the order they are tried (the first that matches wins):
//
//  0. Size: the stroke spans at least `minSize` (its bounding box' larger side) and has three points or more -
//     handwriting stays handwriting.
//  1. Straight pieces: the stroke is split into at most `maxSides` pieces with Det < `lineMaxDet` each
//     (upstream's polygon fitting). With
//     - 4 pieces: a rectangle when each corner is within `rectangleAngleTolerance` of 90 degrees and each gap between
//       a piece's end and the next one's start is at most `rectangleGapTolerance` x (their half lengths summed); its
//       slant is the sides' mean direction, snapped to the axes within `slantTolerance`. Else:
//     - 3 or 4 pieces: an arrow - the longest piece is the shaft, first or last; the other pieces are the head's legs
//       at the shaft's tip (a leg drawn there and back is one or two pieces); a leg per side, each at most
//       `arrowMaxHead` x the shaft's half length, at `arrowAngleMin`..`arrowAngleMax` to the shaft, the two legs
//       mirror images within `arrowMaxAsymmetry` (angle) and `arrowMaxLengthRatio` (length); where a leg's line
//       crosses the shaft's lies between `arrowShaftGapMin` and `arrowShaftGapMax` leg half lengths beyond the tip,
//       the leg's near end within `arrowTipGap` of it and within `arrowSidewaysGap` of the shaft's line. Else:
//     - 3 or 4 pieces: a closed polygon (triangle, quadrilateral) when every corner - where two consecutive pieces'
//       lines cross, the last piece's with the first's included - is within `polygonGapTolerance` x (their half
//       lengths summed) of both pieces' ends.
//     - 1 piece: a line between the piece's ends, snapped horizontal/vertical within `slantTolerance`.
//  2. Circle (upstream's rule): Det >= `circleMinDet` and the mean relative distance from the radius
//     (|d / r - 1| along the stroke, r = sqrt(trace)) below `circleMaxScore`.
//  3. Ellipse (this app's addition; upstream has circles only): Det >= `ellipseMinDet` (axes at most 3:1), the stroke
//     goes around its center at least `ellipseMinTurn` of a full turn, and the mean relative distance from the ellipse
//     on the inertia's axes, as wide as the stroke reaches along them, is below `ellipseMaxScore`; its axes are snapped
//     to the page's within `slantTolerance`.
//
// The values are upstream's (ShapeRecognizerConfig.h) except the ellipse's, `minSize` and `maxSides` (4, so that an
// arrow can be drawn in one stroke: shaft, a leg there and back, the other leg). This is one stroke at a time;
// ShapeQueue.h joins consecutive strokes into one shape (as upstream does) on the same rules.

#include "xournal/model/Geometry.h"

#include <numbers>
#include <optional>
#include <vector>

namespace xournal
{
    struct ShapeRules
    {
        static constexpr double Degree = std::numbers::pi / 180;

        double minSize = 40;            // page points (about 14 mm)
        int maxSides = 4;
        double lineMaxDet = 0.015;
        double slantTolerance = 5 * Degree;
        double rectangleAngleTolerance = 15 * Degree;
        double rectangleGapTolerance = 0.20;
        double polygonGapTolerance = 0.20;
        double arrowMaxHead = 0.8;
        double arrowAngleMin = 5 * Degree;
        double arrowAngleMax = 50 * Degree;
        double arrowMaxAsymmetry = 30 * Degree;
        double arrowMaxLengthRatio = 2.0;  // upstream: 1 + ARROW_ASYMMETRY_MAX_LINEAR
        double arrowTipGap = 0.30;
        double arrowSidewaysGap = 0.25;
        double arrowShaftGapMin = -0.3;
        double arrowShaftGapMax = 0.7;
        double circleMinDet = 0.95;
        double circleMaxScore = 0.10;
        double ellipseMinDet = 0.36;
        double ellipseMinTurn = 0.9;
        double ellipseMaxScore = 0.10;
        double joinMinSize = 10;        // page points (about 3.5 mm): the last stroke of a multi-stroke shape (ShapeQueue.h)
    };

    enum class RecognizedKind { Line, Arrow, Rectangle, Triangle, Quadrilateral, Circle, Ellipse };

    /// The clean shape: one polyline, written as one stroke - a line two points; an arrow shaft and head as
    /// ShapeOutline writes one (tail, tip, one leg's end, tip, the other's); a polygon closed (its first corner again
    /// at the end); a circle or ellipse closed in 73 points (EllipseOutline).
    struct RecognizedShape
    {
        RecognizedKind kind = RecognizedKind::Line;
        std::vector<Point> points;
    };

    /// The shape the stroke's points were drawn as, or nothing.
    std::optional<RecognizedShape> RecognizeShape(std::vector<Point> const& stroke, ShapeRules const& rules = {});
}
