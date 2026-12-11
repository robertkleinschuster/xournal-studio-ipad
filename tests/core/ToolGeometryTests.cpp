// The tools' geometry: lasso hit tests, the selection frame's handles and drags, the shapes' outlines.

#include "xournal/model/ToolGeometry.h"

#include <gtest/gtest.h>

#include <cmath>

namespace xournal::tests
{
    TEST(ToolGeometry, LassoSelectsWhatIsWhollyInside)
    {
        std::vector<Point> lasso{ { 0, 0 }, { 100, 0 }, { 100, 100 }, { 0, 100 } };
        EXPECT_TRUE(InPolygon(lasso, { 50, 50 }));
        EXPECT_FALSE(InPolygon(lasso, { 150, 50 }));
        EXPECT_TRUE(AllInPolygon(lasso, { { 10, 10 }, { 90, 90 } }));
        EXPECT_FALSE(AllInPolygon(lasso, { { 10, 10 }, { 110, 90 } })); // Xournal++: every point
        EXPECT_FALSE(AllInPolygon(lasso, {}));
        EXPECT_TRUE(RectInPolygon(lasso, { 10, 10, 20, 20 }));
        EXPECT_FALSE(RectInPolygon(lasso, { 90, 10, 20, 20 }));
        std::vector<Point> concave{ { 0, 0 }, { 100, 0 }, { 100, 100 }, { 50, 20 }, { 0, 100 } };
        EXPECT_FALSE(InPolygon(concave, { 50, 60 }));
        EXPECT_FALSE(InPolygon({ { 0, 0 }, { 10, 10 } }, { 5, 5 })); // no area
    }

    TEST(ToolGeometry, FrameHandlesMoveAndScale)
    {
        SelectionFrame frame{ { 10, 10, 100, 50 }, 4, 10 };
        EXPECT_EQ((Rect{ 6, 6, 108, 58 }), frame.Frame());
        EXPECT_EQ(Handle::TopLeft, frame.At({ 6, 6 }));
        EXPECT_EQ(Handle::BottomRight, frame.At({ 120, 70 })); // a little beyond the drawn handle
        EXPECT_EQ(Handle::Move, frame.At({ 50, 30 }));
        EXPECT_EQ(Handle::None, frame.At({ 200, 200 }));

        EXPECT_EQ(Matrix::Translation(5, -3), frame.Drag(Handle::Move, { 50, 30 }, { 55, 27 }));
        // bottom right dragged by the frame's width: twice the size around the top left corner
        Matrix m = frame.Drag(Handle::BottomRight, { 114, 64 }, { 222, 64 });
        EXPECT_DOUBLE_EQ(2, m.m11);
        EXPECT_DOUBLE_EQ(2, m.m22);
        EXPECT_EQ((Point{ 6, 6 }), m.Apply({ 6, 6 }));
        // never mirrored or smaller than a few units
        Matrix tiny = frame.Drag(Handle::BottomRight, { 114, 64 }, { -500, -500 });
        EXPECT_GT(tiny.m11, 0);
        EXPECT_NEAR(4.0 / 108, tiny.m11, 1e-12);
    }

    TEST(ToolGeometry, PageWidePictureShrinksFromEveryCornerAtAnyZoom)
    {
        for (double unitsPerPoint : { 0.25, 1.0, 2.5 })
        {
            SelectionFrame frame{ { 0, 30, 600, 350 }, 6 * unitsPerPoint, 14 * unitsPerPoint };
            for (Handle h : { Handle::TopLeft, Handle::TopRight, Handle::BottomRight, Handle::BottomLeft })
            {
                Rect r = frame.HandleRect(h), f = frame.Frame();
                Point from{ r.x + r.width / 2, r.y + r.height / 2 };
                EXPECT_TRUE(from.x < 0 || from.x > 600); // outside the page, as in the feedback
                EXPECT_EQ(h, frame.At(from));
                Point anchor{ from.x < 0 ? f.Right() : f.x, from.y < 30 ? f.Bottom() : f.y };
                Point to{ (from.x + anchor.x) / 2, (from.y + anchor.y) / 2 };
                Matrix m = frame.Drag(frame.At(from), from, to);
                EXPECT_DOUBLE_EQ(0.5, m.m11);
                EXPECT_DOUBLE_EQ(0.5, m.m22);
                EXPECT_EQ(anchor, m.Apply(anchor));
            }
        }
    }

    TEST(ToolGeometry, ShapesAreXournalStrokes)
    {
        EXPECT_EQ((std::vector<Point>{ { 0, 0 }, { 10, 5 } }), ShapeOutline(ShapeKind::Line, { 0, 0 }, { 10, 5 }, 1));
        auto rect = ShapeOutline(ShapeKind::Rectangle, { 0, 0 }, { 10, 5 }, 1);
        EXPECT_EQ((std::vector<Point>{ { 0, 0 }, { 10, 0 }, { 10, 5 }, { 0, 5 }, { 0, 0 } }), rect);
        auto ellipse = ShapeOutline(ShapeKind::Ellipse, { 0, 0 }, { 20, 10 }, 1);
        EXPECT_EQ(73u, ellipse.size());
        EXPECT_EQ(ellipse.front(), ellipse.back()); // closed exactly
        EXPECT_NEAR(20, ellipse[0].x, 1e-12);
        EXPECT_NEAR(10, ellipse[18].y, 1e-12); // a quarter: the bottom
        auto arrow = ShapeOutline(ShapeKind::Arrow, { 0, 0 }, { 100, 0 }, 1);
        ASSERT_EQ(5u, arrow.size());
        EXPECT_EQ((Point{ 100, 0 }), arrow[1]);
        EXPECT_EQ(arrow[1], arrow[3]);
        EXPECT_NEAR(100 - 8 * std::cos(25 * 3.14159265358979 / 180), arrow[2].x, 1e-9);
        EXPECT_NEAR(-arrow[2].y, arrow[4].y, 1e-12); // the head is symmetric
    }
}
