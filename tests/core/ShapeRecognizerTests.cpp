// Freehand shape recognition (ShapeRecognizer.h): the measures, each rule with strokes drawn as a hand draws them
// (HandDrawn.h), what must stay handwriting - also every real handwritten stroke of the example notebooks.

#include "HandDrawn.h"

#include "ShapeFit.h"

#include "xournal/io/DocumentFile.h"
#include "xournal/model/ShapeRecognizer.h"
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
        constexpr double Pi = std::numbers::pi;

        double Distance(Point a, Point b) { return std::hypot(a.x - b.x, a.y - b.y); }

        // Every expected corner is one of the shape's points (within `tolerance`), in any order.
        void ExpectCorners(std::vector<Point> const& actual, std::vector<Point> const& expected, double tolerance)
        {
            for (Point e : expected)
            {
                double best = 1e9;
                for (Point a : actual) best = std::min(best, Distance(a, e));
                EXPECT_LT(best, tolerance) << "corner " << e.x << "," << e.y;
            }
        }

        // The angle at each corner of a closed polygon (degrees).
        std::vector<double> CornerAngles(std::vector<Point> const& closed)
        {
            std::vector<double> angles;
            size_t n = closed.size() - 1;
            for (size_t i = 0; i < n; ++i)
            {
                Point a = closed[(i + n - 1) % n], b = closed[i], c = closed[i + 1];
                double u = std::atan2(a.y - b.y, a.x - b.x), v = std::atan2(c.y - b.y, c.x - b.x);
                double d = std::abs(u - v) * 180 / Pi;
                angles.push_back(d > 180 ? 360 - d : d);
            }
            return angles;
        }

        std::optional<RecognizedKind> KindOf(std::vector<Point> const& stroke)
        {
            auto shape = RecognizeShape(stroke);
            return shape ? std::optional(shape->kind) : std::nullopt;
        }
    }

    TEST(ShapeFit, InertiaMeasuresLinesAndCircles)
    {
        std::vector<Point> line{ { 0, 0 }, { 10, 5 }, { 20, 10 }, { 40, 20 } };
        auto s = shapefit::Inertia::Of(line, 0, line.size() - 1);
        EXPECT_NEAR(0, s.Det(), 1e-12);
        EXPECT_NEAR(std::hypot(40, 20), s.mass, 1e-9);
        EXPECT_NEAR(20, s.Center().x, 1e-9);
        // a straight piece's half length is exact (uniform density: variance = half length^2 / 3)
        auto segment = shapefit::Segment::Of(line, 0, line.size() - 1, s);
        EXPECT_NEAR(std::hypot(20, 10), segment.radius, 1e-9);
        EXPECT_NEAR(std::atan2(1, 2), segment.angle, 1e-12);

        auto circle = Arc({ 100, 100 }, 50, 50, 0, 0, 360, { .wobble = 0 });
        auto c = shapefit::Inertia::Of(circle, 0, circle.size() - 1);
        EXPECT_GT(c.Det(), 0.999);
        EXPECT_NEAR(50, c.Radius(), 0.1);
        EXPECT_NEAR(100, c.Center().x, 0.01);

        // moments add and subtract segment by segment
        auto part = shapefit::Inertia::Of(circle, 0, 10);
        part.Add(circle[10], circle[11]);
        part.Add(circle[10], circle[11], -1);
        auto again = shapefit::Inertia::Of(circle, 0, 10);
        EXPECT_NEAR(again.sxx, part.sxx, 1e-6);
        EXPECT_NEAR(again.mass, part.mass, 1e-9);
    }

    TEST(ShapeFit, PolylineBreaksAtTheCorners)
    {
        auto stroke = Through({ { 0, 0 }, { 100, 0 }, { 100, 80 }, { 20, 120 } });
        auto pieces = shapefit::FitPolyline(stroke, 4, 0.015);
        ASSERT_EQ(3u, pieces.size());
        EXPECT_EQ(0u, pieces[0].start);
        EXPECT_EQ(stroke.size() - 1, pieces[2].end);
        for (size_t i = 1; i < pieces.size(); ++i) EXPECT_EQ(pieces[i - 1].end, pieces[i].start);
        EXPECT_LT(Distance(stroke[pieces[1].start], { 100, 0 }), 4);
        EXPECT_LT(Distance(stroke[pieces[2].start], { 100, 80 }), 4);
        // a curve has no straight pieces to speak of
        EXPECT_TRUE(shapefit::FitPolyline(Arc({ 0, 0 }, 50, 50, 0, 0, 300), 4, 0.015).empty());
    }

    TEST(ShapeRecognizer, SmallStrokesStayHandwriting)
    {
        EXPECT_FALSE(RecognizeShape({}));
        EXPECT_FALSE(RecognizeShape({ { 0, 0 }, { 100, 0 } })); // two points: already a line, nothing to do
        EXPECT_FALSE(RecognizeShape(Through({ { 0, 0 }, { 39, 0 } })));          // shorter than minSize
        EXPECT_FALSE(RecognizeShape(Arc({ 50, 50 }, 15, 15, 0, 0, 360)));       // an "o"
        EXPECT_TRUE(RecognizeShape(Through({ { 0, 0 }, { 41, 0 } })));
    }

    TEST(ShapeRecognizer, LinesSnapToTheAxes)
    {
        // drawn 2 degrees off the horizontal: horizontal, through the stroke's middle, in the drawing's direction
        auto flat = RecognizeShape(Through({ { 200, 103.5 }, { 100, 100 } }));
        ASSERT_TRUE(flat);
        EXPECT_EQ(RecognizedKind::Line, flat->kind);
        ASSERT_EQ(2u, flat->points.size());
        EXPECT_EQ(flat->points[0].y, flat->points[1].y);
        EXPECT_GT(flat->points[0].x, flat->points[1].x);
        EXPECT_NEAR(200, flat->points[0].x, 2);
        EXPECT_NEAR(100, flat->points[1].x, 2);

        auto upright = RecognizeShape(Through({ { 50, 0 }, { 53, 120 } }));
        ASSERT_TRUE(upright);
        EXPECT_EQ(upright->points[0].x, upright->points[1].x);

        auto slanted = RecognizeShape(Through({ { 0, 0 }, { 100, 60 } }));
        ASSERT_TRUE(slanted);
        EXPECT_EQ(RecognizedKind::Line, slanted->kind);
        EXPECT_NEAR(std::atan2(60, 100), std::atan2(slanted->points[1].y - slanted->points[0].y, slanted->points[1].x - slanted->points[0].x), 0.02);
    }

    TEST(ShapeRecognizer, Rectangles)
    {
        // clockwise from the top left, the end a little short of the start
        auto box = RecognizeShape(Through({ { 100, 100 }, { 300, 100 }, { 300, 220 }, { 100, 220 }, { 100, 108 } }, { .phase = 1 }));
        ASSERT_TRUE(box);
        EXPECT_EQ(RecognizedKind::Rectangle, box->kind);
        ASSERT_EQ(5u, box->points.size());
        EXPECT_EQ(box->points.front(), box->points.back());
        ExpectCorners(box->points, { { 100, 100 }, { 300, 100 }, { 300, 220 }, { 100, 220 } }, 3);
        // axis-aligned exactly (snapped): opposite sides share their coordinates
        EXPECT_NEAR(box->points[0].y, box->points[1].y, 1e-9);
        EXPECT_NEAR(box->points[1].x, box->points[2].x, 1e-9);

        // counter-clockwise from the bottom right, overshooting the start
        auto other = RecognizeShape(Through({ { 300, 220 }, { 300, 100 }, { 100, 100 }, { 100, 220 }, { 306, 222 } }, { .phase = 2 }));
        ASSERT_TRUE(other);
        EXPECT_EQ(RecognizedKind::Rectangle, other->kind);

        // turned by 25 degrees: stays turned, right angles
        double c = std::cos(25 * Pi / 180), s = std::sin(25 * Pi / 180);
        auto turn = [&](double x, double y) { return Point{ 200 + x * c - y * s, 200 + x * s + y * c }; };
        auto turned = RecognizeShape(Through({ turn(-80, -50), turn(80, -50), turn(80, 50), turn(-80, 50), turn(-80, -45) }));
        ASSERT_TRUE(turned);
        EXPECT_EQ(RecognizedKind::Rectangle, turned->kind);
        for (double a : CornerAngles(turned->points)) EXPECT_NEAR(90, a, 1e-6);
        ExpectCorners(turned->points, { turn(-80, -50), turn(80, -50), turn(80, 50), turn(-80, 50) }, 4);
    }

    TEST(ShapeRecognizer, TrianglesAndQuadrilaterals)
    {
        auto triangle = RecognizeShape(Through({ { 100, 300 }, { 200, 120 }, { 300, 300 }, { 104, 298 } }));
        ASSERT_TRUE(triangle);
        EXPECT_EQ(RecognizedKind::Triangle, triangle->kind);
        ASSERT_EQ(4u, triangle->points.size());
        EXPECT_EQ(triangle->points.front(), triangle->points.back());
        ExpectCorners(triangle->points, { { 100, 300 }, { 200, 120 }, { 300, 300 } }, 5);

        // a trapezoid: no right angles, so no rectangle - a closed quadrilateral
        auto trapezoid = RecognizeShape(Through({ { 100, 300 }, { 160, 150 }, { 280, 150 }, { 340, 300 }, { 106, 300 } }));
        ASSERT_TRUE(trapezoid);
        EXPECT_EQ(RecognizedKind::Quadrilateral, trapezoid->kind);
        ExpectCorners(trapezoid->points, { { 100, 300 }, { 160, 150 }, { 280, 150 }, { 340, 300 } }, 5);

        // open: a "Z" and an "L" are no shapes
        EXPECT_FALSE(RecognizeShape(Through({ { 100, 100 }, { 200, 100 }, { 100, 200 }, { 200, 200 } })));
        EXPECT_FALSE(RecognizeShape(Through({ { 100, 100 }, { 100, 200 }, { 180, 200 } })));
        // a triangle left wide open is not closed
        EXPECT_FALSE(RecognizeShape(Through({ { 100, 300 }, { 200, 120 }, { 300, 300 }, { 200, 300 } })));
    }

    // TestFlight feedback 2026-12-10 ("Pfeile auch automatisch erkennen wenn länger gehalten wird"): the screenshot's
    // arrow, drawn upwards in one stroke (shaft, left leg there and back, right leg) and held still at its end - the
    // samples piling up where the Pencil rests (screen pixels halved: page points).
    TEST(ShapeRecognizer, TheHeldArrowOfTheScreenshot)
    {
        auto stroke = Through({ { 302, 595 }, { 320, 462 }, { 302, 497 }, { 320, 462 }, { 335, 500 } });
        for (int i = 0; i < 40; ++i) stroke.push_back({ 335 + 0.2 * (i % 3), 500 + 0.2 * (i % 2) });
        auto arrow = RecognizeShape(stroke);
        ASSERT_TRUE(arrow);
        EXPECT_EQ(RecognizedKind::Arrow, arrow->kind);
        EXPECT_LT(Distance(arrow->points[1], { 320, 462 }), 6);   // the tip at the top
    }

    TEST(ShapeRecognizer, Arrows)
    {
        // shaft, one leg there and back, the other leg: one stroke
        auto arrow = RecognizeShape(Through({ { 100, 200 }, { 300, 200 }, { 270, 180 }, { 300, 200 }, { 270, 220 } }));
        ASSERT_TRUE(arrow);
        EXPECT_EQ(RecognizedKind::Arrow, arrow->kind);
        ASSERT_EQ(5u, arrow->points.size());
        EXPECT_NEAR(100, arrow->points[0].x, 3);
        EXPECT_NEAR(300, arrow->points[1].x, 3);
        EXPECT_EQ(arrow->points[0].y, arrow->points[1].y); // snapped horizontal
        EXPECT_EQ(arrow->points[1], arrow->points[3]);
        // legs mirror each other behind the tip
        EXPECT_NEAR(arrow->points[2].x, arrow->points[4].x, 1e-9);
        EXPECT_NEAR(arrow->points[1].y - arrow->points[2].y, arrow->points[4].y - arrow->points[1].y, 1e-9);
        EXPECT_LT(arrow->points[2].x, arrow->points[1].x);

        // the head first, then the shaft back from the tip (pointing up and left)
        auto headFirst = RecognizeShape(Through({ { 140, 110 }, { 100, 100 }, { 110, 140 }, { 100, 100 }, { 260, 260 } }));
        ASSERT_TRUE(headFirst);
        EXPECT_EQ(RecognizedKind::Arrow, headFirst->kind);
        EXPECT_LT(Distance(headFirst->points[1], { 100, 100 }), 4);
        EXPECT_LT(Distance(headFirst->points[0], { 260, 260 }), 4);

        // both legs on one side: no arrow
        EXPECT_NE(RecognizedKind::Arrow, KindOf(Through({ { 100, 200 }, { 300, 200 }, { 270, 180 }, { 300, 200 }, { 250, 170 } })));
        // a head as long as the shaft: no arrow
        EXPECT_NE(RecognizedKind::Arrow, KindOf(Through({ { 100, 200 }, { 200, 200 }, { 110, 150 }, { 200, 200 }, { 110, 250 } })));
    }

    TEST(ShapeRecognizer, CirclesAndEllipses)
    {
        auto circle = RecognizeShape(Arc({ 200, 200 }, 60, 60, 0, 90, 355, { .wobble = 2 }));
        ASSERT_TRUE(circle);
        EXPECT_EQ(RecognizedKind::Circle, circle->kind);
        ASSERT_EQ(73u, circle->points.size());
        EXPECT_EQ(circle->points.front(), circle->points.back());
        for (Point p : circle->points) EXPECT_NEAR(60, Distance(p, { 200, 200 }), 1.5);

        // 2:1, axis-aligned: an ellipse of that box
        auto flat = RecognizeShape(Arc({ 200, 200 }, 100, 50, 0, 200, 360, { .wobble = 1.5 }));
        ASSERT_TRUE(flat);
        EXPECT_EQ(RecognizedKind::Ellipse, flat->kind);
        double left = 1e9, right = -1e9, top = 1e9, bottom = -1e9;
        for (Point p : flat->points) left = std::min(left, p.x), right = std::max(right, p.x), top = std::min(top, p.y), bottom = std::max(bottom, p.y);
        EXPECT_NEAR(100, left, 3);
        EXPECT_NEAR(300, right, 3);
        EXPECT_NEAR(150, top, 3);
        EXPECT_NEAR(250, bottom, 3);

        // turned by 30 degrees: stays turned
        auto turned = RecognizeShape(Arc({ 200, 200 }, 90, 40, 30, 0, 365, { .wobble = 1 }));
        ASSERT_TRUE(turned);
        EXPECT_EQ(RecognizedKind::Ellipse, turned->kind);
        Point far = turned->points[0];
        EXPECT_NEAR(30, std::atan2(far.y - 200, far.x - 200) * 180 / Pi, 3);
        EXPECT_NEAR(90, Distance(far, { 200, 200 }), 4);

        // half a turn is an arc, not an ellipse; 4:1 is too flat
        EXPECT_FALSE(RecognizeShape(Arc({ 200, 200 }, 80, 50, 0, 0, 180)));
        EXPECT_FALSE(RecognizeShape(Arc({ 200, 200 }, 120, 30, 0, 0, 360)));
    }

    TEST(ShapeRecognizer, ScribblesStayHandwriting)
    {
        // a wave, a spiral, a loop with a tail
        std::vector<Point> wave;
        for (int i = 0; i <= 200; ++i) wave.push_back({ 100 + i * 1.0, 200 + 20 * std::sin(i / 10.0) });
        EXPECT_FALSE(RecognizeShape(wave));
        std::vector<Point> spiral;
        for (int i = 0; i <= 400; ++i) spiral.push_back({ 200 + (10 + i * 0.2) * std::cos(i / 20.0), 200 + (10 + i * 0.2) * std::sin(i / 20.0) });
        EXPECT_FALSE(RecognizeShape(spiral));
        auto loop = Arc({ 200, 200 }, 40, 40, 0, 0, 360);
        auto tail = Through({ loop.back(), { 340, 260 } });
        loop.insert(loop.end(), tail.begin(), tail.end());
        EXPECT_FALSE(RecognizeShape(loop));
    }

    TEST(ShapeRecognizer, RealHandwritingIsLeftAlone)
    {
        // every freehand stroke of the example notebooks (recorded pen input: words, formulas, fraction bars, a few
        // long strokes) stays as it was written
        int strokes = 0, large = 0;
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
                        if (!ink || ink->samples.size() < 8) continue; // the shape tools' strokes: already clean
                        std::vector<Point> points;
                        double left = 1e9, right = -1e9, top = 1e9, bottom = -1e9;
                        for (auto const& s : ink->samples)
                        {
                            points.push_back(s.position);
                            left = std::min(left, s.position.x), right = std::max(right, s.position.x);
                            top = std::min(top, s.position.y), bottom = std::max(bottom, s.position.y);
                        }
                        ++strokes;
                        large += std::max(right - left, bottom - top) >= ShapeRules{}.minSize;
                        EXPECT_FALSE(RecognizeShape(points)) << "a stroke of " << points.size() << " points";
                    }
                }
            }
        }
        EXPECT_GT(strokes, 3000);
        EXPECT_GE(large, 10); // looked at by the rules, not only stopped by the size
    }

    TEST(ShapeRecognizer, EveryShapeWithEveryWobble)
    {
        // the same shapes drawn with a calm and a shaky hand, the wobble shifted along the stroke twelve times
        for (double wobble : { 0.3, 1.0 })
        {
            for (int k = 0; k < 12; ++k)
            {
                Style style{ .wobble = wobble, .phase = k * 0.5 };
                SCOPED_TRACE(testing::Message() << "wobble " << wobble << ", phase " << style.phase);
                EXPECT_EQ(RecognizedKind::Line, KindOf(Through({ { 100, 200 }, { 300, 230 } }, style)));
                EXPECT_EQ(RecognizedKind::Rectangle, KindOf(Through({ { 100, 100 }, { 300, 100 }, { 300, 220 }, { 100, 220 }, { 100, 108 } }, style)));
                EXPECT_EQ(RecognizedKind::Triangle, KindOf(Through({ { 100, 300 }, { 200, 120 }, { 300, 300 }, { 104, 298 } }, style)));
                EXPECT_EQ(RecognizedKind::Arrow, KindOf(Through({ { 100, 200 }, { 300, 200 }, { 270, 180 }, { 300, 200 }, { 270, 220 } }, style)));
                EXPECT_EQ(RecognizedKind::Circle, KindOf(Arc({ 200, 200 }, 60, 60, 0, k * 30, 355, style)));
                EXPECT_EQ(RecognizedKind::Ellipse, KindOf(Arc({ 200, 200 }, 100, 50, k * 15, 0, 360, style)));
            }
        }
    }

    TEST(ShapeRecognizer, IsDeterministic)
    {
        auto stroke = Through({ { 100, 100 }, { 300, 100 }, { 300, 220 }, { 100, 220 }, { 100, 108 } });
        auto a = RecognizeShape(stroke), b = RecognizeShape(stroke);
        ASSERT_TRUE(a && b);
        EXPECT_EQ(a->points, b->points);
    }
}
