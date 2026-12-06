#include "xournal/base/Text.h"

namespace xournal
{
    bool StartsWithIgnoreCase(std::wstring_view text, std::wstring_view prefix)
    {
        return text.size() >= prefix.size() && EqualsIgnoreCase(text.substr(0, prefix.size()), prefix);
    }

    // Whitespace as Windows' iswspace (the UCRT: Unicode's space characters, CT_CTYPE1 C1_SPACE) - the same on every
    // platform, so a line splits into the same words as on Windows. Apple's iswspace in the C locale knows only ASCII;
    // a no-break space (U+00A0) in a todo.txt link would otherwise stay unescaped.
    bool IsSpace(wchar_t c)
    {
        switch (static_cast<char32_t>(c))
        {
        case 0x09: case 0x0A: case 0x0B: case 0x0C: case 0x0D: case 0x20: case 0x85: case 0xA0: case 0x1680:
        case 0x2028: case 0x2029: case 0x202F: case 0x205F: case 0x3000:
            return true;
        default:
            return c >= 0x2000 && c <= 0x200A;
        }
    }

    std::wstring_view Trim(std::wstring_view text)
    {
        while (!text.empty() && IsSpace(text.front()))
        {
            text.remove_prefix(1);
        }
        while (!text.empty() && IsSpace(text.back()))
        {
            text.remove_suffix(1);
        }
        return text;
    }

    std::vector<std::wstring_view> SplitWhitespace(std::wstring_view text)
    {
        std::vector<std::wstring_view> parts;
        size_t i = 0;
        while (i < text.size())
        {
            while (i < text.size() && IsSpace(text[i]))
            {
                ++i;
            }
            size_t start = i;
            while (i < text.size() && !IsSpace(text[i]))
            {
                ++i;
            }
            if (i > start)
            {
                parts.push_back(text.substr(start, i - start));
            }
        }
        return parts;
    }

    std::vector<std::wstring_view> Split(std::wstring_view text, wchar_t separator)
    {
        std::vector<std::wstring_view> parts;
        size_t start = 0;
        while (start <= text.size())
        {
            size_t end = text.find(separator, start);
            if (end == std::wstring_view::npos)
            {
                end = text.size();
            }
            if (end > start)
            {
                parts.push_back(text.substr(start, end - start));
            }
            start = end + 1;
        }
        return parts;
    }
}
