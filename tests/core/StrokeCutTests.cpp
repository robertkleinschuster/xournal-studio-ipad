// The exact eraser's cut (StrokeCut): pieces keep their points' text, the segments' widths and every attribute.

#include "TestSupport.h"

#include "xournal/model/StrokeCut.h"
#include "xournal/model/Strokes.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    TEST(StrokeCut, CutsAtTheCircleGrownByHalfTheSegmentsWidth)
    {
        auto stroke = Xml(R"(<stroke tool="pen" color="#ff0000ff" width="2 1 1.5 2 2.5" ts="12" extra="x">0 0 10 0 20 0 30 0 40 0</stroke>)");
        auto pieces = StrokeCut::Erase(*stroke, { { 20, 0 } }, 3);
        ASSERT_TRUE(pieces);
        ASSERT_EQ(2u, pieces->size());
        // segment 10-20 is 1.5 wide: its ink ends at 20 - 3 - 0.75; segment 20-30 is 2 wide: from 20 + 3 + 1
        EXPECT_EQ(L"0 0 10 0 16.25 0", (*pieces)[0]->Value());
        EXPECT_EQ(L"2 1 1.5", (*pieces)[0]->AttributeOr(L"width", L""));
        EXPECT_EQ(L"24 0 30 0 40 0", (*pieces)[1]->Value());
        EXPECT_EQ(L"2 2 2.5", (*pieces)[1]->AttributeOr(L"width", L""));
        for (auto const& piece : *pieces)
        {
            EXPECT_EQ(L"pen", piece->AttributeOr(L"tool", L""));
            EXPECT_EQ(L"#ff0000ff", piece->AttributeOr(L"color", L""));
            EXPECT_EQ(L"x", piece->AttributeOr(L"extra", L""));
            EXPECT_EQ(L"12", piece->AttributeOr(L"ts", L""));
            EXPECT_TRUE(Strokes::InkOf(*piece)); // still ink
        }
        EXPECT_EQ(L"0 0 10 0 20 0 30 0 40 0", stroke->Value()); // the original is untouched
    }

    TEST(StrokeCut, KeepsTheTextOfUnchangedPoints)
    {
        auto stroke = Xml(R"(<stroke tool="pen" color="#000000ff" width="1.41">0.123456789 0 10.00 0 20 0 30 0</stroke>)");
        auto pieces = StrokeCut::Erase(*stroke, { { 30, 0 } }, 2);
        ASSERT_TRUE(pieces);
        ASSERT_EQ(1u, pieces->size());
        EXPECT_EQ(L"0.123456789 0 10.00 0 20 0 27.295 0", (*pieces)[0]->Value());
        EXPECT_EQ(L"1.41", (*pieces)[0]->AttributeOr(L"width", L"")); // one width: as it was
    }

    TEST(StrokeCut, UntouchedStrokesAndFullyErasedOnes)
    {
        auto stroke = Xml(R"(<stroke tool="pen" color="#000000ff" width="2">0 0 10 0</stroke>)");
        EXPECT_FALSE(StrokeCut::Erase(*stroke, { { 5, 10 } }, 3)); // 10 away, reach 3 + 1
        auto edge = StrokeCut::Erase(*stroke, { { 5, 3.9 } }, 3);  // the circle reaches the ink's edge, not its line
        ASSERT_TRUE(edge);
        EXPECT_EQ(2u, edge->size());
        auto all = StrokeCut::Erase(*stroke, { { 0, 0 }, { 5, 0 }, { 10, 0 } }, 4);
        ASSERT_TRUE(all);
        EXPECT_TRUE(all->empty());

        auto dot = Xml(R"(<stroke tool="pen" color="#000000ff" width="2">5 5</stroke>)");
        EXPECT_FALSE(StrokeCut::Erase(*dot, { { 10, 5 } }, 3));
        auto gone = StrokeCut::Erase(*dot, { { 7, 5 } }, 3);
        ASSERT_TRUE(gone);
        EXPECT_TRUE(gone->empty());
    }

    TEST(StrokeCut, SeveralCirclesMakeSeveralPieces)
    {
        auto stroke = Xml(R"(<stroke tool="highlighter" color="#ffff007f" width="2">0 0 100 0</stroke>)");
        auto pieces = StrokeCut::Erase(*stroke, { { 30, 0 }, { 70, 0 } }, 4);
        ASSERT_TRUE(pieces);
        ASSERT_EQ(3u, pieces->size());
        EXPECT_EQ(L"0 0 25 0", (*pieces)[0]->Value());
        EXPECT_EQ(L"35 0 65 0", (*pieces)[1]->Value());
        EXPECT_EQ(L"75 0 100 0", (*pieces)[2]->Value());
        EXPECT_EQ(L"highlighter", (*pieces)[2]->AttributeOr(L"tool", L""));
    }

    TEST(StrokeCut, MrWriterPressuresBecomeSegmentWidths)
    {
        auto stroke = Xml(R"(<stroke tool="pen" color="#000000ff" width="2" pressures="1 1.5 2">0 0 10 0 20 0</stroke>)");
        auto pieces = StrokeCut::Erase(*stroke, { { 20, 0 } }, 2);
        ASSERT_TRUE(pieces);
        ASSERT_EQ(1u, pieces->size());
        EXPECT_EQ(L"0 0 10 0 17.25 0", (*pieces)[0]->Value());
        EXPECT_EQ(L"2 1 1.5", (*pieces)[0]->AttributeOr(L"width", L""));
        EXPECT_EQ(nullptr, (*pieces)[0]->Attribute(L"pressures"));
    }

    TEST(StrokeCut, DamagedStrokesAreNeverCut)
    {
        EXPECT_FALSE(StrokeCut::Erase(*Xml(R"(<stroke width="1">0 0 10 0 5</stroke>)"), { { 5, 0 } }, 3));
        EXPECT_FALSE(StrokeCut::Erase(*Xml(R"(<stroke width="1">0 0 10 x</stroke>)"), { { 5, 0 } }, 3));
    }
}
