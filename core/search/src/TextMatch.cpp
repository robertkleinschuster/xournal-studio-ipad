#include "xournal/search/TextMatch.h"

#include <CoreFoundation/CoreFoundation.h>

#include <algorithm>
#include <mutex>
#include <unordered_map>

namespace xournal::search
{
    namespace
    {
        bool IsBlank(wchar_t c)
        {
            return c == L' ' || c == L'\t' || c == L'\r' || c == L'\n' || c == 0x00A0 || c == 0x2028 || c == 0x2029 ||
                c == 0x0085 || c == 0x000B || c == 0x000C;
        }

        // One character folded (case, diacritics, width), as Core Foundation folds it for the German locale.
        std::wstring FoldNonAscii(wchar_t c)
        {
            if (c == L'ß' || c == 0x1E9E) return L"ss"; // also where folding keeps it
            static std::mutex lock;
            static std::unordered_map<wchar_t, std::wstring> known;
            {
                std::lock_guard guard(lock);
                auto it = known.find(c);
                if (it != known.end()) return it->second;
            }
            std::wstring result;
            std::uint32_t scalar = static_cast<std::uint32_t>(c);
            CFStringRef one = CFStringCreateWithBytes(nullptr, reinterpret_cast<UInt8 const*>(&scalar), sizeof scalar,
                kCFStringEncodingUTF32LE, false);
            if (one)
            {
                CFMutableStringRef s = CFStringCreateMutableCopy(nullptr, 0, one);
                static CFLocaleRef german = CFLocaleCreate(nullptr, CFSTR("de_DE"));
                CFStringFold(s, kCFCompareCaseInsensitive | kCFCompareDiacriticInsensitive | kCFCompareWidthInsensitive, german);
                CFIndex length = CFStringGetLength(s), bytes = 0;
                CFStringGetBytes(s, CFRangeMake(0, length), kCFStringEncodingUTF32LE, 0, false, nullptr, 0, &bytes);
                std::vector<std::uint32_t> out(static_cast<size_t>(bytes) / 4);
                CFStringGetBytes(s, CFRangeMake(0, length), kCFStringEncodingUTF32LE, 0, false,
                    reinterpret_cast<UInt8*>(out.data()), bytes, nullptr);
                for (auto u : out) result += static_cast<wchar_t>(u);
                CFRelease(s);
                CFRelease(one);
            }
            else
            {
                result = std::wstring(1, c);
            }
            std::lock_guard guard(lock);
            known.emplace(c, result);
            return result;
        }

        template <typename Emit>
        void FoldEach(std::wstring_view text, Emit const& emit)
        {
            bool space = false, any = false;
            size_t blankAt = 0; // the first blank of the run: where the space comes from
            for (size_t i = 0; i < text.size(); ++i)
            {
                wchar_t c = text[i];
                if (IsBlank(c))
                {
                    if (any && !space) blankAt = i;
                    space = any;
                    continue;
                }
                if (space)
                {
                    emit(L' ', blankAt);
                    space = false;
                }
                any = true;
                if (c < 0x80)
                {
                    emit(c >= L'A' && c <= L'Z' ? static_cast<wchar_t>(c + 32) : c, i);
                    continue;
                }
                for (wchar_t f : FoldNonAscii(c)) emit(f, i);
            }
        }
    }

    Folded Fold(std::wstring_view text)
    {
        Folded f;
        f.text.reserve(text.size());
        f.origin.reserve(text.size() + 1);
        FoldEach(text, [&](wchar_t c, size_t from) {
            f.text += c;
            f.origin.push_back(static_cast<std::uint32_t>(from));
        });
        f.origin.push_back(static_cast<std::uint32_t>(text.size()));
        return f;
    }

    std::wstring FoldedText(std::wstring_view text)
    {
        std::wstring out;
        out.reserve(text.size());
        FoldEach(text, [&](wchar_t c, size_t) { out += c; });
        return out;
    }

    std::optional<Match> FindFirst(std::wstring_view text, std::wstring_view query)
    {
        std::wstring needle = FoldedText(query);
        if (needle.empty()) return std::nullopt;
        Folded hay = Fold(text);
        size_t at = hay.text.find(needle);
        if (at == std::wstring::npos) return std::nullopt;
        size_t last = at + needle.size() - 1;
        return Match{ hay.origin[at], static_cast<size_t>(hay.origin[last]) + 1 };
    }

    std::wstring ContextOf(std::wstring_view text, Match const& match, size_t around)
    {
        size_t from = match.begin > around ? match.begin - around : 0;
        size_t to = std::min(text.size(), match.end + around);
        // start and end at a word boundary where one is near (never inside the match)
        if (from > 0)
        {
            size_t blank = from;
            while (blank < match.begin && !IsBlank(text[blank])) ++blank;
            if (blank < match.begin) from = blank + 1;
        }
        if (to < text.size())
        {
            size_t blank = to;
            while (blank > match.end && !IsBlank(text[blank - 1])) --blank;
            if (blank > match.end) to = blank - 1;
        }
        std::wstring out = from > 0 ? L"…" : L"";
        bool space = false;
        for (size_t i = from; i < to; ++i)
        {
            if (IsBlank(text[i]))
            {
                space = true;
                continue;
            }
            if (space && !out.empty() && out != L"…") out += L' ';
            space = false;
            out += text[i];
        }
        if (to < text.size()) out += L"…";
        return out;
    }
}
