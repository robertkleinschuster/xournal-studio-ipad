// The page navigator's edits on the model: new pages, insert, remove, move - and that a reordered document is written
// as upstream writes one (the first PDF page names the file, a clone names an earlier page).

#include "TestSupport.h"

#include "xournal/io/DocumentFile.h"
#include "xournal/model/PageEdits.h"
#include "xournal/model/Snapshot.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    namespace
    {
        std::unique_ptr<XoppDocument> Load(std::string_view xml)
        {
            TempFolder temp;
            auto file = WriteFile(temp / L"n.xopp", xml, false);
            return io::DocumentFile::Load(file);
        }

        constexpr std::string_view Mixed = R"(<?xml version="1.0" standalone="no"?>
<xournal creator="t" fileversion="4">
<page width="500" height="700"><background type="solid" color="#fffff0ff" style="lined" config="r=1"/><layer><text font="Sans" size="12" x="1" y="2" color="#000000ff">eins</text></layer></page>
<page width="600" height="800"><background type="solid" color="#ffffffff" style="dotted"/><layer/></page>
<page width="300" height="400"><background type="solid" color="#ffffffff" style="plain"/><layer/></page>
</xournal>)";
    }

    TEST(PageEdits, ABlankPageGetsTheLastRulingOfTheDocumentAndTheSizeOfItsModel)
    {
        auto doc = Load(Mixed);
        auto page = PageEdits::BlankPage(*doc, 1);
        EXPECT_EQ(600, page->Width());
        EXPECT_EQ(800, page->Height());
        EXPECT_EQ(BackgroundStyle::Plain, page->Style()); // the last solid page's
        EXPECT_FALSE(page->HasContent());

        auto pdfOnly = XoppDocument::FromPdf("/tmp/x.pdf", { { 100, 200 } });
        EXPECT_EQ(BackgroundStyle::Graph, PageEdits::BlankPage(*pdfOnly, 0)->Style()); // none: the new-note page
    }

    TEST(PageEdits, ARulingCopyHasThePagesBackgroundExactlyAndNothingOnIt)
    {
        auto doc = Load(Mixed);
        auto page = PageEdits::RulingCopy(*doc, 0);
        EXPECT_EQ(L"lined", page->Background().AttributeOr(L"style", L""));
        EXPECT_EQ(L"r=1", page->Background().AttributeOr(L"config", L""));
        EXPECT_EQ(L"#fffff0ff", page->Background().AttributeOr(L"color", L""));
        EXPECT_EQ(500, page->Width());
        EXPECT_TRUE(page->Texts().empty());
        EXPECT_EQ(1u, doc->Pages()[0]->Texts().size()); // the model page is untouched
    }

    TEST(PageEdits, ACopiedPdfRulingShowsTheSamePdfPageWithoutNamingTheFile)
    {
        auto doc = XoppDocument::FromPdf("/tmp/skript.pdf", { { 500, 700 }, { 500, 700 } });
        auto copy = PageEdits::RulingCopy(*doc, 1);
        EXPECT_TRUE(copy->IsPdf());
        EXPECT_EQ(1, copy->PdfPageIndex());
        EXPECT_EQ(nullptr, copy->Background().Attribute(L"filename"));
    }

    TEST(PageEdits, InsertRemoveAndMoveKeepThePagesThemselves)
    {
        auto doc = Load(Mixed);
        auto a = doc->Pages()[0], b = doc->Pages()[1], c = doc->Pages()[2];
        auto blank = PageEdits::BlankPage(*doc, 0);
        PageEdits::Insert(*doc, 1, blank);
        EXPECT_EQ((XoppDocument::PageList{ a, blank, b, c }), doc->Pages());
        PageEdits::Move(*doc, 0, 3);
        EXPECT_EQ((XoppDocument::PageList{ blank, b, c, a }), doc->Pages());
        PageEdits::Move(*doc, 3, 1);
        EXPECT_EQ((XoppDocument::PageList{ blank, a, b, c }), doc->Pages());
        auto removed = PageEdits::Remove(*doc, 1);
        EXPECT_EQ(a, removed);
        PageEdits::Insert(*doc, 1, removed); // undo
        EXPECT_EQ((XoppDocument::PageList{ blank, a, b, c }), doc->Pages());
        EXPECT_THROW(PageEdits::Insert(*doc, 5, blank), std::out_of_range);
        EXPECT_THROW(PageEdits::Move(*doc, 0, 4), std::out_of_range);
    }

    TEST(PageEdits, TheLastPageCannotBeRemoved)
    {
        auto doc = XoppDocument::CreateNew();
        EXPECT_THROW(PageEdits::Remove(*doc, 0), std::logic_error);
        EXPECT_EQ(1u, doc->Pages().size());
    }

    TEST(PageEdits, DeletingFirstMiddleOrFinalPageCanBeUndoneAndRedoneLosslessly)
    {
        for (int index = 0; index < 3; ++index)
        {
            SCOPED_TRACE(index);
            auto doc = Load(Mixed);
            auto original = TakeSnapshot(*doc, "/tmp/n.xopp");
            auto pages = doc->Pages();
            auto removed = PageEdits::Remove(*doc, index);
            ASSERT_EQ(2u, doc->Pages().size());
            EXPECT_EQ(pages[index], removed);
            for (size_t i = 0; i < doc->Pages().size(); ++i)
                EXPECT_EQ(pages[i < (size_t)index ? i : i + 1], doc->Pages()[i]);
            auto deleted = TakeSnapshot(*doc, "/tmp/n.xopp");

            PageEdits::Insert(*doc, index, removed); // undo
            EXPECT_TRUE(original->DeepEquals(*TakeSnapshot(*doc, "/tmp/n.xopp")));
            PageEdits::Remove(*doc, index); // redo
            EXPECT_TRUE(deleted->DeepEquals(*TakeSnapshot(*doc, "/tmp/n.xopp")));
        }
    }

    TEST(PageEdits, AfterAMoveTheFirstPdfPageInTheNewOrderNamesTheFile)
    {
        TempFolder temp;
        auto pdf = temp / L"skript.pdf";
        WriteFile(pdf, "%PDF-1.7", false);
        auto doc = XoppDocument::FromPdf(pdf, { { 500, 700 }, { 500, 700 }, { 500, 700 } });
        auto note = temp / L"skript.xopp";
        io::DocumentFile::Save(*doc, note);
        auto loaded = io::DocumentFile::Load(note);
        PageEdits::Move(*loaded, 2, 0);
        auto snapshot = TakeSnapshot(*loaded, note);
        auto pages = snapshot->Elements(L"page");
        ASSERT_EQ(3u, pages.size());
        auto first = pages[0]->Element(L"background");
        EXPECT_EQ(L"skript.pdf", first->AttributeOr(L"filename", L""));
        EXPECT_EQ(L"3", first->AttributeOr(L"pageno", L""));
        EXPECT_EQ(nullptr, pages[1]->Element(L"background")->Attribute(L"filename"));
        EXPECT_EQ(L"1", pages[1]->Element(L"background")->AttributeOr(L"pageno", L""));

        io::DocumentFile::Write(*snapshot, note); // and it reads back in the new order
        auto again = io::DocumentFile::Load(note);
        EXPECT_EQ(2, again->Pages()[0]->PdfPageIndex());
        EXPECT_EQ(pdf, *again->PdfPath());
    }
}
