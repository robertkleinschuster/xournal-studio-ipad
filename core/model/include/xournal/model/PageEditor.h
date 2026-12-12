#pragma once

// What the editor's tools do to one page, on its element and its ink layer (InkStore): the exact and the whole-stroke
// eraser, the lasso selection (select, move/scale, delete, copy, paste), adding and changing texts. Every change returns
// what undoes it - as plain data, applied by the same object - so undo/redo is exact (no rounding, the original
// elements and their places come back).
//
// Strokes are the ink layer's (ids); texts and pictures ("items") are the page's elements, changed in place: a moved
// text or picture keeps its layer and its position in it. New strokes (pasted, the pieces of a cut stroke) are written
// as their elements at the end of the top layer, in drawing order - where they are drawn on screen too.

#include "xournal/model/InkStore.h"
#include "xournal/model/ToolGeometry.h"
#include "xournal/model/StrokeCut.h"
#include "xournal/model/XoppPage.h"

#include <functional>
#include <optional>
#include <string>
#include <vector>

namespace xournal
{
    /// What a selection holds on one page: ink strokes (ids) and texts/pictures (their elements).
    struct Selection
    {
        std::vector<StrokeId> strokes;
        std::vector<XmlElementPtr> items;
        bool Empty() const { return strokes.empty() && items.empty(); }
    };

    /// A text's area on the page, measured with the platform's font metrics (the core has none).
    using TextMeasure = std::function<Rect(XmlElement const& text)>;

    struct RemovedStroke
    {
        StrokeId id = 0;
        InkStore::Entry entry;
        size_t index = 0; // in the drawing order when it was removed
    };

    struct ItemPlace
    {
        XmlElementPtr item;
        XmlElementPtr layer;
        int index = 0; // among the layer's elements before anything was removed
    };

    /// Strokes and items taken out and put (back) in - one undo step. Applying it returns its inverse.
    struct PageSwap
    {
        std::vector<StrokeId> removeStrokes;
        std::vector<RemovedStroke> restoreStrokes; // in the order they were removed
        std::vector<XmlElementPtr> removeItems;
        std::vector<ItemPlace> restoreItems;
        bool Empty() const { return removeStrokes.empty() && restoreStrokes.empty() && removeItems.empty() && restoreItems.empty(); }
    };

    /// One selection moved to another page, and the swaps restoring both pages.
    struct PageTransfer
    {
        Selection selection;
        PageSwap sourceUndo, targetUndo;
    };

    /// How strokes and items are (before a move, scale or text edit): their entries, their elements' coordinates, the
    /// items' attributes (and a text's content). Restoring it returns how they were before.
    struct PagePlacement
    {
        struct Item
        {
            XmlElementPtr item;
            std::vector<XmlAttribute> attributes;
            std::optional<std::wstring> content; // texts
        };
        std::vector<std::pair<StrokeId, InkStore::Entry>> strokes;
        std::vector<StrokePlacement> coordinates;
        std::vector<Item> items;
    };

    /// One eraser drag (one undo step): the strokes it took away that were there before it, and the pieces it left.
    struct EraseDrag
    {
        std::vector<RemovedStroke> removed;
        std::vector<StrokeId> added;
        /// The swap that undoes the drag.
        PageSwap Undo() const { return { added, removed, {}, {} }; }
    };

    class PageEditor
    {
    public:
        PageEditor(XoppPage& page, InkStore& ink) : page(page), ink(ink) {}

        /// Applies a swap; returns the one that undoes it.
        PageSwap Apply(PageSwap const& swap);
        PagePlacement Capture(Selection const& selection) const;
        /// Puts strokes and items back as captured; returns how they were.
        PagePlacement Restore(PagePlacement const& placement);

        /// The eraser at `centers` (one input event's way, page units): exact - the strokes are cut at the circles - or
        /// whole strokes. Recorded in `drag`; returns the area that changed (empty: nothing).
        Rect Erase(std::vector<Point> const& centers, double radius, bool wholeStrokes, EraseDrag& drag,
            StrokeCut::EraserShape shape = StrokeCut::EraserShape::Circle);

        /// What lies in the lasso (Xournal++'s rule, ToolGeometry): ink strokes, texts, pictures.
        Selection Select(std::vector<Point> const& lasso, TextMeasure const& measure) const;
        /// The topmost thing under a point, as drawn (texts over strokes over pictures): a tap with the lasso.
        Selection SelectAt(Point p, double radius, TextMeasure const& measure) const;
        /// The area of the selection (strokes with their widths).
        Rect BoundsOf(Selection const& selection, TextMeasure const& measure) const;
        std::optional<LineFrame> LineOf(Selection const& selection) const;
        /// Moves/scales the selection by `m` (strokes keep their widths; texts scale their size).
        void Transform(Selection const& selection, Matrix const& m);
        /// "Farbe der ausgewählten Striche" (as the Windows app): the selection's strokes get `color` in place - same
        /// ids, same elements (widths, unknown attributes, place in the layer), only the `color` attribute changes; a
        /// highlighter keeps its transparency. Texts and pictures keep theirs. Returns how they were (Restore undoes it
        /// in one step); nothing when no stroke changed.
        std::optional<PagePlacement> Recolor(Selection const& selection, Color color);
        /// Takes the selection off the page; returns the swap that puts it back.
        PageSwap Remove(Selection const& selection);
        /// The selection as a clip (XoppClip, relative to the selection's corner) for the clipboard.
        XmlElementPtr Copy(Selection const& selection, TextMeasure const& measure) const;
        /// Copies of the clip's elements placed by `m` on the page: their selection and the swap that removes them.
        std::pair<Selection, PageSwap> Paste(XmlElement const& clip, Matrix const& m);

        /// Moves to another page by a transform from source to target page units. Copies the current elements
        /// (including pending ink transforms), then removes the originals; the two swaps form one undo step.
        PageTransfer Transfer(Selection const& selection, PageEditor& target, Matrix const& m, TextMeasure const& measure);

        /// Replaces a stroke by a new one on top (a drawn stroke by its recognized shape); returns the swap that puts the
        /// old one back in its place (and takes the new one away), or nothing when either is not possible.
        std::optional<PageSwap> ReplaceStroke(StrokeId id, StrokeInk with);
        /// Replaces several strokes by one new one on top (consecutive strokes joined into one recognized shape); the
        /// swap puts them all back, each in its place, and takes the new one away - one step. Nothing when a stroke is
        /// missing or named twice, or the new one draws nothing (then nothing changed).
        std::optional<PageSwap> ReplaceStrokes(std::vector<StrokeId> const& ids, StrokeInk with);

        /// A new text (XoppText::Create's element) on the top layer; returns the swap that removes it.
        PageSwap AddItem(XmlElementPtr item);

    private:
        std::optional<StrokeId> AddStrokeElement(XmlElementPtr const& element);
        RemovedStroke RemoveStroke(StrokeId id);
        std::vector<ItemPlace> RemoveItems(std::vector<XmlElementPtr> const& items);
        void RestoreItems(std::vector<ItemPlace> const& places);
        Rect ItemBounds(XmlElement const& item, TextMeasure const& measure) const;

        XoppPage& page;
        InkStore& ink;
    };
}
