#pragma once

// A cache with a hard budget: entries carry a cost (bytes of a thumbnail, for example), the least recently used ones go
// first when the total would exceed the budget. An entry costlier than the whole budget is not kept at all. Not
// thread-safe: the owner keeps it on one thread (the app's thumbnail caches live on the main thread).

#include <cstddef>
#include <functional>
#include <list>
#include <optional>
#include <unordered_map>
#include <utility>

namespace xournal
{
    template <typename Key, typename Value, typename Hash = std::hash<Key>>
    class LruCache
    {
    public:
        explicit LruCache(size_t budget) : budget(budget) {}

        /// The value (now the most recently used), or nothing.
        std::optional<Value> Find(Key const& key)
        {
            auto it = index.find(key);
            if (it == index.end()) return std::nullopt;
            order.splice(order.begin(), order, it->second);
            return it->second->value;
        }

        bool Contains(Key const& key) const { return index.count(key) > 0; }

        /// Stores (or replaces) a value; older entries are dropped until the total fits the budget.
        void Store(Key const& key, Value value, size_t cost)
        {
            Remove(key);
            if (cost > budget) return;
            order.push_front({ key, std::move(value), cost });
            index[key] = order.begin();
            total += cost;
            while (total > budget) DropOldest();
        }

        void Remove(Key const& key)
        {
            auto it = index.find(key);
            if (it == index.end()) return;
            total -= it->second->cost;
            order.erase(it->second);
            index.erase(it);
        }

        /// Removes every entry the predicate selects (a page changed: all its sizes).
        void RemoveIf(std::function<bool(Key const&)> const& selected)
        {
            for (auto it = order.begin(); it != order.end();)
            {
                if (!selected(it->key))
                {
                    ++it;
                    continue;
                }
                total -= it->cost;
                index.erase(it->key);
                it = order.erase(it);
            }
        }

        void Clear()
        {
            order.clear();
            index.clear();
            total = 0;
        }

        /// A new budget (memory pressure: a smaller one); entries are dropped until they fit.
        void SetBudget(size_t newBudget)
        {
            budget = newBudget;
            while (total > budget) DropOldest();
        }

        size_t Cost() const { return total; }
        size_t Budget() const { return budget; }
        size_t Count() const { return index.size(); }

    private:
        struct Entry
        {
            Key key;
            Value value;
            size_t cost;
        };

        void DropOldest()
        {
            auto& last = order.back();
            total -= last.cost;
            index.erase(last.key);
            order.pop_back();
        }

        size_t budget;
        size_t total = 0;
        std::list<Entry> order; // most recently used first
        std::unordered_map<Key, typename std::list<Entry>::iterator, Hash> index;
    };
}
