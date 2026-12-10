// Zurück / Vorwärts (ViewHistory.h): as a browser's history over the jumps of a note.

#include "xournal/model/ViewHistory.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    TEST(ViewHistory, BackReturnsWhereTheJumpStartedAndForwardUndoesIt)
    {
        ViewHistory h;
        EXPECT_FALSE(h.CanGoBack());
        h.Jump({ 2, 100 }, { 9, 0 });   // a link on page 3 to page 10
        h.Jump({ 9, 40 }, { 0, 0 });    // then the outline to the start
        auto back = h.Back({ 0, 0 });
        ASSERT_TRUE(back);
        EXPECT_EQ(*back, (ViewPlace{ 9, 40 }));
        EXPECT_EQ(*h.Back(*back), (ViewPlace{ 2, 100 }));
        EXPECT_FALSE(h.Back({ 2, 100 }));
        EXPECT_EQ(*h.Forward({ 2, 100 }), (ViewPlace{ 9, 40 }));
        EXPECT_EQ(*h.Forward({ 9, 40 }), (ViewPlace{ 0, 0 }));
        EXPECT_FALSE(h.CanGoForward());
    }

    TEST(ViewHistory, ANewJumpForgetsTheForwardPlacesAndAJumpToHereIsNone)
    {
        ViewHistory h;
        h.Jump({ 1, 0 }, { 5, 0 });
        h.Back({ 5, 0 });
        EXPECT_TRUE(h.CanGoForward());
        h.Jump({ 1, 0 }, { 7, 0 });
        EXPECT_FALSE(h.CanGoForward());
        h.Jump({ 7, 0 }, { 7, 0 });
        EXPECT_EQ(*h.Back({ 7, 0 }), (ViewPlace{ 1, 0 }));
        EXPECT_FALSE(h.CanGoBack());
    }

    TEST(ViewHistory, KeepsTheNewestHundred)
    {
        ViewHistory h;
        for (int i = 0; i < 150; ++i) h.Jump({ i, 0 }, { i + 1, 0 });
        int count = 0;
        ViewPlace at{ 150, 0 };
        while (auto p = h.Back(at)) at = *p, ++count;
        EXPECT_EQ(count, 100);
        EXPECT_EQ(at.page, 50);
    }

    TEST(ViewHistory, ChangedPagesForgetThePlaces)
    {
        // A page inserted, removed or moved: the numbers would name other pages - nothing to go back to rather than
        // the wrong page.
        ViewHistory h;
        h.Jump({ 3, 10 }, { 8, 0 });
        ASSERT_TRUE(h.Back({ 8, 0 }));
        h.Clear();
        EXPECT_FALSE(h.CanGoBack());
        EXPECT_FALSE(h.CanGoForward());
        EXPECT_FALSE(h.Back({ 8, 0 }));
    }
}
