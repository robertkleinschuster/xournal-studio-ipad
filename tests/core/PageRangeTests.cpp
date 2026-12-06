// Page ranges of the export dialog.

#include "xournal/model/PageRange.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    using Pages = std::vector<int>;

    TEST(PageRange, NumbersRangesAndOpenEnds)
    {
        EXPECT_EQ((Pages{ 0, 1, 2, 4 }), ParsePageRange(L"1-3, 5", 10));
        EXPECT_EQ((Pages{ 7, 8, 9 }), ParsePageRange(L"8-", 10));
        EXPECT_EQ((Pages{ 0, 1, 2 }), ParsePageRange(L"-3", 10));
        EXPECT_EQ((Pages{ 1, 2 }), ParsePageRange(L"2–3", 10));         // en dash
        EXPECT_EQ((Pages{ 0, 1, 2 }), ParsePageRange(L"3; 1 2 2", 10)); // sorted, each once
        EXPECT_EQ((Pages{ 4 }), ParsePageRange(L"  5  ", 10));
    }

    TEST(PageRange, WhatIsNotARangeOfTheDocumentIsRefused)
    {
        EXPECT_FALSE(ParsePageRange(L"", 10));
        EXPECT_FALSE(ParsePageRange(L" , ", 10));
        EXPECT_FALSE(ParsePageRange(L"11", 10));
        EXPECT_FALSE(ParsePageRange(L"0", 10));
        EXPECT_FALSE(ParsePageRange(L"5-3", 10));
        EXPECT_FALSE(ParsePageRange(L"1-2-3", 10));
        EXPECT_FALSE(ParsePageRange(L"a", 10));
        EXPECT_FALSE(ParsePageRange(L"-", 10));
        EXPECT_FALSE(ParsePageRange(L"99999999", 10));
    }
}

#include "xournal/model/PicturePlacement.h"

namespace xournal::tests
{
    TEST(PicturePlacement, DipSizedCenteredAndKeptOnThePage)
    {
        auto r = PlacePicture({ 400, 200 }, { 595, 842 }, { 300, 400 });
        EXPECT_DOUBLE_EQ(300, r.width);
        EXPECT_DOUBLE_EQ(150, r.height);
        EXPECT_DOUBLE_EQ(150, r.x);
        EXPECT_DOUBLE_EQ(325, r.y);
        r = PlacePicture({ 400, 200 }, { 595, 842 }, { 0, 0 }); // at the corner: moved inside
        EXPECT_DOUBLE_EQ(0, r.x);
        EXPECT_DOUBLE_EQ(0, r.y);
        r = PlacePicture({ 4000, 1000 }, { 595, 842 }, { 300, 400 }); // wider than the page: as wide, proportional
        EXPECT_DOUBLE_EQ(595, r.width);
        EXPECT_NEAR(148.75, r.height, 1e-9);
        EXPECT_DOUBLE_EQ(0, r.x);
        r = PlacePicture({ 1000, 8000 }, { 595, 842 }, { 300, 400 }); // taller: as tall
        EXPECT_DOUBLE_EQ(842, r.height);
        EXPECT_DOUBLE_EQ(0, r.y);
        EXPECT_DOUBLE_EQ(0, PlacePicture({ 0, 10 }, { 595, 842 }, {}).width);
    }
}
