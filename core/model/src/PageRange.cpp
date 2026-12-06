#include "xournal/model/PageRange.h"

#include <set>
#include <string>

namespace xournal
{
    namespace
    {
        bool IsSeparator(wchar_t c) { return c == L',' || c == L';' || c == L' ' || c == L'\t'; }
        bool IsDash(wchar_t c) { return c == L'-' || c == L'–'; }

        // A 1-based page number; nothing for an empty or non-numeric text.
        std::optional<int> Number(std::wstring_view s)
        {
            if (s.empty() || s.size() > 6) return std::nullopt;
            int n = 0;
            for (wchar_t c : s)
            {
                if (c < L'0' || c > L'9') return std::nullopt;
                n = n * 10 + (c - L'0');
            }
            return n;
        }
    }

    std::optional<std::vector<int>> ParsePageRange(std::wstring_view text, int pageCount)
    {
        std::set<int> pages;
        size_t i = 0;
        while (i < text.size())
        {
            if (IsSeparator(text[i]))
            {
                ++i;
                continue;
            }
            size_t end = i;
            while (end < text.size() && !IsSeparator(text[end])) ++end;
            std::wstring_view part = text.substr(i, end - i);
            i = end;
            size_t dash = std::wstring_view::npos;
            for (size_t k = 0; k < part.size(); ++k)
            {
                if (!IsDash(part[k])) continue;
                if (dash != std::wstring_view::npos) return std::nullopt; // "1-2-3"
                dash = k;
            }
            int first, last;
            if (dash == std::wstring_view::npos)
            {
                auto n = Number(part);
                if (!n) return std::nullopt;
                first = last = *n;
            }
            else
            {
                auto a = part.substr(0, dash), b = part.substr(dash + 1);
                if (a.empty() && b.empty()) return std::nullopt;
                auto from = a.empty() ? std::optional<int>(1) : Number(a);
                auto to = b.empty() ? std::optional<int>(pageCount) : Number(b);
                if (!from || !to) return std::nullopt;
                first = *from, last = *to;
            }
            if (first < 1 || last > pageCount || first > last) return std::nullopt;
            for (int p = first; p <= last; ++p) pages.insert(p - 1);
        }
        if (pages.empty()) return std::nullopt;
        return std::vector<int>(pages.begin(), pages.end());
    }
}
