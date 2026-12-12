// XSDocument's tools: eraser, lasso selection, clipboard, texts - the core's PageEditor, made undoable and autosaved.
#import "XSDocument+Internal.h"

#include "xournal/model/StrokeSnap.h"
#include "xournal/model/Strokes.h"
#include "XSPageRenderer.h"

#include "xournal/io/XmlText.h"
#include "xournal/model/ToolGeometry.h"
#include "xournal/model/XoppClip.h"
#include "xournal/model/XoppImage.h"

#include <algorithm>
#include <memory>

using namespace xournal;

static const TextMeasure kMeasure = [](XmlElement const &text) { return xs::MeasureText(XoppText::Read(text)); };

// The area a swap touches (before it is applied: what it removes is still there, what it restores carries its bounds).
static xournal::Rect AreaOf(PageSwap const &swap, InkStore const &ink) {
    xournal::Rect r;
    for (StrokeId id : swap.removeStrokes) if (ink.Contains(id)) r = Union(r, ink.Get(id).bounds);
    for (auto const &s : swap.restoreStrokes) r = Union(r, s.entry.bounds);
    auto item = [](XmlElement const &e) { if (e.Name() == L"stroke") return Strokes::ReadShape(e)->Bounds(); return XoppText::IsText(e) ? kMeasure(e) : XoppImage::GetBounds(e); };
    for (auto const &e : swap.removeItems) r = Union(r, item(*e));
    for (auto const &p : swap.restoreItems) r = Union(r, item(*p.item));
    return r;
}

static Selection SelectionOf(PagePlacement const &p) {
    Selection s;
    for (auto const &[id, entry] : p.strokes) s.strokes.push_back(id);
    for (auto const &item : p.items) s.items.push_back(item.item);
    return s;
}

@implementation XSDocument (Editing)

- (std::vector<std::vector<xournal::Point>>)linesNear:(xournal::Point)a or:(xournal::Point)b radius:(double)radius
                                               onPage:(NSInteger)index {
    if (index < 0 || index >= self.pageCount) return {};
    return xournal::StrokeSnap::Neighbours([self inkOfPage:index], a, b, radius);
}

#pragma mark - Undo

// One undo step in its own group (the editor does not group by event) - while undoing or redoing, the manager's.
- (void)registerStep:(void (^)(XSDocument *target))handler name:(NSString *)name {
    NSUndoManager *um = self.undoManager;
    BOOL group = !um.isUndoing && !um.isRedoing;
    if (group) [um beginUndoGrouping];
    [um registerUndoWithTarget:self handler:handler];
    [um setActionName:name];
    if (group) [um endUndoGrouping];
}

// The steps name their page by its identity: pages may have moved in between (a removed page is back before a step on
// it is undone).
- (void)registerSwap:(PageSwap)swap page:(NSInteger)index name:(NSString *)name {
    auto shared = std::make_shared<PageSwap>(std::move(swap));
    uint64_t page = [self idOfPage:index];
    [self registerStep:^(XSDocument *target) {
        NSInteger now = [target indexOfPageID:page];
        if (now != NSNotFound) [target applySwap:*shared page:now name:name];
    } name:name];
}

- (void)applySwap:(PageSwap const &)swap page:(NSInteger)index name:(NSString *)name {
    PageEditor editor = [self editorOfPage:index];
    xournal::Rect area = AreaOf(swap, [self inkOfPage:index]);
    [self registerSwap:editor.Apply(swap) page:index name:name];
    [self pageChanged:index rect:XSCGRect(area) added:NO];
}

- (void)registerPlacement:(PagePlacement)placement page:(NSInteger)index name:(NSString *)name {
    auto shared = std::make_shared<PagePlacement>(std::move(placement));
    uint64_t page = [self idOfPage:index];
    [self registerStep:^(XSDocument *target) {
        NSInteger now = [target indexOfPageID:page];
        if (now != NSNotFound) [target restorePlacement:*shared page:now name:name];
    } name:name];
}

- (void)restorePlacement:(PagePlacement const &)placement page:(NSInteger)index name:(NSString *)name {
    PageEditor editor = [self editorOfPage:index];
    Selection s = SelectionOf(placement);
    xournal::Rect before = editor.BoundsOf(s, kMeasure);
    [self registerPlacement:editor.Restore(placement) page:index name:name];
    [self pageChanged:index rect:XSCGRect(Union(before, editor.BoundsOf(s, kMeasure))) added:NO];
}

#pragma mark - Eraser

- (void)eraseAlong:(std::vector<xournal::Point> const &)centers radius:(double)radius wholeStrokes:(BOOL)whole
            square:(BOOL)square onPage:(NSInteger)index drag:(EraseDrag &)drag {
    xournal::Rect changed = [self editorOfPage:index].Erase(centers, radius, whole, drag,
        square ? xournal::StrokeCut::EraserShape::Square : xournal::StrokeCut::EraserShape::Circle);
    if (changed.width > 0) [self pageChanged:index rect:XSCGRect(changed) added:NO];
}

- (void)endErasing:(EraseDrag const &)drag onPage:(NSInteger)index {
    if (drag.removed.empty() && drag.added.empty()) return;
    [self registerSwap:drag.Undo() page:index name:@"Radieren"];
}

- (void)revertErasing:(EraseDrag const &)drag onPage:(NSInteger)index {
    if (drag.removed.empty() && drag.added.empty()) return;
    PageEditor editor = [self editorOfPage:index];
    PageSwap undo = drag.Undo();
    xournal::Rect area = AreaOf(undo, [self inkOfPage:index]);
    editor.Apply(undo);
    [self pageChanged:index rect:XSCGRect(area) added:NO];
}

#pragma mark - Selection

- (Selection)selectInLasso:(std::vector<xournal::Point> const &)lasso onPage:(NSInteger)index {
    return [self editorOfPage:index].Select(lasso, kMeasure);
}

- (Selection)selectAt:(xournal::Point)point radius:(double)radius onPage:(NSInteger)index {
    return [self editorOfPage:index].SelectAt(point, radius, kMeasure);
}

- (xournal::Rect)boundsOfSelection:(Selection const &)selection onPage:(NSInteger)index {
    return [self editorOfPage:index].BoundsOf(selection, kMeasure);
}

- (std::optional<xournal::LineFrame>)lineOfSelection:(Selection const &)selection onPage:(NSInteger)index {
    return [self editorOfPage:index].LineOf(selection);
}

- (void)transformSelection:(Selection const &)selection by:(Matrix const &)m onPage:(NSInteger)index {
    PageEditor editor = [self editorOfPage:index];
    xournal::Rect before = editor.BoundsOf(selection, kMeasure);
    PagePlacement placement = editor.Capture(selection);
    editor.Transform(selection, m);
    [self registerPlacement:std::move(placement) page:index name:@"Verschieben"];
    [self pageChanged:index rect:XSCGRect(Union(before, editor.BoundsOf(selection, kMeasure))) added:NO];
}

- (Selection)transferSelection:(Selection const &)selection fromPage:(NSInteger)source toPage:(NSInteger)target
                           by:(Matrix const &)m {
    PageEditor from = [self editorOfPage:source], to = [self editorOfPage:target];
    xournal::Rect before = from.BoundsOf(selection, kMeasure);
    auto moved = from.Transfer(selection, to, m, kMeasure);
    if (moved.selection.Empty()) return {};
    [self.undoManager beginUndoGrouping];
    [self registerSwap:std::move(moved.sourceUndo) page:source name:@"Verschieben"];
    [self registerSwap:std::move(moved.targetUndo) page:target name:@"Verschieben"];
    [self.undoManager endUndoGrouping];
    [self pageChanged:source rect:XSCGRect(before) added:NO];
    [self pageChanged:target rect:XSCGRect(to.BoundsOf(moved.selection, kMeasure)) added:NO];
    return moved.selection;
}

- (BOOL)recolorSelection:(Selection const &)selection to:(xournal::Color)color onPage:(NSInteger)index {
    PageEditor editor = [self editorOfPage:index];
    xournal::Rect area = editor.BoundsOf(selection, kMeasure);   // before: the old strokes are gone after
    auto undo = editor.Recolor(selection, color);
    if (!undo) return NO;
    [self registerPlacement:std::move(*undo) page:index name:@"Farbe ändern"];
    [self pageChanged:index rect:XSCGRect(area) added:NO];
    return YES;
}

- (void)removeSelection:(Selection const &)selection onPage:(NSInteger)index name:(NSString *)name {
    if (selection.Empty()) return;
    xournal::Rect area = [self boundsOfSelection:selection onPage:index];
    [self registerSwap:[self editorOfPage:index].Remove(selection) page:index name:name];
    [self pageChanged:index rect:XSCGRect(area) added:NO];
}

- (NSData *)clipOfSelection:(Selection const &)selection onPage:(NSInteger)index {
    auto bytes = io::SerializeXml(*[self editorOfPage:index].Copy(selection, kMeasure));
    return [NSData dataWithBytes:bytes.data() length:bytes.size()];
}

- (Selection)pasteClip:(NSData *)clip centeredAt:(xournal::Point)center onPage:(NSInteger)index {
    XmlElementPtr root;
    try {
        root = io::ParseXml({(uint8_t const *)clip.bytes, clip.length});
    } catch (std::exception const &e) {
        NSLog(@"paste: %s", e.what());
        return {};
    }
    if (!root || root->Name() != L"clip") return {};
    xournal::Size size = XoppClip::GetSize(*root);
    XoppPage &page = [self xoppPage:index];
    // centered at the point, kept on the page where it fits
    double x = std::clamp(center.x - size.width / 2, 0.0, std::max(0.0, page.Width() - size.width));
    double y = std::clamp(center.y - size.height / 2, 0.0, std::max(0.0, page.Height() - size.height));
    auto [pasted, undo] = [self editorOfPage:index].Paste(*root, Matrix::Translation(x, y));
    if (pasted.Empty()) return pasted;
    [self registerSwap:std::move(undo) page:index name:@"Einfügen"];
    [self pageChanged:index rect:XSCGRect([self boundsOfSelection:pasted onPage:index]) added:NO];
    return pasted;
}

#pragma mark - Texts

- (XmlElementPtr)textAt:(xournal::Point)point onPage:(NSInteger)index {
    auto texts = [self xoppPage:index].Texts();
    for (auto it = texts.rbegin(); it != texts.rend(); ++it) {
        xournal::Rect r = kMeasure(**it);
        if (point.x >= r.x && point.x <= r.Right() && point.y >= r.y && point.y <= r.Bottom()) return *it;
    }
    return nullptr;
}

- (void)addFilledContour:(std::vector<xournal::Point> const &)points color:(xournal::Color)color onPage:(NSInteger)index {
    auto element = Strokes::Filled(points, color);
    if (!element) return;
    [self registerSwap:[self editorOfPage:index].AddItem(element) page:index name:@"Fläche füllen"];
    [self pageChanged:index rect:XSCGRect(Strokes::ReadShape(*element)->Bounds()) added:NO];
}

- (XmlElementPtr)addText:(TextEdit const &)edit onPage:(NSInteger)index {
    if (edit.content.empty()) return nullptr;
    auto text = XoppText::Create(edit);
    [self registerSwap:[self editorOfPage:index].AddItem(text) page:index name:@"Text"];
    [self pageChanged:index rect:XSCGRect(kMeasure(*text)) added:NO];
    return text;
}

- (void)applyText:(TextEdit const &)edit to:(XmlElementPtr const &)text onPage:(NSInteger)index {
    if (edit.content.empty()) {
        [self removeSelection:Selection{{}, {text}} onPage:index name:@"Text"];
        return;
    }
    PageEditor editor = [self editorOfPage:index];
    xournal::Rect before = kMeasure(*text);
    PagePlacement placement = editor.Capture(Selection{{}, {text}});
    XoppText::Apply(*text, edit);
    if (placement.items[0].attributes.size() == text->Attributes().size() && placement.items[0].content == text->Value()) {
        bool same = true;
        for (size_t i = 0; i < text->Attributes().size(); i++) {
            same = same && text->Attributes()[i].name == placement.items[0].attributes[i].name &&
                   text->Attributes()[i].value == placement.items[0].attributes[i].value;
        }
        if (same) return;   // nothing changed: no undo step, no save
    }
    [self registerPlacement:std::move(placement) page:index name:@"Text"];
    [self pageChanged:index rect:XSCGRect(Union(before, kMeasure(*text))) added:NO];
}

@end
