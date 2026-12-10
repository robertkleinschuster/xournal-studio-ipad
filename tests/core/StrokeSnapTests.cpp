// StrokeSnap: a stroke's ends onto the strokes near them, straight lines onto the axes (TestFlight feedback 2026-12-10).

#include "xournal/model/StrokeSnap.h"

#include <gtest/gtest.h>

#include <cmath>

namespace xournal::tests
{
    namespace
    {
        StrokeSnap::Options Both(double radius = 8) { return { true, true, radius, 6 }; }
        void ExpectAt(Point p, double x, double y)
        {
            EXPECT_NEAR(p.x, x, 1e-9);
            EXPECT_NEAR(p.y, y, 1e-9);
        }
    }

    // The screenshot: a y axis drawn first, then the x axis started a little off its foot and drawn a little tilted.
    TEST(StrokeSnap, TheCornerOfTwoAxesClosesAndTheAxisBecomesHorizontal)
    {
        std::vector<std::vector<Point>> yAxis{ { { 60, 40 }, { 60, 200 } } };
        auto x = StrokeSnap::Apply({ { 58, 203 }, { 330, 210 } }, true, yAxis, Both());
        ExpectAt(x[0], 60, 200);      // onto the y axis' end
        ExpectAt(x[1], 60 + std::hypot(270, 10), 200); // horizontal, turned about the connected end, its length kept
    }

    TEST(StrokeSnap, AnEndNearALineButNoEndGoesOntoTheLine)
    {
        std::vector<std::vector<Point>> line{ { { 0, 100 }, { 200, 100 } } };
        auto s = StrokeSnap::Apply({ { 100, 20 }, { 103, 96 } }, true, line, Both());
        // onto the line (103, 100) - then vertical, turned about that connected end
        ExpectAt(s[1], 103, 100);
        ExpectAt(s[0], 103, 100 - std::hypot(3, 80));
    }

    TEST(StrokeSnap, NothingWithinReachChangesNothingButTheAxis)
    {
        std::vector<std::vector<Point>> far{ { { 500, 500 }, { 600, 500 } } };
        auto s = StrokeSnap::Apply({ { 10, 10 }, { 110, 16 } }, true, far, Both());
        ExpectAt(s[0], 10, 10);       // the start stays where the Pencil came down
        EXPECT_NEAR(s[1].y, 10, 1e-9);
        auto steep = StrokeSnap::Apply({ { 10, 10 }, { 110, 40 } }, true, far, Both()); // 16.7 degrees: meant so
        ExpectAt(steep[1], 110, 40);
    }

    TEST(StrokeSnap, EachSwitchAlone)
    {
        std::vector<std::vector<Point>> yAxis{ { { 60, 40 }, { 60, 200 } } };
        auto endsOnly = StrokeSnap::Apply({ { 58, 203 }, { 330, 210 } }, true, yAxis, { true, false, 8, 6 });
        ExpectAt(endsOnly[0], 60, 200);
        ExpectAt(endsOnly[1], 330, 210);
        auto axesOnly = StrokeSnap::Apply({ { 58, 203 }, { 330, 210 } }, true, yAxis, { false, true, 8, 6 });
        ExpectAt(axesOnly[0], 58, 203);
        EXPECT_NEAR(axesOnly[1].y, 203, 1e-9);
        auto none = StrokeSnap::Apply({ { 58, 203 }, { 330, 210 } }, true, yAxis, {});
        ExpectAt(none[1], 330, 210);
    }

    TEST(StrokeSnap, AFreehandStrokeBendsTowardsItsNewEndAndKeepsTheRest)
    {
        std::vector<std::vector<Point>> other{ { { 0, -100 }, { 0, 100 } } }; // its ends far away
        std::vector<Point> stroke;
        for (int i = 0; i <= 50; ++i) stroke.push_back({ 4.0 + 4 * i, 3.0 + (i % 2) * 0.5 });
        auto s = StrokeSnap::Apply(stroke, false, other, Both(8));
        ExpectAt(s.front(), 0, 3);                 // onto the line (no end within reach)
        EXPECT_NEAR(s[1].x, 8 - 4 * (1 - std::hypot(4, 0.5) / 32), 1e-6); // fading over four radii (32) along the stroke
        for (size_t i = 9; i < s.size(); ++i)      // beyond the reach: as drawn
        {
            EXPECT_EQ(s[i].x, stroke[i].x);
            EXPECT_EQ(s[i].y, stroke[i].y);
        }
    }

    TEST(StrokeSnap, ALineBetweenTwoStrokesKeepsBothConnectionsOverTheAxis)
    {
        std::vector<std::vector<Point>> two{ { { 0, 0 }, { 0, 50 } }, { { 100, 0 }, { 100, 58 } } };
        auto s = StrokeSnap::Apply({ { 2, 51 }, { 98, 57 } }, true, two, Both());
        ExpectAt(s[0], 0, 50);
        ExpectAt(s[1], 100, 58); // connected at both ends: not made horizontal
    }

    TEST(StrokeSnap, NeighboursAreTheStrokesNearTheEndsInDrawingOrder)
    {
        InkStore ink;
        auto add = [&](std::vector<Point> pts) {
            StrokeInk s;
            for (Point p : pts) s.samples.push_back({ p, 0.5f });
            return *ink.AddNew(s);
        };
        add({ { 0, 0 }, { 0, 100 } });
        add({ { 500, 500 }, { 600, 500 } });
        add({ { 200, 0 }, { 200, 100 } });
        auto near = StrokeSnap::Neighbours(ink, { 3, 50 }, { 197, 50 }, 8);
        ASSERT_EQ(2u, near.size());
        EXPECT_EQ(0, near[0].front().x);
        EXPECT_EQ(200, near[1].front().x);
    }

    TEST(StrokeSnap, AShortLineWhoseEndsFindOnePointKeepsItsEnd)
    {
        std::vector<std::vector<Point>> tick{ { { 100, 100 }, { 104, 100 } } };
        auto s = StrokeSnap::Apply({ { 101, 103 }, { 106, 104 } }, true, tick, { true, false, 8, 6 });
        ExpectAt(s[0], 100, 100);   // onto the nearer end
        ExpectAt(s[1], 106, 104);   // not onto the other: the line would be gone
    }

    TEST(StrokeSnap, HandwritingIsNoDrawing)
    {
        double r = 8;
        EXPECT_FALSE(StrokeSnap::IsDrawing({ { 10, 10 }, { 10.5, 10.4 } }, r));               // an i's dot
        EXPECT_FALSE(StrokeSnap::IsDrawing({ { 0, 0 }, { 10, 20 }, { 20, 0 } }, r));          // a letter
        std::vector<Point> word;                                                              // a written word: loops
        for (int i = 0; i <= 200; ++i) word.push_back({ i * 0.8, 10 * std::sin(i * 0.5) + 10 });
        EXPECT_FALSE(StrokeSnap::IsDrawing(word, r));
        EXPECT_TRUE(StrokeSnap::IsDrawing({ { 0, 0 }, { 30, 2 }, { 60, 1 } }, r));           // a line
        std::vector<Point> arc;                                                               // a half circle
        for (int i = 0; i <= 30; ++i) arc.push_back({ 50 * std::cos(i * 3.14159 / 30), 50 * std::sin(i * 3.14159 / 30) });
        EXPECT_TRUE(StrokeSnap::IsDrawing(arc, r));
    }
}
