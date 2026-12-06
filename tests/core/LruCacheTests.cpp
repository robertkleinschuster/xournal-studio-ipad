// The bounded cache behind the page thumbnails.

#include "xournal/base/LruCache.h"

#include <gtest/gtest.h>

#include <string>

namespace xournal::tests
{
    TEST(LruCache, TheTotalNeverExceedsTheBudgetAndTheLeastRecentlyUsedGoesFirst)
    {
        LruCache<int, std::string> cache(100);
        cache.Store(1, "a", 40);
        cache.Store(2, "b", 40);
        EXPECT_EQ("a", cache.Find(1)); // 1 is now the most recent
        cache.Store(3, "c", 40);      // 2 goes
        EXPECT_FALSE(cache.Contains(2));
        EXPECT_TRUE(cache.Contains(1));
        EXPECT_TRUE(cache.Contains(3));
        EXPECT_EQ(80u, cache.Cost());
        for (int i = 10; i < 100; ++i)
        {
            cache.Store(i, "x", 7);
            EXPECT_LE(cache.Cost(), cache.Budget());
        }
        EXPECT_EQ(14u, cache.Count());
    }

    TEST(LruCache, ReplacingRemovingAndOversizedEntries)
    {
        LruCache<int, int> cache(10);
        cache.Store(1, 1, 6);
        cache.Store(1, 2, 3); // replaced, its cost too
        EXPECT_EQ(3u, cache.Cost());
        EXPECT_EQ(2, cache.Find(1));
        cache.Store(2, 2, 11); // larger than the budget: not kept, nothing else dropped
        EXPECT_FALSE(cache.Contains(2));
        EXPECT_TRUE(cache.Contains(1));
        cache.Store(3, 3, 4);
        cache.Store(4, 4, 2);
        cache.RemoveIf([](int k) { return k % 2 == 1; });
        EXPECT_EQ(1u, cache.Count());
        EXPECT_EQ(2u, cache.Cost());
        cache.Store(5, 5, 8);
        cache.SetBudget(5); // memory pressure
        EXPECT_LE(cache.Cost(), 5u);
        cache.Clear();
        EXPECT_EQ(0u, cache.Cost());
        EXPECT_FALSE(cache.Find(4));
    }
}
