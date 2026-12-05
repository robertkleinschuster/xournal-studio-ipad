#include "xournal/base/Text.h"

#include <cwctype>

namespace xournal
{
    bool StartsWithIgnoreCase(std::wstring_view text, std::wstring_view prefix)
    {
        return text.size() >= prefix.size() && EqualsIgnoreCase(text.substr(0, prefix.size()), prefix);
    }

    bool IsSpace(wchar_t c)
    {
        return std::iswspace(c) != 0;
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
