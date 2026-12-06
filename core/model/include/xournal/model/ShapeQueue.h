#pragma once

// Multi-stroke shapes: consecutive strokes joined into one recognized shape - four lines drawn one by one become a
// rectangle, three a triangle, a shaft and then its head an arrow. In the spirit of Xournal++'s recognizer, which keeps
// the last recognized segments in a queue and tries them together with each new stroke; reimplemented here on the
// one-stroke rules (ShapeRecognizer.h). Deterministic: the same strokes in the same order give the same answer.
//
// The queue holds the recognized lines (written as clean two-point strokes on the page) drawn last, at most
// `ShapeRules::maxSides - 1` of them, oldest first; a further line pushes the oldest out. Each new stroke:
//
//  1. Recognized alone (RecognizeShape) as anything but a line - a rectangle, arrow, circle, ...: that shape. A stroke
//     that is a complete shape by itself is never joined.
//  2. Else, with lines queued and the stroke spanning at least `ShapeRules::joinMinSize` (three points or more): its
//     straight pieces (FitPolyline, at most `maxSides`) after the last k queued lines, k from as many as fit (k plus
//     the stroke's pieces at most `maxSides`) down to 1, make 3 or 4 pieces that are tried as one stroke's pieces are
//     (rectangle, arrow, closed polygon - with the same thresholds). As each stroke may have been drawn either way
//     round, every stroke is taken forwards or reversed, whichever makes the gaps (each stroke's end to the next one's
//     start, the last one's end to the first one's start) smallest in sum; of equal sums the first in the order
//     (strokes forwards first) counts. The first match: the joined shape, replacing those k lines and the stroke.
//  3. Else recognized alone as a line: that line, queued.
//  4. Else: nothing.
//
// A shape (joined or not) or nothing empties the queue; only a line drawn alone stays queued. The caller empties it
// too (Reset) whenever the strokes drawn before are no longer the ones just drawn: on another page, with another tool,
// after an undo or redo. So the last stroke of a join may be small (an arrow's head drawn after its shaft), but every
// earlier one was recognized as a line by itself (at least `minSize`).

#include "xournal/model/Ink.h"
#include "xournal/model/ShapeRecognizer.h"

#include <optional>
#include <vector>

namespace xournal
{
    /// What a stroke became: its shape and the queued strokes the shape replaces too (oldest first; empty: the stroke
    /// alone).
    struct JoinedShape
    {
        RecognizedShape shape;
        std::vector<StrokeId> joined;
    };

    class ShapeQueue
    {
    public:
        explicit ShapeQueue(ShapeRules const& rules = {}) : rules(rules) {}

        /// The shape the stroke was drawn as, alone or joined with the queued lines (rules above); nothing empties
        /// the queue.
        std::optional<JoinedShape> Recognize(std::vector<Point> const& stroke);
        /// The recognized shape was written as stroke `id`: a line drawn alone is queued, anything else empties the
        /// queue.
        void Written(JoinedShape const& shape, StrokeId id);
        void Reset() { lines.clear(); }
        /// The queued lines' strokes, oldest first.
        std::vector<StrokeId> Queued() const;

    private:
        struct Line
        {
            StrokeId id;
            Point from, to; // as written, in drawing order
        };

        std::optional<RecognizedShape> Join(std::vector<Point> const& stroke, size_t k) const;

        ShapeRules rules;
        std::vector<Line> lines;
    };
}
