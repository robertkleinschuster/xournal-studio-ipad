#pragma once

// Zurück / Vorwärts after jumps, as the Windows app's ViewHistory (InkPages): a link followed, an outline entry, a page
// chosen in the navigator, "Gehe zu Seite", a search hit are jumps; scrolling is not. A jump remembers where the view
// was; Back returns there and remembers where it came from for Forward; a new jump forgets the forward places. At most
// `Limit` places each way (the oldest go). Pure: the app says where the view is and goes where it is told.

#include <cstddef>
#include <deque>
#include <optional>

namespace xournal
{
    /// Where the view is: a page and how far down it the view's top is (page units).
    struct ViewPlace
    {
        int page = 0;
        double y = 0;
        bool operator==(ViewPlace const&) const = default;
    };

    class ViewHistory
    {
    public:
        static constexpr std::size_t Limit = 100;

        /// The view jumps away from `from` (to somewhere else: a jump to where it is records nothing).
        void Jump(ViewPlace from, ViewPlace to);
        /// Where Back goes (`current` remembered for Forward); nothing when there is no place back.
        std::optional<ViewPlace> Back(ViewPlace current);
        std::optional<ViewPlace> Forward(ViewPlace current);
        bool CanGoBack() const { return !back.empty(); }
        bool CanGoForward() const { return !forward.empty(); }
        /// Pages were inserted, removed or moved (or such a change undone): the places' page numbers no longer name the
        /// pages they were taken on - all are forgotten rather than going to a different page.
        void Clear();

    private:
        std::deque<ViewPlace> back, forward;
    };
}
