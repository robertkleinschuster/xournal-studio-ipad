#include "xournal/model/PageEditor.h"

#include "xournal/model/StrokeCut.h"
#include "xournal/model/Strokes.h"
#include "xournal/model/ToolGeometry.h"
#include "xournal/model/XoppClip.h"
#include "xournal/model/XoppImage.h"
#include "xournal/model/XoppText.h"

#include <algorithm>
#include <numbers>

namespace xournal
{
    PageSwap PageEditor::Apply(PageSwap const& swap)
    {
        PageSwap inverse;
        for (StrokeId id : swap.removeStrokes)
        {
            if (ink.Contains(id)) inverse.restoreStrokes.push_back(RemoveStroke(id));
        }
        // In reverse: each place was taken after the strokes removed before it were gone.
        for (auto it = swap.restoreStrokes.rbegin(); it != swap.restoreStrokes.rend(); ++it)
        {
            ink.Restore(it->id, it->entry, it->index);
            inverse.removeStrokes.push_back(it->id);
        }
        inverse.restoreItems = RemoveItems(swap.removeItems);
        RestoreItems(swap.restoreItems);
        for (auto const& place : swap.restoreItems) inverse.removeItems.push_back(place.item);
        return inverse;
    }

    PagePlacement PageEditor::Capture(Selection const& selection) const
    {
        PagePlacement p;
        std::vector<StrokeId> present;
        for (StrokeId id : selection.strokes)
        {
            if (!ink.Contains(id)) continue;
            p.strokes.push_back({ id, ink.Get(id) });
            present.push_back(id);
        }
        p.coordinates = page.Ink().CapturePlacement(present, [this](StrokeId id) { return ink.TransformOf(id); });
        for (auto const& item : selection.items)
        {
            std::optional<std::wstring> content;
            if (XoppText::IsText(*item)) content = item->Value();
            p.items.push_back({ item, item->Attributes(), std::move(content) });
        }
        return p;
    }

    PagePlacement PageEditor::Restore(PagePlacement const& placement)
    {
        Selection now;
        for (auto const& [id, entry] : placement.strokes) now.strokes.push_back(id);
        for (auto const& item : placement.items) now.items.push_back(item.item);
        PagePlacement before = Capture(now);
        std::vector<std::optional<StrokeId>> current;
        for (auto const& [id, entry] : placement.strokes)
        {
            bool here = ink.Contains(id);
            if (here) ink.Replace(id, entry);
            current.push_back(here ? std::optional(id) : std::nullopt);
        }
        page.Ink().RestorePlacement(placement.coordinates, current);
        for (auto const& item : placement.items)
        {
            item.item->ClearAttributes();
            for (auto const& a : item.attributes) item.item->AddAttribute(a);
            if (item.content) item.item->SetValue(*item.content);
        }
        return before;
    }

    Rect PageEditor::Erase(std::vector<Point> const& centers, double radius, bool wholeStrokes, EraseDrag& drag,
        StrokeCut::EraserShape shape)
    {
        bool square = shape == StrokeCut::EraserShape::Square;
        if (centers.empty())
        {
            return {};
        }
        Rect sweep{ centers[0].x, centers[0].y, 0, 0 };
        for (Point c : centers) sweep = Rect::FromCorners({ std::min(sweep.x, c.x), std::min(sweep.y, c.y) },
            { std::max(sweep.Right(), c.x), std::max(sweep.Bottom(), c.y) });
        sweep = { sweep.x - radius, sweep.y - radius, sweep.width + 2 * radius, sweep.height + 2 * radius };

        std::vector<StrokeId> whole;
        if (wholeStrokes)
        {
            for (Point c : centers)
            {
                for (StrokeId id : ink.Near(c, square ? radius * std::numbers::sqrt2 : radius)) // the square's corners
                {
                    if (std::find(whole.begin(), whole.end(), id) == whole.end()) whole.push_back(id);
                }
            }
        }
        Rect changed;
        std::vector<StrokeId> order = ink.Order();
        for (StrokeId id : order)
        {
            InkStore::Entry const& entry = ink.Get(id);
            if (!Intersects(entry.bounds, sweep)) continue;
            std::vector<XmlElementPtr> pieces;
            if (wholeStrokes)
            {
                if (std::find(whole.begin(), whole.end(), id) == whole.end()) continue;
                // a square reaches less far than the circle around it: only what it really touches
                if (square && !StrokeCut::Erase(*page.Ink().ElementOf(id), centers, radius, shape)) continue;
            }
            else
            {
                auto cut = StrokeCut::Erase(*page.Ink().ElementOf(id), centers, radius, shape);
                if (!cut) continue;
                pieces = std::move(*cut);
            }
            changed = Union(changed, entry.bounds);
            auto mine = std::find(drag.added.begin(), drag.added.end(), id);
            if (mine != drag.added.end())
            {
                drag.added.erase(mine); // a piece of this drag cut again: it was never there before
                ink.Remove(id);
            }
            else
            {
                drag.removed.push_back(RemoveStroke(id));
            }
            for (auto const& piece : pieces)
            {
                if (auto added = AddStrokeElement(piece)) drag.added.push_back(*added);
            }
        }
        return changed;
    }

    Selection PageEditor::Select(std::vector<Point> const& lasso, TextMeasure const& measure) const
    {
        Selection s;
        if (lasso.size() < 3)
        {
            return s;
        }
        for (StrokeId id : ink.Order())
        {
            if (AllInPolygon(lasso, ink.Get(id).shape.points)) s.strokes.push_back(id);
        }
        for (auto const& image : page.Images().List())
        {
            if (RectInPolygon(lasso, ItemBounds(*image, measure))) s.items.push_back(image);
        }
        for (auto const& text : page.Texts())
        {
            if (RectInPolygon(lasso, ItemBounds(*text, measure))) s.items.push_back(text);
        }
        return s;
    }

    Selection PageEditor::SelectAt(Point p, double radius, TextMeasure const& measure) const
    {
        auto contains = [&](XmlElement const& item)
        {
            Rect r = ItemBounds(item, measure);
            return p.x >= r.x - radius && p.x <= r.Right() + radius && p.y >= r.y - radius && p.y <= r.Bottom() + radius;
        };
        auto texts = page.Texts();
        for (auto it = texts.rbegin(); it != texts.rend(); ++it)
        {
            if (contains(**it)) return { {}, { *it } };
        }
        auto strokes = ink.Near(p, radius);
        if (!strokes.empty())
        {
            return { { strokes.front() }, {} };
        }
        auto images = page.Images().List();
        for (auto it = images.rbegin(); it != images.rend(); ++it)
        {
            if (contains(**it)) return { {}, { *it } };
        }
        return {};
    }

    Rect PageEditor::ItemBounds(XmlElement const& item, TextMeasure const& measure) const
    {
        if (XoppText::IsText(item))
        {
            return measure ? measure(item) : Rect{};
        }
        return XoppImage::GetBounds(item);
    }

    Rect PageEditor::BoundsOf(Selection const& selection, TextMeasure const& measure) const
    {
        Rect r;
        for (StrokeId id : selection.strokes)
        {
            if (ink.Contains(id)) r = Union(r, ink.Get(id).bounds);
        }
        for (auto const& item : selection.items) r = Union(r, ItemBounds(*item, measure));
        return r;
    }

    std::optional<LineFrame> PageEditor::LineOf(Selection const& selection) const
    {
        if (!selection.items.empty() || selection.strokes.size() != 1 || !ink.Contains(selection.strokes[0])) return std::nullopt;
        return LineFrameOf(ink.Get(selection.strokes[0]).shape.points);
    }

    void PageEditor::Transform(Selection const& selection, Matrix const& m)
    {
        for (StrokeId id : selection.strokes)
        {
            if (!ink.Contains(id)) continue;
            ink.Transform(id, m);
            page.Ink().RecordTransform(id, m);
        }
        for (auto const& item : selection.items)
        {
            if (XoppText::IsText(*item)) XoppText::Transform(*item, m);
            else if (XoppImage::IsImage(*item)) XoppImage::SetBounds(*item, XoppImage::Transform(XoppImage::GetBounds(*item), m));
        }
    }

    PageSwap PageEditor::Remove(Selection const& selection) { return Apply({ selection.strokes, {}, selection.items, {} }); }

    XmlElementPtr PageEditor::Copy(Selection const& selection, TextMeasure const& measure) const
    {
        std::vector<XmlElementPtr> elements;
        for (auto const& item : selection.items)
        {
            if (XoppImage::IsImage(*item)) elements.push_back(item);
        }
        for (StrokeId id : ink.Order()) // drawing order
        {
            if (std::find(selection.strokes.begin(), selection.strokes.end(), id) != selection.strokes.end())
            {
                elements.push_back(page.Ink().ElementOf(id));
            }
        }
        for (auto const& item : selection.items)
        {
            if (XoppText::IsText(*item)) elements.push_back(item);
        }
        return XoppClip::Create(BoundsOf(selection, measure), elements);
    }

    std::pair<Selection, PageSwap> PageEditor::Paste(XmlElement const& clip, Matrix const& m)
    {
        Selection s;
        std::vector<XmlElementPtr> items;
        for (auto const& e : XoppClip::Place(clip, m))
        {
            if (e->Name() == L"stroke")
            {
                if (auto id = AddStrokeElement(e)) s.strokes.push_back(*id);
            }
            else if (XoppText::IsText(*e) || XoppImage::IsImage(*e))
            {
                items.push_back(e);
            }
        }
        page.AddToTopLayer(items);
        s.items = items;
        return { s, PageSwap{ s.strokes, {}, items, {} } };
    }

    PageTransfer PageEditor::Transfer(Selection const& selection, PageEditor& target, Matrix const& m, TextMeasure const& measure)
    {
        if (&page == &target.page || selection.Empty()) return {};
        Rect bounds = BoundsOf(selection, measure);
        auto clip = Copy(selection, measure);
        auto [moved, targetUndo] = target.Paste(*clip, Matrix::Translation(bounds.x, bounds.y) * m);
        if (moved.Empty()) return {};
        return { std::move(moved), Remove(selection), std::move(targetUndo) };
    }

    std::optional<PageSwap> PageEditor::ReplaceStroke(StrokeId id, StrokeInk with) { return ReplaceStrokes({ id }, std::move(with)); }

    std::optional<PageSwap> PageEditor::ReplaceStrokes(std::vector<StrokeId> const& ids, StrokeInk with)
    {
        if (ids.empty() || with.samples.empty()) return std::nullopt;
        for (size_t i = 0; i < ids.size(); ++i)
        {
            if (!ink.Contains(ids[i]) || std::find(ids.begin(), ids.begin() + static_cast<std::ptrdiff_t>(i), ids[i]) != ids.begin() + static_cast<std::ptrdiff_t>(i))
            {
                return std::nullopt;
            }
        }
        std::vector<RemovedStroke> old;
        for (StrokeId id : ids) old.push_back(RemoveStroke(id));
        auto added = ink.AddNew(std::move(with));
        if (!added)
        {
            // back in reverse: each place was taken after the strokes removed before it were gone
            for (auto it = old.rbegin(); it != old.rend(); ++it) ink.Restore(it->id, std::move(it->entry), it->index);
            return std::nullopt;
        }
        return PageSwap{ { *added }, std::move(old), {}, {} };
    }

    std::optional<PagePlacement> PageEditor::Recolor(Selection const& selection, Color color)
    {
        PagePlacement before = Capture(Selection{ selection.strokes, {} });
        bool changed = false;
        for (auto const& [id, captured] : before.strokes)
        {
            InkStore::Entry entry = captured;
            Color inkColor = color;
            inkColor.a = entry.ink.look.color.a; // a highlighter's transparency is the ink's, not its look's
            auto element = page.Ink().ElementOf(id);
            std::optional<Color> written;
            if (element)
            {
                Color old = ParseColor(element->Attribute(L"color"), Colors::Black);
                written = color;
                written->a = old.a; // a stroke keeps its transparency (a highlighter's, a translucent pen's)
                if (*written == old) written.reset();
            }
            if (entry.ink.look.color == inkColor && !written) continue;
            entry.ink.look.color = inkColor;
            ink.Replace(id, entry);
            if (written) page.Ink().RecordColor(id, *written);
            changed = true;
        }
        if (!changed) return std::nullopt;
        return before;
    }

    PageSwap PageEditor::AddItem(XmlElementPtr item)
    {
        page.AddToTopLayer({ item });
        return { {}, {}, { item }, {} };
    }

    std::optional<StrokeId> PageEditor::AddStrokeElement(XmlElementPtr const& element)
    {
        auto strokeInk = Strokes::InkOf(*element);
        if (!strokeInk)
        {
            return std::nullopt; // not ink (filled, dashed, ...): nothing the tools make
        }
        StrokeId id = ink.AddFromElement(std::move(*strokeInk), *element);
        page.Ink().Adopt(id, element);
        return id;
    }

    RemovedStroke PageEditor::RemoveStroke(StrokeId id)
    {
        auto [entry, index] = ink.Remove(id);
        return { id, std::move(entry), index };
    }

    std::vector<ItemPlace> PageEditor::RemoveItems(std::vector<XmlElementPtr> const& items)
    {
        std::vector<ItemPlace> places;
        for (auto const& item : items)
        {
            XmlElement* layer = item->Parent();
            if (!layer) continue;
            for (auto const& candidate : page.Layers()) // the layer's owning pointer, to keep it in the place
            {
                if (candidate.get() == layer) places.push_back({ item, candidate, layer->IndexOf(item.get()) });
            }
        }
        for (auto const& place : places) place.item->Remove();
        return places;
    }

    void PageEditor::RestoreItems(std::vector<ItemPlace> const& places)
    {
        auto ordered = places;
        std::stable_sort(ordered.begin(), ordered.end(), [](auto const& a, auto const& b) { return a.index < b.index; });
        for (auto const& place : ordered)
        {
            auto children = place.layer->Elements();
            if (place.index < static_cast<int>(children.size())) place.layer->InsertBefore(children[static_cast<size_t>(place.index)].get(), place.item);
            else place.layer->Append(place.item);
        }
    }
}
