// Value bridge shared by document creation and the document's palette property. Objective-C++ only.
#import "XSColorPalettes.h"
#include "xournal/base/Text.h"
#include "xournal/model/ColorPalette.h"

static inline std::optional<xournal::ColorPalette> XSCorePalette(XSColorPalette *palette) {
    if (!palette) return std::nullopt;
    xournal::ColorPalette p{xournal::FromUtf8(palette.identifier.UTF8String), xournal::FromUtf8(palette.name.UTF8String), {}};
    for (NSNumber *n in palette.rgb) {
        unsigned v = n.unsignedIntValue;
        p.colors.push_back({255, (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v});
    }
    return p;
}
static inline XSColorPalette *XSAppPalette(std::optional<xournal::ColorPalette> const& palette) {
    if (!palette) return nil;
    NSMutableArray *rgb = [NSMutableArray new];
    for (auto c : palette->colors) [rgb addObject:@(((unsigned)c.r << 16) | ((unsigned)c.g << 8) | c.b)];
    return [[XSColorPalette alloc] initWithID:[NSString stringWithUTF8String:xournal::ToUtf8(palette->id).c_str()]
        name:[NSString stringWithUTF8String:xournal::ToUtf8(palette->name).c_str()] rgb:rgb];
}
static inline void XSSetDefaultPalette(xournal::XmlElement& root) {
    XSColorPalettes *store = XSColorPalettes.shared;
    xournal::WriteColorPalette(root, XSCorePalette([store paletteWithID:store.defaultID]));
}
