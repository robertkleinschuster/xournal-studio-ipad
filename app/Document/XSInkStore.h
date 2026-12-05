// XSInkStore - a page's ink layer on iPad: the shared core's InkView (xournal/model/Ink.h), as InkPages is on Windows.
// The page's strokes that can be ink live here while the document is open; PageInk writes them back into the XML when
// a snapshot is taken (save), keeping every unchanged stroke's original element - so nothing of the file is lost.
//
// Each stroke keeps the shape it is drawn with: a stroke from the file the shape of its element (exactly what the file
// says), a new one the shape of the element it will be written as.
#pragma once

#include "xournal/model/Ink.h"
#include "xournal/model/StrokeShape.h"
#include "xournal/model/Xml.h"

#include <optional>
#include <unordered_map>
#include <vector>

namespace xs
{
    class InkStore : public xournal::InkView
    {
    public:
        struct Entry
        {
            xournal::StrokeInk ink;
            xournal::StrokeShape shape;
            xournal::Rect bounds;
        };

        /// A stroke from the file (its element gives the shape).
        xournal::StrokeId AddFromFile(xournal::StrokeInk ink, xournal::XmlElement const& element);
        /// A new stroke on top; nothing for a stroke without samples.
        std::optional<xournal::StrokeId> AddNew(xournal::StrokeInk ink);
        /// Puts a removed stroke back at its place in the drawing order.
        void Restore(xournal::StrokeId id, Entry entry, size_t index);
        /// Removes a stroke; its entry and place for Restore.
        std::pair<Entry, size_t> Remove(xournal::StrokeId id);

        Entry const& Get(xournal::StrokeId id) const { return entries.at(id); }
        std::vector<xournal::StrokeId> const& Order() const { return order; }

        /// Strokes whose drawn line passes within `radius` of `p` (page units), top first.
        std::vector<xournal::StrokeId> Near(xournal::Point p, double radius) const;

        // InkView
        std::vector<xournal::StrokeId> Strokes() const override { return order; }
        xournal::Matrix TransformOf(xournal::StrokeId) const override { return {}; }
        xournal::StrokeInk InkOf(xournal::StrokeId id) const override { return entries.at(id).ink; }

    private:
        xournal::StrokeId Insert(Entry entry);

        std::vector<xournal::StrokeId> order;
        std::unordered_map<xournal::StrokeId, Entry> entries;
        xournal::StrokeId next = 1;
    };
}
