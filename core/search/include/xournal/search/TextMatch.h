#pragma once

// Finding a query in a text the way the library's name search does: case, diacritics and width ignored (ä = a = A,
// ß = ss), runs of whitespace (also line breaks) as one space - so a query may run across lines of a PDF or a
// recognised page. Folding is Core Foundation's (CFStringFold), character by character, so every folded character
// knows where it came from.

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace xournal::search
{
    /// A text folded for matching, and for each of its characters the index of the original character it came from
    /// (one extra entry: the original's length).
    struct Folded
    {
        std::wstring text;
        std::vector<std::uint32_t> origin;
    };

    Folded Fold(std::wstring_view text);

    /// Only the folded text (what an index keeps).
    std::wstring FoldedText(std::wstring_view text);

    struct Match
    {
        size_t begin = 0, end = 0; // in the original text, end exclusive
    };

    /// The first match of `query` in `text`, or nothing (an empty query matches nothing).
    std::optional<Match> FindFirst(std::wstring_view text, std::wstring_view query);

    /// The match with up to `around` characters on each side (cut at whitespace where there is some), whitespace runs as
    /// one space; "…" where the text goes on.
    std::wstring ContextOf(std::wstring_view text, Match const& match, size_t around = 40);
}
