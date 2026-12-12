// The editor's tools on a page (PageEditor over an InkStore): erasing, moving, deleting, copying, pasting and texts
// end up in the page's snapshot as Xournal++ writes them, and undo/redo gives back exactly what was there.

#include "TestSupport.h"

#include "xournal/io/DocumentFile.h"
#include "xournal/io/XmlText.h"
#include "xournal/model/PageEditor.h"
#include "xournal/model/Snapshot.h"
#include "xournal/model/Strokes.h"
#include "xournal/model/ToolGeometry.h"
#include "xournal/model/XoppClip.h"
#include "xournal/model/XoppImage.h"
#include "xournal/model/XoppPage.h"
#include "xournal/model/XoppText.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    namespace
    {
        constexpr std::string_view Page = R"(<page width="200" height="200"><background type="solid" color="#ffffffff" style="plain"/>
<layer>
<stroke tool="pen" color="#ff0000ff" width="2 1 1.5 2 2.5" extra="x">0 10 10 10 20 10 30 10 40 10</stroke>
<image left="100" top="100" right="120" bottom="110">AAAA</image>
<text font="Sans" size="10" x="50" y="50" color="#000000ff">Hallo</text>
<stroke tool="pen" color="#000000ff" width="1.41">0 150 40 150</stroke>
<stroke tool="pen" color="#000000ff" width="1" style="dash">0 190 40 190</stroke>
</layer></page>)";

        // A page with its ink layer, as the app opens one.
        struct Editing
        {
            std::shared_ptr<XoppPage> page;
            InkStore ink;
            std::vector<StrokeId> fileStrokes;

            explicit Editing(std::string_view xml = Page) : page(XoppPage::FromXml(Xml(xml)))
            {
                std::vector<std::pair<StrokeId, XmlElementPtr>> attached;
                for (auto& record : page->Ink().ReadStrokes())
                {
                    StrokeId id = ink.AddFromElement(std::move(record.ink), *record.element);
                    attached.push_back({ id, record.element });
                    fileStrokes.push_back(id);
                }
                page->Ink().Attach(ink, attached);
            }
            ~Editing() { page->Ink().Detach(); }

            PageEditor Editor() { return PageEditor(*page, ink); }
            XmlElementPtr Snapshot() { return Normalized(*page->Snapshot()); }
            std::vector<XmlElementPtr> Strokes() { return Snapshot()->Element(L"layer")->Elements(L"stroke"); }
        };

        // Texts are measured by the platform; here: 6 points per character, 1.2 lines.
        Rect Measure(XmlElement const& text)
        {
            auto t = XoppText::Read(text);
            Point at = t.transform.Translation();
            return { at.x, at.y, 6.0 * static_cast<double>(t.content.size()), 1.2 * t.size };
        }

        void ExpectSame(XmlElementPtr const& expected, XmlElementPtr const& actual)
        {
            EXPECT_TRUE(expected->DeepEquals(*actual)) << "expected\n"
                << std::string(reinterpret_cast<char const*>(io::SerializeXml(*expected).data()), io::SerializeXml(*expected).size())
                << "\nactual\n"
                << std::string(reinterpret_cast<char const*>(io::SerializeXml(*actual).data()), io::SerializeXml(*actual).size());
        }
    }

    TEST(PageEditor, EndpointEditsKeepLineIdentityAndRoundTripWithExactUndo)
    {
        Editing e;
        auto editor = e.Editor();
        Selection selection{{e.fileStrokes[1]}, {}};
        auto line = editor.LineOf(selection);
        ASSERT_TRUE(line);
        EXPECT_FALSE(editor.LineOf(Selection{e.fileStrokes, {}}));
        EXPECT_FALSE(editor.LineOf(Selection{{e.fileStrokes[0]}, {}}));
        auto before = e.Snapshot();
        auto undo = editor.Capture(selection);
        double width = e.ink.Get(selection.strokes[0]).shape.width;
        editor.Transform(selection, line->Drag(Handle::BottomRight, line->end, {80, 80}));
        auto after = e.Snapshot();
        auto edited = editor.LineOf(selection);
        ASSERT_TRUE(edited);
        EXPECT_NEAR(80, edited->end.x, 1e-10);
        EXPECT_NEAR(80, edited->end.y, 1e-10);
        EXPECT_DOUBLE_EQ(width, e.ink.Get(selection.strokes[0]).shape.width);
        auto bytes = io::SerializeXml(*after);
        Editing reopened(std::string_view(reinterpret_cast<char const*>(bytes.data()), bytes.size()));
        EXPECT_TRUE(reopened.Editor().LineOf(Selection{{reopened.fileStrokes[1]}, {}}));
        auto redo = editor.Restore(undo);
        ExpectSame(before, e.Snapshot());
        editor.Restore(redo);
        ExpectSame(after, e.Snapshot());
    }

    TEST(PageEditor, TransferAcrossPagesRemainsSelectableAndUndoRestoresBothPages)
    {
        // Both directions, at equal and unequal page scales (zoom cancels in the view conversion).
        for (double scale : { 0.5, 1.0, 2.0 })
        for (double offset : { -100.0, 100.0 })
        {
            Editing source, target(R"(<page width="400" height="600"><background type="solid" color="#ffffffff" style="plain"/><layer><text font="Sans" size="10" x="300" y="500">Target</text></layer></page>)");
            auto from = source.Editor(), to = target.Editor();
            Selection selected{{ source.fileStrokes[0] }, { source.page->Texts()[0], source.page->Images().List()[0] }};
            // A prior move must survive copying; the selected ink can have pending transforms and pressure widths.
            double initialY = offset < 0 ? 94 : 4;
            from.Transform(selected, Matrix::Translation(3, initialY));
            Point sourceText{ 53, 50 + initialY };
            auto sourceBefore = source.Snapshot(), targetBefore = target.Snapshot();
            Matrix mapping = Matrix::Translation(20, offset) * Matrix::Scale(scale, scale);
            auto moved = from.Transfer(selected, to, mapping, Measure);
            ASSERT_EQ(1u, moved.selection.strokes.size());
            ASSERT_EQ(2u, moved.selection.items.size());
            EXPECT_TRUE(from.SelectAt(sourceText, 0, Measure).Empty());
            Point textAt = mapping.Apply(sourceText);
            auto hit = to.SelectAt({ textAt.x + 1, textAt.y + 1 }, 0, Measure);
            ASSERT_EQ(1u, hit.items.size());
            EXPECT_EQ(L"Hallo", hit.items[0]->Value());
            EXPECT_DOUBLE_EQ(10 * scale, XoppText::Read(*hit.items[0]).size);
            auto stroke = target.page->Ink().ElementOf(moved.selection.strokes[0]);
            EXPECT_EQ(L"2 1 1.5 2 2.5", stroke->AttributeOr(L"width", L""));
            EXPECT_EQ(L"x", stroke->AttributeOr(L"extra", L""));
            auto points = target.ink.Get(moved.selection.strokes[0]).shape.points;
            ASSERT_EQ(5u, points.size());
            EXPECT_EQ(mapping.Apply({ 3, 10 + initialY }), points.front());
            EXPECT_EQ(mapping.Apply({ 43, 10 + initialY }), points.back());
            auto sourceAfter = source.Snapshot(), targetAfter = target.Snapshot();
            auto sourceBytes = io::SerializeXml(*sourceAfter), targetBytes = io::SerializeXml(*targetAfter);
            Editing reopenedSource({reinterpret_cast<char const*>(sourceBytes.data()), sourceBytes.size()});
            Editing reopenedTarget({reinterpret_cast<char const*>(targetBytes.data()), targetBytes.size()});
            EXPECT_TRUE(reopenedSource.Editor().SelectAt(sourceText, 0, Measure).Empty());
            EXPECT_FALSE(reopenedTarget.Editor().SelectAt({ textAt.x + 1, textAt.y + 1 }, 0, Measure).Empty());
            // A second drag on the destination, then undo it before undoing the transfer.
            auto placement = to.Capture(moved.selection);
            to.Transform(moved.selection, Matrix::Translation(5, 7));
            to.Restore(placement);
            auto targetRedo = to.Apply(moved.targetUndo);
            auto sourceRedo = from.Apply(moved.sourceUndo);
            ExpectSame(sourceBefore, source.Snapshot());
            ExpectSame(targetBefore, target.Snapshot());
            from.Apply(sourceRedo);
            to.Apply(targetRedo);
            ExpectSame(sourceAfter, source.Snapshot());
            ExpectSame(targetAfter, target.Snapshot());
        }
    }

    TEST(PageEditor, TransferToSamePageOrEmptySelectionChangesNothing)
    {
        Editing source, target;
        auto from = source.Editor(), to = target.Editor();
        auto before = source.Snapshot(), otherBefore = target.Snapshot();
        Selection selected{{ source.fileStrokes[0] }, { source.page->Texts()[0] }};
        EXPECT_TRUE(from.Transfer(selected, from, Matrix::Translation(0, 210), Measure).selection.Empty());
        EXPECT_TRUE(from.Transfer({}, to, Matrix::Translation(0, 210), Measure).selection.Empty());
        ExpectSame(before, source.Snapshot());
        ExpectSame(otherBefore, target.Snapshot());
    }

    TEST(PageEditor, ExactEraserCutsAndUndoGivesBackTheFile)
    {
        Editing e;
        auto original = e.Snapshot();
        EraseDrag drag;
        auto editor = e.Editor();
        Rect changed = editor.Erase({ { 20, 10 } }, 3, false, drag);
        EXPECT_GT(changed.width, 0);
        ASSERT_EQ(1u, drag.removed.size());
        ASSERT_EQ(2u, drag.added.size());
        // the same drag cuts one of its pieces again: still one undo step, the piece never was in the file
        editor.Erase({ { 0, 10 } }, 3, false, drag);
        EXPECT_EQ(1u, drag.removed.size());
        EXPECT_EQ(2u, drag.added.size());

        auto strokes = e.Strokes();
        ASSERT_EQ(4u, strokes.size()); // the untouched ones in place, the pieces at the end of the layer
        EXPECT_EQ(L"0 150 40 150", strokes[0]->Value());
        EXPECT_EQ(L"dash", strokes[1]->AttributeOr(L"style", L""));
        EXPECT_EQ(L"24 10 30 10 40 10", strokes[2]->Value());
        EXPECT_EQ(L"2 2 2.5", strokes[2]->AttributeOr(L"width", L""));
        EXPECT_EQ(L"x", strokes[2]->AttributeOr(L"extra", L""));
        EXPECT_EQ(L"3.5 10 10 10 16.25 10", strokes[3]->Value());
        auto erased = e.Snapshot();

        auto redo = editor.Apply(drag.Undo());
        ExpectSame(original, e.Snapshot());
        editor.Apply(redo);
        ExpectSame(erased, e.Snapshot());
    }

    TEST(PageEditor, WholeStrokeEraserRemovesWhatItTouches)
    {
        Editing e;
        auto original = e.Snapshot();
        EraseDrag drag;
        auto editor = e.Editor();
        editor.Erase({ { 20, 151 } }, 1, true, drag);
        EXPECT_EQ(1u, drag.removed.size());
        EXPECT_TRUE(drag.added.empty());
        EXPECT_EQ(2u, e.Strokes().size());
        editor.Erase({ { 20, 190 } }, 4, true, drag); // a dashed stroke is not ink: never erased
        EXPECT_EQ(2u, e.Strokes().size());
        editor.Apply(drag.Undo());
        ExpectSame(original, e.Snapshot());
    }

    TEST(PageEditor, LassoMoveScaleAndUndo)
    {
        Editing e;
        auto original = e.Snapshot();
        auto editor = e.Editor();
        auto selection = editor.Select({ { -5, 0 }, { 130, 0 }, { 130, 120 }, { -5, 120 } }, Measure);
        EXPECT_EQ(1u, selection.strokes.size()); // the first stroke; the one at y = 150 is outside
        EXPECT_EQ(2u, selection.items.size());   // the picture and the text
        Rect bounds = editor.BoundsOf(selection, Measure);
        EXPECT_NEAR(-2.25, bounds.x, 1e-9);      // the stroke's widest width / 2 + 1
        EXPECT_NEAR(120, bounds.Right(), 1e-9);  // the picture

        auto before = editor.Capture(selection);
        editor.Transform(selection, Matrix::Translation(10, 5));
        auto moved = e.Snapshot();
        auto layer = moved->Element(L"layer");
        EXPECT_EQ(L"10 15 20 15 30 15 40 15 50 15", layer->Elements()[0]->Value());
        EXPECT_EQ(L"x", layer->Elements()[0]->AttributeOr(L"extra", L""));
        EXPECT_EQ((Rect{ 110, 105, 20, 10 }), XoppImage::GetBounds(*layer->Elements()[1]));
        EXPECT_EQ((Point{ 60, 55 }), XoppText::Read(*layer->Elements()[2]).transform.Translation());

        auto redo = editor.Restore(before);
        ExpectSame(original, e.Snapshot());
        editor.Restore(redo);
        ExpectSame(moved, e.Snapshot());

        // scaled: points scale, widths stay, the text's size scales
        editor.Restore(before);
        editor.Transform(selection, Matrix::Scale(2, { 0, 0 }));
        auto scaled = e.Snapshot()->Element(L"layer");
        EXPECT_EQ(L"0 20 20 20 40 20 60 20 80 20", scaled->Elements()[0]->Value());
        EXPECT_EQ(L"2 1 1.5 2 2.5", scaled->Elements()[0]->AttributeOr(L"width", L""));
        EXPECT_EQ(20, XoppText::Read(*scaled->Elements()[2]).size);
        editor.Restore(before);
        ExpectSame(original, e.Snapshot());
    }

    TEST(PageEditor, ATapSelectsTheTopmostThing)
    {
        Editing e;
        auto editor = e.Editor();
        auto text = editor.SelectAt({ 55, 55 }, 2, Measure);
        ASSERT_EQ(1u, text.items.size());
        EXPECT_EQ(L"text", text.items[0]->Name());
        auto stroke = editor.SelectAt({ 20, 151 }, 2, Measure);
        EXPECT_EQ((std::vector<StrokeId>{ e.fileStrokes[1] }), stroke.strokes);
        auto image = editor.SelectAt({ 110, 105 }, 2, Measure);
        ASSERT_EQ(1u, image.items.size());
        EXPECT_EQ(L"image", image.items[0]->Name());
        EXPECT_TRUE(editor.SelectAt({ 180, 20 }, 2, Measure).Empty());
    }

    TEST(PageEditor, DragPictureFromHitPointAndUndo)
    {
        Editing e;
        auto original = e.Snapshot();
        auto editor = e.Editor();
        auto image = editor.SelectAt({ 110, 105 }, 6, Measure);
        ASSERT_TRUE(image.strokes.empty());
        ASSERT_EQ(1u, image.items.size());
        ASSERT_EQ(L"image", image.items[0]->Name());
        auto before = editor.Capture(image);
        SelectionFrame frame{ editor.BoundsOf(image, Measure), 6, 14 };
        // A newly grabbed picture moves even near a corner; later its frame's corners scale it.
        editor.Transform(image, frame.Drag(Handle::Move, { 110, 105 }, { 80, 145 }));
        EXPECT_EQ((Rect{ 70, 140, 20, 10 }), XoppImage::GetBounds(*image.items[0]));
        EXPECT_EQ(L"AAAA", image.items[0]->Value());
        auto moved = e.Snapshot();
        auto redo = editor.Restore(before);
        ExpectSame(original, e.Snapshot());
        editor.Restore(redo);
        ExpectSame(moved, e.Snapshot());
    }

    TEST(PageEditor, SnappedPictureMoveSavesAndUndoesExactly)
    {
        Editing e;
        auto editor = e.Editor();
        auto original = e.Snapshot();
        auto image = editor.SelectAt({ 110, 105 }, 6, Measure);
        auto before = editor.Capture(image);
        SelectionFrame frame{ editor.BoundsOf(image, Measure), 6, 14 };
        editor.Transform(image, frame.DragOnPage(Handle::Move, { 110, 105 }, { 13, 194 }, { 200, 200 }, 8));
        EXPECT_EQ((Rect{ 0, 190, 20, 10 }), XoppImage::GetBounds(*image.items[0]));
        EXPECT_EQ(L"AAAA", image.items[0]->Value());
        auto moved = e.Snapshot();
        auto redo = editor.Restore(before);
        ExpectSame(original, e.Snapshot());
        editor.Restore(redo);
        ExpectSame(moved, e.Snapshot());
        auto bytes = io::SerializeXml(*moved);
        Editing reopened(std::string_view(reinterpret_cast<char const*>(bytes.data()), bytes.size()));
        ExpectSame(moved, reopened.Snapshot());
    }

    TEST(PageEditor, ShrinkPageWidePictureAndUndoRedo)
    {
        Editing e(R"(<page width="200" height="200"><background type="solid" color="#ffffffff" style="plain"/>
<layer><image left="0" top="30" right="200" bottom="150">AAAA</image></layer></page>)");
        auto editor = e.Editor();
        auto original = e.Snapshot();
        auto image = editor.SelectAt({ 100, 100 }, 6, Measure);
        ASSERT_EQ(1u, image.items.size());
        auto before = editor.Capture(image);
        SelectionFrame frame{ editor.BoundsOf(image, Measure), 6, 14 };
        Point from{ 206, 156 };
        ASSERT_EQ(Handle::BottomRight, frame.At(from));
        editor.Transform(image, frame.Drag(frame.At(from), from, { 100, 90 }));
        EXPECT_EQ((Rect{ -3, 27, 100, 60 }), XoppImage::GetBounds(*image.items[0]));
        EXPECT_EQ(L"AAAA", image.items[0]->Value());
        auto shrunk = e.Snapshot();
        auto redo = editor.Restore(before);
        ExpectSame(original, e.Snapshot());
        editor.Restore(redo);
        ExpectSame(shrunk, e.Snapshot());
        // The serialized picture keeps its new dimensions when reopened.
        auto bytes = io::SerializeXml(*shrunk);
        Editing reopened(std::string_view(reinterpret_cast<char const*>(bytes.data()), bytes.size()));
        ExpectSame(shrunk, reopened.Snapshot());
    }

    TEST(PageEditor, DeleteAndUndoPutEverythingBackInPlace)
    {
        Editing e;
        auto original = e.Snapshot();
        auto editor = e.Editor();
        auto selection = editor.Select({ { -5, 0 }, { 130, 0 }, { 130, 160 }, { -5, 160 } }, Measure);
        EXPECT_EQ(2u, selection.strokes.size());
        auto undo = editor.Remove(selection);
        auto removed = e.Snapshot();
        auto children = removed->Element(L"layer")->Elements();
        ASSERT_EQ(1u, children.size()); // only the dashed stroke is left
        auto redo = editor.Apply(undo);
        ExpectSame(original, e.Snapshot());
        editor.Apply(redo);
        ExpectSame(removed, e.Snapshot());
    }

    TEST(PageEditor, CopyAndPasteAcrossPages)
    {
        Editing source;
        Editing target(R"(<page width="200" height="200"><background type="solid" color="#ffffffff" style="graph"/><layer/></page>)");
        auto empty = target.Snapshot();
        auto from = source.Editor();
        auto selection = from.Select({ { -5, 0 }, { 130, 0 }, { 130, 160 }, { -5, 160 } }, Measure);
        auto clip = from.Copy(selection, Measure);
        // through the clipboard's text form
        auto bytes = io::SerializeXml(*clip);
        auto read = io::ParseXml(bytes);
        Size size = XoppClip::GetSize(*read);
        EXPECT_NEAR(122.25, size.width, 1e-9);

        auto to = target.Editor();
        auto [pasted, undo] = to.Paste(*read, Matrix::Translation(20, 30));
        EXPECT_EQ(2u, pasted.strokes.size());
        EXPECT_EQ(2u, pasted.items.size());
        auto layer = target.Snapshot()->Element(L"layer");
        auto children = layer->Elements();
        ASSERT_EQ(4u, children.size());
        EXPECT_EQ(L"image", children[0]->Name());
        EXPECT_EQ(L"text", children[1]->Name());
        EXPECT_EQ(L"22.25 32.25 32.25 32.25 42.25 32.25 52.25 32.25 62.25 32.25", children[2]->Value()); // to the clip's corner, then (20, 30)
        EXPECT_EQ(L"x", children[2]->AttributeOr(L"extra", L""));
        EXPECT_EQ(L"2 1 1.5 2 2.5", children[2]->AttributeOr(L"width", L""));
        // the pasted selection moves like any other
        to.Transform(pasted, Matrix::Translation(1, 0));
        EXPECT_EQ(L"23.25 32.25 33.25 32.25 43.25 32.25 53.25 32.25 63.25 32.25", target.Strokes()[0]->Value());
        to.Apply(undo);
        ExpectSame(empty, target.Snapshot());
    }

    TEST(PageEditor, NewStrokesMoveWithTheirTransform)
    {
        Editing e(R"(<page width="200" height="200"><background type="solid" color="#ffffffff" style="plain"/><layer/></page>)");
        StrokeInk drawn;
        drawn.samples = { { { 0, 0 }, 0.5f }, { { 10, 0 }, 0.5f } };
        drawn.look.size = 2;
        auto id = e.ink.AddNew(drawn);
        ASSERT_TRUE(id);
        auto editor = e.Editor();
        Selection s{ { *id }, {} };
        auto before = editor.Capture(s);
        editor.Transform(s, Matrix::Translation(5, 5));
        EXPECT_EQ(L"5 5 15 5", e.Strokes()[0]->Value());
        EXPECT_EQ((Point{ 15, 5 }), e.ink.Get(*id).shape.points[1]);
        editor.Restore(before);
        EXPECT_EQ(L"0 0 10 0", e.Strokes()[0]->Value());
    }

    TEST(PageEditor, ARecognizedShapeReplacesTheStrokeAndUndoBringsItBack)
    {
        Editing e;
        StrokeInk drawn;
        drawn.samples = { { { 0, 60 }, 0.4f }, { { 20, 61 }, 0.6f }, { { 40, 60 }, 0.7f } };
        drawn.look.size = 2;
        drawn.look.ignorePressure = false;
        auto id = e.ink.AddNew(drawn);
        ASSERT_TRUE(id);
        auto order = e.ink.Order();
        StrokeInk line;
        line.samples = { { { 0, 60 }, 0.5f }, { { 40, 60 }, 0.5f } };
        line.look.size = 2;
        auto editor = e.Editor();
        auto undo = editor.ReplaceStroke(*id, line);
        ASSERT_TRUE(undo);
        EXPECT_FALSE(e.ink.Contains(*id));
        EXPECT_EQ(order.size(), e.ink.Order().size());
        EXPECT_EQ(L"0 60 40 60", e.Strokes().back()->Value()); // written on top, without pressure
        EXPECT_EQ(std::wstring::npos, e.Strokes().back()->AttributeOr(L"width", L"").find(L' ')); // one width
        // one step back: the stroke as drawn, in its place; and forward again
        auto redo = editor.Apply(*undo);
        EXPECT_EQ(order, e.ink.Order());
        EXPECT_EQ(drawn, e.ink.Get(*id).ink);
        editor.Apply(redo);
        EXPECT_FALSE(e.ink.Contains(*id));
        EXPECT_EQ(L"0 60 40 60", e.Strokes().back()->Value());
        // nothing to replace: nothing happens
        EXPECT_FALSE(editor.ReplaceStroke(*id, line));
        EXPECT_FALSE(editor.ReplaceStroke(e.ink.Order().back(), StrokeInk{}));
        EXPECT_EQ(L"0 60 40 60", e.Strokes().back()->Value());
    }

    TEST(PageEditor, AJoinedShapeReplacesSeveralStrokesAndOneUndoBringsThemBack)
    {
        Editing e;
        auto line = [](Point a, Point b)
        {
            StrokeInk ink;
            ink.samples = { { a, 0.5f }, { b, 0.5f } };
            ink.look.size = 2;
            ink.look.ignorePressure = true;
            return ink;
        };
        auto top = e.ink.AddNew(line({ 20, 20 }, { 120, 20 }));
        auto right = e.ink.AddNew(line({ 120, 20 }, { 120, 80 }));
        auto other = e.ink.AddNew(line({ 0, 120 }, { 50, 120 })); // drawn in between: stays where it is
        auto bottom = e.ink.AddNew(line({ 120, 80 }, { 20, 80 }));
        StrokeInk drawn;
        drawn.samples = { { { 20, 81 }, 0.4f }, { { 21, 50 }, 0.6f }, { { 20, 21 }, 0.7f } };
        drawn.look.size = 2;
        drawn.look.ignorePressure = false;
        auto left = e.ink.AddNew(drawn);
        ASSERT_TRUE(top && right && other && bottom && left);
        auto order = e.ink.Order();
        auto before = e.Snapshot();

        StrokeInk box;
        for (Point p : std::vector<Point>{ { 20, 20 }, { 120, 20 }, { 120, 80 }, { 20, 80 }, { 20, 20 } }) box.samples.push_back({ p, 0.5f });
        box.look.size = 2;
        box.look.ignorePressure = true;
        auto editor = e.Editor();
        // a stroke of the file joins too: its element comes back exactly
        auto undo = editor.ReplaceStrokes({ e.fileStrokes[0], *top, *right, *bottom, *left }, box);
        ASSERT_TRUE(undo);
        for (StrokeId id : { e.fileStrokes[0], *top, *right, *bottom, *left }) EXPECT_FALSE(e.ink.Contains(id));
        EXPECT_TRUE(e.ink.Contains(*other));
        EXPECT_EQ(order.size() - 4, e.ink.Order().size());
        EXPECT_EQ(L"20 20 120 20 120 80 20 80 20 20", e.Strokes().back()->Value());
        auto after = e.Snapshot();

        // one step back: every stroke as it was, each in its place; forward again: the shape
        auto redo = editor.Apply(*undo);
        EXPECT_EQ(order, e.ink.Order());
        EXPECT_EQ(drawn, e.ink.Get(*left).ink);
        ExpectSame(before, e.Snapshot());
        auto again = editor.Apply(redo);
        ExpectSame(after, e.Snapshot());
        editor.Apply(again);
        ExpectSame(before, e.Snapshot());

        // a missing or twice named stroke, or a shape that draws nothing: nothing happens
        EXPECT_FALSE(editor.ReplaceStrokes({ *top, 9999 }, box));
        EXPECT_FALSE(editor.ReplaceStrokes({ *top, *right, *top }, box));
        EXPECT_FALSE(editor.ReplaceStrokes({ *top }, StrokeInk{}));
        EXPECT_FALSE(editor.ReplaceStrokes({}, box));
        EXPECT_EQ(order, e.ink.Order());
        ExpectSame(before, e.Snapshot());
    }

    TEST(PageEditor, TextsAreAddedEditedAndRemoved)
    {
        Editing e(R"(<page width="200" height="200"><background type="solid" color="#ffffffff" style="plain"/><layer/></page>)");
        auto empty = e.Snapshot();
        auto editor = e.Editor();
        auto text = XoppText::Create({ L"Zeile 1\nZeile 2", L"Times New Roman", 14, { 0xFF, 0x33, 0x33, 0xCC }, { 20, 30 } });
        auto undoAdd = editor.AddItem(text);
        auto added = e.Snapshot();
        auto written = added->Element(L"layer")->Element(L"text");
        ASSERT_TRUE(written);
        EXPECT_EQ(L"Serif", written->AttributeOr(L"font", L""));
        EXPECT_EQ(L"14", written->AttributeOr(L"size", L""));
        EXPECT_EQ(L"#3333ccff", written->AttributeOr(L"color", L""));
        EXPECT_EQ(L"Zeile 1\nZeile 2", written->Value());

        Selection s{ {}, { text } };
        auto before = editor.Capture(s);
        auto edit = XoppText::Read(*text).ToEdit();
        edit.content = L"Neu";
        edit.size = 20;
        XoppText::Apply(*text, edit);
        EXPECT_EQ(L"Neu", e.Snapshot()->Element(L"layer")->Element(L"text")->Value());
        editor.Restore(before);
        ExpectSame(added, e.Snapshot());
        editor.Apply(undoAdd);
        ExpectSame(empty, e.Snapshot());
    }

    TEST(PageEditor, AnEditedExampleNotebookSavesAndUndoesLosslessly)
    {
        auto doc = io::DocumentFile::Load(std::filesystem::path(XOURNAL_EXAMPLES_DIR) / L"Schaltungen.xopp");
        std::vector<std::unique_ptr<InkStore>> stores;
        std::vector<XmlElementPtr> original;
        for (auto const& page : doc->Pages())
        {
            original.push_back(Normalized(*page->Snapshot()));
            auto store = std::make_unique<InkStore>();
            std::vector<std::pair<StrokeId, XmlElementPtr>> attached;
            for (auto& r : page->Ink().ReadStrokes()) attached.push_back({ store->AddFromElement(std::move(r.ink), *r.element), r.element });
            page->Ink().Attach(*store, attached);
            stores.push_back(std::move(store));
        }
        size_t edit = 2; // the page with the most ink (954 strokes)
        XoppPage& page = *doc->Pages()[edit];
        PageEditor editor(page, *stores[edit]);

        // erase across the page, move what is in the upper half, paste a copy of it, add a text
        EraseDrag drag;
        for (double y : { 300.0, 400.0, 500.0 })
        {
            for (double x = 20; x < page.Width() - 20; x += 2) editor.Erase({ { x, y } }, 4, false, drag);
        }
        ASSERT_FALSE(drag.removed.empty());
        auto erased = drag.Undo();
        auto selection = editor.Select({ { 0, 0 }, { page.Width(), 0 }, { page.Width(), 280 }, { 0, 280 } }, Measure);
        ASSERT_FALSE(selection.Empty());
        auto moved = editor.Capture(selection);
        editor.Transform(selection, Matrix::Scale(0.5, { 0, 0 }) * Matrix::Translation(30, 20));
        auto clip = editor.Copy(selection, Measure);
        auto [pasted, unpaste] = editor.Paste(*clip, Matrix::Translation(300, 500));
        auto untext = editor.AddItem(XoppText::Create({ L"Notiz", L"Arial", 12, Colors::Black, { 40, 700 } }));
        auto edited = Normalized(*page.Snapshot());

        // saved and opened again: the edited page as it was written, the other pages exactly as they were
        TempFolder temp;
        auto file = temp / L"Bearbeitet.xopp";
        io::DocumentFile::Write(*TakeSnapshot(*doc, file), file);
        auto reloaded = io::DocumentFile::Load(file);
        ASSERT_EQ(doc->Pages().size(), reloaded->Pages().size());
        auto layersOf = [](XmlElement const& p) { return p.Elements(L"layer"); };
        auto expectSameLayers = [&](XmlElement const& a, XmlElement const& b)
        {
            auto la = layersOf(a), lb = layersOf(b);
            ASSERT_EQ(la.size(), lb.size());
            for (size_t i = 0; i < la.size(); ++i) ExpectSame(la[i], lb[i]);
        };
        for (size_t i = 0; i < doc->Pages().size(); ++i)
        {
            expectSameLayers(i == edit ? *edited : *original[i], *Normalized(*reloaded->Pages()[i]->Snapshot()));
        }

        // every edit undone, in reverse: the page is the file's again
        editor.Apply(untext);
        editor.Apply(unpaste);
        editor.Restore(moved);
        editor.Apply(erased);
        ExpectSame(original[edit], Normalized(*page.Snapshot()));
        for (auto const& p : doc->Pages()) p->Ink().Detach();
    }

    TEST(PageEditor, RecolorKeepsEachStrokesIdElementAndPlaceAndUndoesInOneStep)
    {
        Editing e(R"(<page width="200" height="200"><background type="solid" color="#ffffffff" style="plain"/>
<layer>
<stroke tool="pen" color="#ff0000ff" width="2 1 1.5 2 2.5" extra="x">0 10 10 10 20 10 30 10 40 10</stroke>
<stroke tool="highlighter" color="#ffff007f" width="8">0 30 40 30</stroke>
<stroke tool="pen" color="#000000ff" width="1.41">0 150 40 150</stroke>
<stroke tool="pen" color="#00ff00ff" width="1.41">100 150 140 150</stroke>
</layer></page>)");
        auto original = e.Snapshot();
        auto editor = e.Editor();
        // the first three strokes (the last is outside), recolored blue
        auto selection = editor.Select({ { -5, 0 }, { 60, 0 }, { 60, 160 }, { -5, 160 } }, Measure);
        ASSERT_EQ(3u, selection.strokes.size());
        auto undo = editor.Recolor(selection, { 0xFF, 0x33, 0x33, 0xCC });
        ASSERT_TRUE(undo.has_value());
        auto strokes = e.Strokes();
        ASSERT_EQ(4u, strokes.size());
        // in their places, widths and unknown attributes kept; the highlighter keeps its transparency
        EXPECT_EQ(L"#3333ccff", strokes[0]->AttributeOr(L"color", L""));
        EXPECT_EQ(L"2 1 1.5 2 2.5", strokes[0]->AttributeOr(L"width", L""));
        EXPECT_EQ(L"x", strokes[0]->AttributeOr(L"extra", L""));
        EXPECT_EQ(L"#3333cc7f", strokes[1]->AttributeOr(L"color", L""));
        EXPECT_EQ(L"#3333ccff", strokes[2]->AttributeOr(L"color", L""));
        EXPECT_EQ(L"#00ff00ff", strokes[3]->AttributeOr(L"color", L""));
        auto recolored = e.Snapshot();
        // the selection stays the same strokes: recoloring again to the same color changes nothing
        EXPECT_FALSE(editor.Recolor(selection, { 0xFF, 0x33, 0x33, 0xCC }).has_value());

        auto redo = editor.Restore(*undo);
        ExpectSame(original, e.Snapshot());
        editor.Restore(redo);
        ExpectSame(recolored, e.Snapshot());
    }

    TEST(PageEditor, RecolorKeepsATranslucentPensAlphaAndItsUndoRemovesAColorTheFileNeverHad)
    {
        Editing e(R"(<page width="200" height="200"><background type="solid" color="#ffffffff" style="plain"/>
<layer>
<stroke tool="pen" color="#ff000080" width="2">0 10 40 10</stroke>
<stroke tool="pen" width="2">0 50 40 50</stroke>
</layer></page>)");
        auto original = e.Snapshot();
        auto editor = e.Editor();
        auto selection = editor.Select({ { -5, 0 }, { 60, 0 }, { 60, 60 }, { -5, 60 } }, Measure);
        ASSERT_EQ(2u, selection.strokes.size());
        auto undo = editor.Recolor(selection, { 0xFF, 0x33, 0x33, 0xCC });
        ASSERT_TRUE(undo.has_value());
        auto strokes = e.Strokes();
        EXPECT_EQ(L"#3333cc80", strokes[0]->AttributeOr(L"color", L""));   // as the screen shows it, translucent
        EXPECT_EQ(L"#3333ccff", strokes[1]->AttributeOr(L"color", L""));
        editor.Restore(*undo);
        ExpectSame(original, e.Snapshot());
        EXPECT_EQ(nullptr, e.Strokes()[1]->Attribute(L"color"));
    }
    TEST(PageEditor, FilledAreaUndoRedoKeepsOriginalContour)
    {
        Editing e;
        auto before = e.Snapshot();
        auto drawnBefore = e.page->DrawnStrokes().size();
        auto filled = Strokes::Filled({{10, 10}, {80, 10}, {80, 80}}, Colors::Black);
        auto undo = e.Editor().AddItem(filled);
        auto after = e.Snapshot();
        EXPECT_EQ(e.Strokes().size(), 4u);
        EXPECT_EQ(e.page->DrawnStrokes().size(), drawnBefore + 1);
        auto redo = e.Editor().Apply(undo);
        ExpectSame(before, e.Snapshot());
        EXPECT_EQ(e.page->DrawnStrokes().size(), drawnBefore);
        e.Editor().Apply(redo);
        ExpectSame(after, e.Snapshot());
    }

}
