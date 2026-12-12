#include "xournal/model/ColorPalette.h"
#include "xournal/base/Text.h"

namespace xournal
{
    namespace
    {
        constexpr auto Id = L"studio-palette-id", Name = L"studio-palette-name", Values = L"studio-palette-colors";
    }

    std::optional<ColorPalette> ReadColorPalette(XmlElement const& root)
    {
        ColorPalette p{root.AttributeOr(Id, L""), root.AttributeOr(Name, L""), {}};
        auto values = root.Attribute(Values);
        if (p.id.empty() || Trim(p.name).empty() || !values) return std::nullopt;
        for (auto token : SplitWhitespace(*values))
        {
            // Strict opaque RGB: invalid values must not silently become black.
            if (token.size() != 7 || token[0] != L'#') return std::nullopt;
            for (auto c : token.substr(1))
                if (!((c >= L'0' && c <= L'9') || (c >= L'a' && c <= L'f') || (c >= L'A' && c <= L'F')))
                    return std::nullopt;
            p.colors.push_back(ParseColor(token, Colors::Black));
        }
        return p.colors.empty() ? std::nullopt : std::optional{p};
    }

    bool WriteColorPalette(XmlElement& root, std::optional<ColorPalette> const& palette)
    {
        std::wstring values;
        if (palette)
        {
            for (auto color : palette->colors)
            {
                if (!values.empty()) values += L' ';
                values += FormatColor(color).substr(0, 7);
            }
        }
        bool changed = false;
        auto set = [&](std::wstring_view key, std::wstring const& value)
        {
            auto old = root.Attribute(key);
            if (palette ? (!old || *old != value) : old != nullptr)
            {
                changed = true;
                if (palette) root.SetAttribute(key, value);
                else root.RemoveAttribute(key);
            }
        };
        set(Id, palette ? palette->id : L"");
        set(Name, palette ? palette->name : L"");
        set(Values, values);
        return changed;
    }
}
