#include "xournal/model/ViewHistory.h"

#include <algorithm>

namespace xournal
{
    namespace
    {
        void Push(std::deque<ViewPlace>& places, ViewPlace place)
        {
            places.push_back(place);
            if (places.size() > ViewHistory::Limit) places.pop_front();
        }
    }

    void ViewHistory::Jump(ViewPlace from, ViewPlace to)
    {
        if (from.page == to.page && from.y == to.y) return;
        Push(back, from);
        forward.clear();
    }

    std::optional<ViewPlace> ViewHistory::Back(ViewPlace current)
    {
        if (back.empty()) return std::nullopt;
        ViewPlace place = back.back();
        back.pop_back();
        Push(forward, current);
        return place;
    }

    std::optional<ViewPlace> ViewHistory::Forward(ViewPlace current)
    {
        if (forward.empty()) return std::nullopt;
        ViewPlace place = forward.back();
        forward.pop_back();
        Push(back, current);
        return place;
    }

    void ViewHistory::Clear()
    {
        back.clear();
        forward.clear();
    }
}
