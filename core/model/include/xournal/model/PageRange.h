#pragma once

// A page range as people type it in an export dialog: "1-3, 5, 8-" (1-based, inclusive; "8-" up to the last page,
// "-3" from the first), separated by commas, semicolons or spaces; an en dash works as a hyphen.

#include <optional>
#include <string_view>
#include <vector>

namespace xournal
{
    /// The pages (0-based, ascending, each once), or nothing when the text is not a range of this document (a page
    /// beyond `pageCount`, a reversed range, anything but digits and separators, nothing at all).
    std::optional<std::vector<int>> ParsePageRange(std::wstring_view text, int pageCount);
}
