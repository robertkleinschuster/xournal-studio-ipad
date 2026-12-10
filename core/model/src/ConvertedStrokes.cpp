#include "ConvertedStrokes.h"

#include "xournal/model/Strokes.h"

namespace xournal
{
    XmlElementPtr ConvertedStrokes::ElementOf(StrokeId id, InkView const& ink, Matrix const& transform)
    {
        auto it = elements.find(id);
        StrokeInk const& stroke = ink.InkOf(id);
        if (it == elements.end() || it->second.transform != transform || it->second.look != stroke.look)
        {
            Converted converted{ transform, stroke.look, Strokes::ToXml(stroke, transform) };
            it = elements.insert_or_assign(id, std::move(converted)).first;
            ++conversions;
        }
        return it->second.element->Clone();
    }

    void ConvertedStrokes::Transfer(StrokeId oldId, StrokeId newId)
    {
        auto node = elements.extract(oldId);
        if (!node.empty())
        {
            node.key() = newId;
            elements.insert_or_assign(newId, std::move(node.mapped()));
        }
    }

    void ConvertedStrokes::KeepOnly(std::set<StrokeId> const& live)
    {
        std::erase_if(elements, [&](auto const& entry) { return !live.contains(entry.first); });
    }
}
