// The tools' geometry: lasso hit tests, the selection frame's handles and drags, the shapes' outlines.

#include "xournal/model/ToolGeometry.h"

#include <gtest/gtest.h>

#include <cmath>

namespace xournal::tests
{
    TEST(ToolGeometry, LineEndpointsRotateResizeAndKeepOppositeEndFixed)
    {
        for (auto ends : {std::vector<Point>{{10, 20}, {110, 20}},
                          std::vector<Point>{{30, 120}, {30, 20}},
                          std::vector<Point>{{100, 150}, {20, 40}}})
        {
            auto line = LineFrameOf(ends);
            ASSERT_TRUE(line);
            EXPECT_EQ(Handle::TopLeft, line->At(ends[0]));
            EXPECT_EQ(Handle::BottomRight, line->At(ends[1]));
            EXPECT_EQ(Handle::Move, line->At({(ends[0].x + ends[1].x) / 2, (ends[0].y + ends[1].y) / 2}));
            EXPECT_EQ(Handle::None, line->At({500, 500}));
            for (Handle h : {Handle::TopLeft, Handle::BottomRight})
            {
                Point tip = h == Handle::TopLeft ? ends[0] : ends[1];
                Point fixed = h == Handle::TopLeft ? ends[1] : ends[0];
                Point from{tip.x + 2, tip.y - 3}, to{from.x + 45, from.y - 65};
                auto m = line->Drag(h, from, to);
                EXPECT_NEAR(fixed.x, m.Apply(fixed).x, 1e-10);
                EXPECT_NEAR(fixed.y, m.Apply(fixed).y, 1e-10);
                EXPECT_NEAR(tip.x + 45, m.Apply(tip).x, 1e-10);
                EXPECT_NEAR(tip.y - 65, m.Apply(tip).y, 1e-10);
            }
            EXPECT_EQ(Matrix{}, line->Drag(Handle::BottomRight, ends[1], ends[0]));
        }
        EXPECT_FALSE(LineFrameOf({{1, 1}, {1, 1}}));
        EXPECT_FALSE(LineFrameOf({{0, 0}, {20, 1}, {40, 0}}));
        EXPECT_FALSE(LineFrameOf(ShapeOutline(ShapeKind::Rectangle, {0, 0}, {100, 100}, 2)));
        auto arrow = ShapeOutline(ShapeKind::Arrow, {10, 20}, {110, 20}, 2);
        auto line = LineFrameOf(arrow);
        ASSERT_TRUE(line);
        auto m = line->Drag(Handle::BottomRight, {110, 20}, {10, 220});
        for (auto& p : arrow) p = m.Apply(p);
        EXPECT_TRUE(LineFrameOf(arrow));
    }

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

    TEST(ToolGeometry, PictureMovesSnapActualEdgesAtEveryZoom)
    {
        for (double k : { 0.25, 1.0, 2.5 })
        {
            SelectionFrame frame{ { 30, 40, 100, 50 }, 6 * k, 14 * k };
            Point from{ 80, 65 };
            for (Point target : { Point{ 0, 0 }, Point{ 500, 750 }, Point{ 0, 750 }, Point{ 500, 0 } })
            {
                Point to{ from.x + target.x - 30 + 7 * k, from.y + target.y - 40 - 7 * k };
                Matrix m = frame.DragOnPage(Handle::Move, from, to, { 600, 800 }, 8 * k);
                EXPECT_NEAR(target.x, m.Apply({ 30, 40 }).x, 1e-10);
                EXPECT_NEAR(target.y, m.Apply({ 30, 40 }).y, 1e-10);
                EXPECT_DOUBLE_EQ(1, m.m11);
            }
            Point outside{ from.x - 30 - 9 * k, from.y };
            EXPECT_EQ(frame.Drag(Handle::Move, from, outside), frame.DragOnPage(Handle::Move, from, outside, { 600, 800 }, 8 * k));
            EXPECT_EQ(Matrix{}, frame.DragOnPage(Handle::Move, from, from, { 600, 800 }, 8 * k));
            // A page-wide picture chooses the nearer of its two edges, without changing its size.
            SelectionFrame wide{ { -3 * k, 100, 600, 200 }, 6 * k, 14 * k };
            EXPECT_NEAR(0, wide.DragOnPage(Handle::Move, from, { from.x + k, from.y }, { 600, 800 }, 8 * k).Apply({ -3 * k, 100 }).x, 1e-10);
        }
    }

    TEST(ToolGeometry, PictureResizeSnapsContentInsteadOfFrameAndKeepsAnchor)
    {
        for (double k : { 0.25, 1.0, 2.5 })
        {
            SelectionFrame frame{ { 100, 100, 400, 600 }, 6 * k, 14 * k };
            for (Handle h : { Handle::TopLeft, Handle::TopRight, Handle::BottomRight, Handle::BottomLeft })
            {
                bool left = h == Handle::TopLeft || h == Handle::BottomLeft;
                bool top = h == Handle::TopLeft || h == Handle::TopRight;
                Rect f = frame.Frame(), r = frame.HandleRect(h);
                Point from{ r.x + r.width / 2, r.y + r.height / 2 };
                Point anchor{ left ? f.Right() : f.x, top ? f.Bottom() : f.y };
                Point corner{ left ? 100.0 : 500.0, top ? 100.0 : 700.0 };
                double edge = left ? 0 : 600;
                double scale = (edge + 3 * k - anchor.x) / (corner.x - anchor.x);
                Point to{ from.x + (from.x - anchor.x) * (scale - 1), from.y };
                Matrix m = frame.DragOnPage(h, from, to, { 600, 800 }, 8 * k);
                EXPECT_NEAR(edge, m.Apply(corner).x, 1e-10);
                EXPECT_NEAR(anchor.x, m.Apply(anchor).x, 1e-10);
                EXPECT_NEAR(anchor.y, m.Apply(anchor).y, 1e-10);
                EXPECT_DOUBLE_EQ(m.m11, m.m22);
                EXPECT_GT(m.m11, 0);
                Point inward{ (from.x + anchor.x) / 2, (from.y + anchor.y) / 2 };
                EXPECT_EQ(frame.Drag(h, from, inward), frame.DragOnPage(h, from, inward, { 600, 800 }, 8 * k));
                // The horizontal page edges snap too, with y deciding the proportional scale.
                double yEdge = top ? 0 : 800;
                double yScale = (yEdge + 3 * k - anchor.y) / (corner.y - anchor.y);
                Point toY{ from.x, from.y + (from.y - anchor.y) * (yScale - 1) };
                Matrix vertical = frame.DragOnPage(h, from, toY, { 600, 800 }, 8 * k);
                EXPECT_NEAR(yEdge, vertical.Apply(corner).y, 1e-10);
                EXPECT_NEAR(anchor.x, vertical.Apply(anchor).x, 1e-10);
                EXPECT_NEAR(anchor.y, vertical.Apply(anchor).y, 1e-10);
                EXPECT_DOUBLE_EQ(vertical.m11, vertical.m22);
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
