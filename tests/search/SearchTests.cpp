// Full-text search: matching, what a page gives the index, the index's caching and its stored form.

#include "TestSupport.h"

#include "xournal/io/DocumentFile.h"
#include "xournal/search/PageText.h"
#include "xournal/search/SearchIndex.h"
#include "xournal/search/TextMatch.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    using namespace xournal::search;

    TEST(TextMatch, CaseDiacriticsAndSharpSAreIgnoredAndWhitespaceRunsAreOneSpace)
    {
        EXPECT_TRUE(FindFirst(L"Die INDUKTIVITÄT einer Spule", L"induktivität"));
        EXPECT_TRUE(FindFirst(L"Übung", L"ubung"));
        EXPECT_TRUE(FindFirst(L"Straße", L"STRASSE"));
        EXPECT_TRUE(FindFirst(L"Ohmsches\n  Gesetz", L"ohmsches gesetz"));
        EXPECT_FALSE(FindFirst(L"Kondensator", L"Spule"));
        EXPECT_FALSE(FindFirst(L"Text", L"   "));
        auto m = FindFirst(L"a  Straße b", L"strasse");
        ASSERT_TRUE(m);
        EXPECT_EQ(3u, m->begin);
        EXPECT_EQ(9u, m->end); // the ß is one character of the original
    }

    TEST(TextMatch, TheContextCutsAtWordsAndMarksWhereTheTextGoesOn)
    {
        std::wstring text = L"Am Anfang steht viel Text, dann kommt das Wort Kirchhoff und danach noch einiges mehr an Text.";
        auto m = FindFirst(text, L"kirchhoff");
        ASSERT_TRUE(m);
        auto context = ContextOf(text, *m, 20);
        EXPECT_NE(std::wstring::npos, context.find(L"Kirchhoff"));
        EXPECT_EQ(L"…", context.substr(0, 1));
        EXPECT_EQ(L"…", context.substr(context.size() - 1));
        EXPECT_EQ(std::wstring::npos, context.find(L"  "));
        EXPECT_EQ(L"kurz", ContextOf(L"kurz", { 0, 4 }));
    }

    namespace
    {
        constexpr std::string_view Note = R"(<?xml version="1.0" standalone="no"?>
<xournal creator="t" fileversion="4">
<page width="500" height="700"><background type="solid" color="#ffffffff" style="lined"/><layer>
<stroke tool="pen" color="#000000ff" width="1.4">10 10 20 20 30 10</stroke>
<stroke tool="highlighter" color="#ffff007f" width="8">10 50 100 50</stroke>
<text font="Sans" size="12" x="1" y="2" color="#000000ff">Maschenregel</text></layer></page>
<page width="500" height="700"><background type="solid" color="#ffffffff" style="lined"/><layer>
<stroke tool="highlighter" color="#ffff007f" width="8">10 50 100 50</stroke></layer></page>
</xournal>)";
    }

    TEST(PageText, TypedTextsAndAKeyOfTheWrittenStrokesOnly)
    {
        TempFolder temp;
        auto doc = io::DocumentFile::Load(WriteFile(temp / L"n.xopp", Note, false));
        EXPECT_EQ(L"Maschenregel", TypedText(*doc->Pages()[0]));
        auto key = InkKey(*doc->Pages()[0]);
        EXPECT_NE(0u, key);
        EXPECT_EQ(0u, InkKey(*doc->Pages()[1])); // a highlighter alone is nothing to recognise

        // the same strokes in another file give the same key; another stroke another one
        auto other = io::DocumentFile::Load(WriteFile(temp / L"m.xopp", Note, false));
        EXPECT_EQ(key, InkKey(*other->Pages()[0]));
        std::string changed(Note);
        changed.replace(changed.find("30 10"), 5, "31 10");
        auto edited = io::DocumentFile::Load(WriteFile(temp / L"e.xopp", changed, false));
        EXPECT_NE(key, InkKey(*edited->Pages()[0]));

        auto entry = IndexNote(*doc, { 1, 2 }, "pdf-key");
        ASSERT_EQ(2u, entry.pages.size());
        EXPECT_EQ("", entry.pdf); // the note has no PDF
        EXPECT_EQ(-1, entry.pages[0].pdfPage);
    }

    namespace
    {
        IndexedNote NoteWith(std::vector<IndexedPage> pages, std::string pdf = {}, FileStamp stamp = { 10, 20 })
        {
            return { stamp, std::move(pdf), std::move(pages) };
        }
    }

    TEST(SearchIndex, FindsTypedPdfAndHandwrittenTextPerPage)
    {
        SearchIndex index;
        index.Update("a.xopp", NoteWith({ { L"Knotenregel", 0, 0 }, { L"", 1, 77 } }, "skript"));
        index.Update("b.xopp", NoteWith({ { L"nichts", -1, 0 } }));
        index.StorePdfText("skript", { L"Kapitel 1: Ohmsches Gesetz", L"Kapitel 2: Kirchhoffsche Regeln" });
        index.StoreHandwriting(77, L"Notiz zur Knotenregel");

        auto hits = index.Find(L"knotenregel");
        ASSERT_EQ(2u, hits.size());
        EXPECT_EQ("a.xopp", hits[0].note);
        EXPECT_EQ(0, hits[0].page);
        EXPECT_EQ(Source::Text, hits[0].source);
        EXPECT_EQ(1, hits[1].page);
        EXPECT_EQ(Source::Handwriting, hits[1].source);
        EXPECT_EQ(L"Notiz zur Knotenregel", hits[1].context);

        hits = index.Find(L"kirchhoff");
        ASSERT_EQ(1u, hits.size());
        EXPECT_EQ(Source::Pdf, hits[0].source);
        EXPECT_EQ(1, hits[0].page); // the note's page that shows PDF page 2
        EXPECT_TRUE(index.Find(L"").empty());
        EXPECT_EQ(1u, index.Find(L"kapitel", 1).size()); // the limit
    }

    TEST(SearchIndex, ANoteIsReadAgainOnlyWhenItsFileChanged)
    {
        SearchIndex index;
        index.Update("a.xopp", NoteWith({ { L"x", -1, 0 } }, {}, { 10, 20 }));
        EXPECT_TRUE(index.IsCurrent("a.xopp", { 10, 20 }));
        EXPECT_FALSE(index.IsCurrent("a.xopp", { 10, 21 }));
        EXPECT_FALSE(index.IsCurrent("a.xopp", { 11, 20 }));
        EXPECT_FALSE(index.IsCurrent("b.xopp", { 10, 20 }));
    }

    TEST(SearchIndex, HandwritingIsRecognisedOncePerKeyAndKeptAcrossRenames)
    {
        SearchIndex index;
        index.Update("a.xopp", NoteWith({ { L"", -1, 5 }, { L"", -1, 6 }, { L"", -1, 0 } }));
        index.Update("b.xopp", NoteWith({ { L"", -1, 5 } })); // the same page in a copy
        auto tasks = index.InkToRecognize();
        ASSERT_EQ(2u, tasks.size());
        EXPECT_EQ(5u, tasks[0].ink);
        EXPECT_EQ(6u, tasks[1].ink);
        EXPECT_EQ(1u, index.InkToRecognize(1).size());
        index.StoreHandwriting(5, L"Spule");
        index.StoreHandwriting(6, L""); // nothing legible: done all the same
        EXPECT_EQ(0u, index.InkPending());

        // renamed: the new name's pages have the same keys - nothing to recognise again
        index.Remove("a.xopp");
        index.Update("c.xopp", NoteWith({ { L"", -1, 5 }, { L"", -1, 6 } }));
        EXPECT_EQ(0u, index.InkPending());
        EXPECT_EQ(2u, index.Find(L"spule").size());
    }

    TEST(SearchIndex, PdfTextIsExtractedOncePerPdfAndPruningKeepsOnlyWhatNotesUse)
    {
        SearchIndex index;
        index.Update("a.xopp", NoteWith({ { L"", 0, 9 } }, "p1"));
        index.Update("b.xopp", NoteWith({ { L"", 0, 0 } }, "p1"));
        index.Update("c.xopp", NoteWith({ { L"", 0, 0 } }, "p2"));
        EXPECT_EQ((std::vector<std::string>{ "p1", "p2" }), index.PdfsWithoutText());
        index.StorePdfText("p1", { L"eins" });
        EXPECT_EQ((std::vector<std::string>{ "p2" }), index.PdfsWithoutText());
        index.StoreHandwriting(9, L"neun");
        index.StorePdfText("p2", { L"zwei" });

        index.Keep({ "b.xopp" }); // a.xopp and c.xopp left the library
        index.Prune();
        EXPECT_EQ((std::vector<std::string>{ "b.xopp" }), index.Notes());
        EXPECT_TRUE(index.Find(L"zwei").empty());
        EXPECT_FALSE(index.HasHandwriting(9));
        EXPECT_EQ(1u, index.Find(L"eins").size());
    }

    TEST(SearchIndex, TheStoredIndexReadsBackAndADamagedOneIsBuiltAgain)
    {
        SearchIndex index;
        index.Update("ordner/ä.xopp", NoteWith({ { L"Größe", 2, 0 }, { L"", -1, 42 } }, "pdf", { 123, -5 }));
        index.StorePdfText("pdf", { L"", L"", L"Widerstand" });
        index.StoreHandwriting(42, L"Spannung");
        auto data = index.Serialize();
        auto back = SearchIndex::Deserialize(data);
        EXPECT_TRUE(back.IsCurrent("ordner/ä.xopp", { 123, -5 }));
        EXPECT_EQ(1u, back.Find(L"grosse").size());
        EXPECT_EQ(1u, back.Find(L"widerstand").size());
        EXPECT_EQ(1u, back.Find(L"spannung").size());
        EXPECT_EQ(data, back.Serialize());

        EXPECT_TRUE(SearchIndex::Deserialize(data.substr(0, data.size() - 3)).Notes().empty());
        EXPECT_TRUE(SearchIndex::Deserialize("XSSI garbage").Notes().empty());
        EXPECT_TRUE(SearchIndex::Deserialize("").Notes().empty());
        std::string other = data;
        other[4] = 9; // another version
        EXPECT_TRUE(SearchIndex::Deserialize(other).Notes().empty());
    }
}
