#pragma once

// A page's ink layer while its document is open (the iPad's InkView; on Windows InkPages is): the page's strokes that
// can be ink, in drawing order. PageInk writes them back into the XML when a snapshot is taken (save), keeping every
// unchanged stroke's original element - so nothing of the file is lost.
//
// Each stroke keeps the shape it is drawn with: a stroke from an element (the file's, a pasted or a cut one) the shape
// of its element (exactly what the file says), a new one the shape of the element it will be written as. A moved or
// scaled stroke keeps its samples and gets a transform (InkView::TransformOf), as Windows ink's PointTransform.

#include "xournal/model/Ink.h"
#include "xournal/model/StrokeShape.h"
#include "xournal/model/Xml.h"

#include <optional>
#include <unordered_map>
#include <vector>

namespace xournal
{
    class InkStore : public InkView
    {
    public:
        struct Entry
        {
            StrokeInk ink;      // untransformed samples
            Matrix transform;   // how it is shown and written
            StrokeShape shape;  // as drawn (transformed)
            Rect bounds;        // of the shape
        };

        /// A stroke made from an element (its shape is the element's), on top.
        StrokeId AddFromElement(StrokeInk ink, XmlElement const& element);
        /// A new stroke on top; nothing for a stroke without samples.
        std::optional<StrokeId> AddNew(StrokeInk ink);
        /// Puts a removed stroke back at its place in the drawing order.
        void Restore(StrokeId id, Entry entry, size_t index);
        /// Removes a stroke; its entry and place for Restore.
        std::pair<Entry, size_t> Remove(StrokeId id);
        /// Moves/scales a stroke by `m` after its transform (its shape's points follow; widths stay).
        void Transform(StrokeId id, Matrix const& m);
        /// Puts back an entry taken with Get (undo of a transform): same stroke, same place.
        void Replace(StrokeId id, Entry entry);

        bool Contains(StrokeId id) const { return entries.contains(id); }
        Entry const& Get(StrokeId id) const { return entries.at(id); }
        std::vector<StrokeId> const& Order() const { return order; }

        /// Strokes whose drawn line passes within `radius` of `p` (page units), top first.
        std::vector<StrokeId> Near(Point p, double radius) const;

        // InkView
        std::vector<StrokeId> Strokes() const override { return order; }
        Matrix TransformOf(StrokeId id) const override { return entries.at(id).transform; }
        StrokeInk InkOf(StrokeId id) const override { return entries.at(id).ink; }

    private:
        StrokeId Insert(Entry entry);

        std::vector<StrokeId> order;
        std::unordered_map<StrokeId, Entry> entries;
        StrokeId next = 1;
    };
}
