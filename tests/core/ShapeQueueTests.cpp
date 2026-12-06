// Multi-stroke shapes (ShapeQueue.h): consecutive strokes drawn as a hand draws them (HandDrawn.h) joined into one
// shape - each rule, what empties the queue, what is never joined, and real handwriting after a line.

#include "HandDrawn.h"

#include "xournal/io/DocumentFile.h"
#include "xournal/model/ShapeQueue.h"
#include "xournal/model/Strokes.h"

#include <gtest/gtest.h>

#include <cmath>

namespace xournal::tests
{
    using hand::Arc;
    using hand::Style;
    using hand::Through;

    namespace
    {
        double Distance(Point a, Point b) { return std::hypot(a.x - b.x, a.y - b.y); }

        void ExpectCorners(std::vector<Point> const& actual, std::vector<Point> const& expected, double tolerance)
        {
            for (Point e : expected)
            {
                double best = 1e9;
                for (Point a : actual) best = std::min(best, Distance(a, e));
                EXPECT_LT(best, tolerance) << "corner " << e.x << "," << e.y;
            }
        }

        // Draws the strokes one after another as the editor does: each recognized shape written as the next stroke id
        // (1, 2, ...), handed back to the queue. What each stroke became (nothing: no shape).
        std::vector<std::optional<JoinedShape>> Draw(ShapeQueue& queue, std::vector<std::vector<Point>> const& strokes)
        {
            std::vector<std::optional<JoinedShape>> out;
            StrokeId next = 1;
            for (auto const& stroke : strokes)
            {
                auto shape = queue.Recognize(stroke);
                if (shape) queue.Written(*shape, next++);
                out.push_back(shape);
            }
            return out;
        }

        std::optional<RecognizedKind> KindOf(std::optional<JoinedShape> const& s)
        {
            return s ? std::optional(s->shape.kind) : std::nullopt;
        }

        // A rectangle's sides as four strokes, each drawn its own way round (as hands do).
        std::vector<std::vector<Point>> RectangleSides(Style style = {})
        {
            auto next = [&] { style.phase += 0.7; return style; };
            return { Through({ { 100, 100 }, { 300, 102 } }, next()),   // top, left to right
                     Through({ { 302, 222 }, { 301, 98 } }, next()),    // right, upwards, overshooting
                     Through({ { 104, 220 }, { 298, 221 } }, next()),   // bottom, left to right
                     Through({ { 101, 104 }, { 100, 224 } }, next()) }; // left, downwards
        }

        std::vector<std::vector<Point>> TriangleSides(Style style = {})
        {
            auto next = [&] { style.phase += 0.9; return style; };
            return { Through({ { 100, 300 }, { 198, 124 } }, next()),
                     Through({ { 300, 302 }, { 202, 120 } }, next()),   // from the other corner up
                     Through({ { 296, 300 }, { 104, 298 } }, next()) };
        }
    }

    TEST(ShapeQueue, FourLinesMakeARectangle)
    {
        ShapeQueue queue;
        auto drawn = Draw(queue, RectangleSides());
        for (size_t i = 0; i < 3; ++i)
        {
            ASSERT_TRUE(drawn[i]);
            EXPECT_EQ(RecognizedKind::Line, drawn[i]->shape.kind);
            EXPECT_TRUE(drawn[i]->joined.empty());
        }
        ASSERT_TRUE(drawn[3]);
        EXPECT_EQ(RecognizedKind::Rectangle, drawn[3]->shape.kind);
        EXPECT_EQ((std::vector<StrokeId>{ 1, 2, 3 }), drawn[3]->joined);
        auto const& box = drawn[3]->shape.points;
        ASSERT_EQ(5u, box.size());
        EXPECT_EQ(box.front(), box.back());
        ExpectCorners(box, { { 100, 100 }, { 300, 100 }, { 300, 222 }, { 100, 222 } }, 4);
        EXPECT_NEAR(box[0].y, box[1].y, 1e-9); // snapped to the page
        EXPECT_TRUE(queue.Queued().empty());   // a shape empties the queue
    }

    TEST(ShapeQueue, ThreeLinesMakeATriangle)
    {
        ShapeQueue queue;
        auto drawn = Draw(queue, TriangleSides());
        EXPECT_EQ(RecognizedKind::Line, KindOf(drawn[0]));
        EXPECT_EQ(RecognizedKind::Line, KindOf(drawn[1]));
        ASSERT_EQ(RecognizedKind::Triangle, KindOf(drawn[2]));
        EXPECT_EQ((std::vector<StrokeId>{ 1, 2 }), drawn[2]->joined);
        ExpectCorners(drawn[2]->shape.points, { { 100, 300 }, { 200, 122 }, { 300, 300 } }, 5);
    }

    TEST(ShapeQueue, AShaftAndThenItsHeadMakeAnArrow)
    {
        // the head in one stroke (a "V", smaller than a shape alone may be)
        ShapeQueue queue;
        auto drawn = Draw(queue, { Through({ { 100, 200 }, { 300, 203 } }), Through({ { 276, 186 }, { 301, 201 }, { 275, 216 } }) });
        EXPECT_EQ(RecognizedKind::Line, KindOf(drawn[0]));
        ASSERT_EQ(RecognizedKind::Arrow, KindOf(drawn[1]));
        EXPECT_EQ((std::vector<StrokeId>{ 1 }), drawn[1]->joined);
        auto const& arrow = drawn[1]->shape.points;
        EXPECT_LT(Distance(arrow[0], { 100, 201 }), 4);
        EXPECT_LT(Distance(arrow[1], { 300, 201 }), 4);
        EXPECT_LT(arrow[2].x, arrow[1].x); // the legs point back along the shaft

        // the legs as two lines of their own, drawn towards the tip and away from it
        ShapeQueue other;
        auto legs = Draw(other, { Through({ { 100, 100 }, { 300, 300 } }), Through({ { 258, 300 }, { 300, 301 } }),
                                  Through({ { 301, 302 }, { 300, 258 } }) });
        ASSERT_EQ(RecognizedKind::Arrow, KindOf(legs[2]));
        EXPECT_EQ((std::vector<StrokeId>{ 1, 2 }), legs[2]->joined);
        EXPECT_LT(Distance(legs[2]->shape.points[1], { 300, 300 }), 5);
    }

    TEST(ShapeQueue, AnUnrecognizedStrokeEmptiesTheQueue)
    {
        ShapeQueue queue;
        auto sides = RectangleSides();
        Draw(queue, { sides[0], sides[1] });
        EXPECT_EQ(2u, queue.Queued().size());
        std::vector<Point> wave;
        for (int i = 0; i <= 200; ++i) wave.push_back({ 400 + i * 1.0, 200 + 20 * std::sin(i / 10.0) });
        EXPECT_FALSE(queue.Recognize(wave));
        EXPECT_TRUE(queue.Queued().empty());
        // the rest of the rectangle is two lines now, not a rectangle
        auto rest = Draw(queue, { sides[2], sides[3] });
        EXPECT_EQ(RecognizedKind::Line, KindOf(rest[0]));
        EXPECT_EQ(RecognizedKind::Line, KindOf(rest[1]));
        EXPECT_TRUE(rest[1]->joined.empty());
    }

    TEST(ShapeQueue, ResetForgetsTheLines)
    {
        // the editor resets on another page, another tool, undo and redo
        ShapeQueue queue;
        auto sides = RectangleSides();
        Draw(queue, { sides[0], sides[1], sides[2] });
        EXPECT_EQ(3u, queue.Queued().size());
        queue.Reset();
        EXPECT_TRUE(queue.Queued().empty());
        auto last = queue.Recognize(sides[3]);
        ASSERT_TRUE(last);
        EXPECT_EQ(RecognizedKind::Line, last->shape.kind);
        EXPECT_TRUE(last->joined.empty());
    }

    TEST(ShapeQueue, KeepsTheLastThreeLines)
    {
        // lines far apart: no shape, the oldest leave the queue; an older unrelated line does not stop a rectangle
        ShapeQueue queue;
        auto sides = RectangleSides();
        auto drawn = Draw(queue, { Through({ { 500, 500 }, { 600, 500 } }), Through({ { 500, 600 }, { 600, 650 } }),
                                   sides[0], sides[1], sides[2], sides[3] });
        for (size_t i = 0; i < 5; ++i) EXPECT_EQ(RecognizedKind::Line, KindOf(drawn[i])) << i;
        ASSERT_EQ(RecognizedKind::Rectangle, KindOf(drawn[5]));
        EXPECT_EQ((std::vector<StrokeId>{ 3, 4, 5 }), drawn[5]->joined);
    }

    TEST(ShapeQueue, LinesThatDoNotMeetStayLines)
    {
        ShapeQueue queue;
        // four sides of a rectangle pulled apart, then a fourth line that misses the triangle's corner
        auto drawn = Draw(queue, { Through({ { 100, 100 }, { 300, 100 } }), Through({ { 360, 60 }, { 360, 300 } }),
                                   Through({ { 300, 340 }, { 100, 340 } }), Through({ { 40, 300 }, { 40, 60 } }) });
        for (auto const& d : drawn)
        {
            ASSERT_TRUE(d);
            EXPECT_EQ(RecognizedKind::Line, d->shape.kind);
            EXPECT_TRUE(d->joined.empty());
        }
        EXPECT_EQ(3u, queue.Queued().size());
    }

    TEST(ShapeQueue, AShapeDrawnInOneStrokeIsNeverJoined)
    {
        ShapeQueue queue;
        auto sides = RectangleSides();
        Draw(queue, { sides[0], sides[1] });
        // a triangle hanging off the queued lines' corner, complete by itself
        auto triangle = queue.Recognize(Through({ { 300, 100 }, { 400, 20 }, { 450, 100 }, { 304, 100 } }));
        ASSERT_TRUE(triangle);
        EXPECT_EQ(RecognizedKind::Triangle, triangle->shape.kind);
        EXPECT_TRUE(triangle->joined.empty());
        queue.Written(*triangle, 9);
        EXPECT_TRUE(queue.Queued().empty());
    }

    TEST(ShapeQueue, EveryJoinWithEveryWobble)
    {
        for (double wobble : { 0.3, 1.0 })
        {
            for (int k = 0; k < 12; ++k)
            {
                Style style{ .wobble = wobble, .phase = k * 0.5 };
                SCOPED_TRACE(testing::Message() << "wobble " << wobble << ", phase " << style.phase);
                ShapeQueue queue;
                EXPECT_EQ(RecognizedKind::Rectangle, KindOf(Draw(queue, RectangleSides(style)).back()));
                EXPECT_EQ(RecognizedKind::Triangle, KindOf(Draw(queue, TriangleSides(style)).back()));
                auto arrow = Draw(queue, { Through({ { 100, 200 }, { 300, 230 } }, style),
                                           Through({ { 276, 208 }, { 300, 230 }, { 268, 240 } }, style) });
                EXPECT_EQ(RecognizedKind::Arrow, KindOf(arrow.back()));
            }
        }
    }

    TEST(ShapeQueue, IsDeterministic)
    {
        ShapeQueue a, b;
        auto x = Draw(a, RectangleSides()).back(), y = Draw(b, RectangleSides()).back();
        ASSERT_TRUE(x && y);
        EXPECT_EQ(x->shape.points, y->shape.points);
        EXPECT_EQ(x->joined, y->joined);
    }

    TEST(ShapeQueue, HandwritingAfterALineStaysHandwriting)
    {
        // every freehand stroke of the example notebooks, each drawn right after a line that ends where it starts (the
        // closest a line can come to it): none is joined
        int strokes = 0;
        for (auto name : { L"Grenzwerte.xopp", L"Schaltungen.xopp" })
        {
            auto doc = io::DocumentFile::Load(std::filesystem::path(XOURNAL_EXAMPLES_DIR) / name);
            for (auto const& page : doc->Pages())
            {
                for (auto const& layer : page->Layers())
                {
                    for (auto const& e : layer->Elements(L"stroke"))
                    {
                        auto ink = Strokes::InkOf(*e);
                        if (!ink || ink->samples.size() < 8) continue;
                        std::vector<Point> points;
                        for (auto const& s : ink->samples) points.push_back(s.position);
                        Point start = points.front();
                        for (Point from : { Point{ start.x - 100, start.y }, Point{ start.x, start.y - 100 } })
                        {
                            ShapeQueue queue;
                            auto line = queue.Recognize(Through({ from, start }));
                            ASSERT_TRUE(line);
                            queue.Written(*line, 1);
                            auto joined = queue.Recognize(points);
                            EXPECT_TRUE(!joined || joined->joined.empty()) << "a stroke of " << points.size() << " points";
                        }
                        ++strokes;
                    }
                }
            }
        }
        EXPECT_GT(strokes, 3000);
    }
}
