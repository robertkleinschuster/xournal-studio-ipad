#pragma once

#include "xournal/model/Color.h"
#include "xournal/model/Xml.h"
#include <optional>
#include <vector>

namespace xournal
{
    // Optional root attributes, ignored by other readers. Ink still uses ordinary Xournal++ colors.
    // A snapshot, never a reference to another installation's settings.
    struct ColorPalette
    {
        std::wstring id, name;
        std::vector<Color> colors;
        bool operator==(ColorPalette const&) const = default;
    };
    std::optional<ColorPalette> ReadColorPalette(XmlElement const& root);
    // Returns whether anything changed. Null removes only this app's palette attributes.
    bool WriteColorPalette(XmlElement& root, std::optional<ColorPalette> const& palette);
}
