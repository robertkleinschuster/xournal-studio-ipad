// A shared copy of a note refers to copies of its PDF and pictures next to it.

#include "TestSupport.h"

#include "xournal/io/DocumentFile.h"
#include "xournal/model/PortableCopy.h"
#include "xournal/model/Snapshot.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    TEST(PortableCopy, ThePdfIsCopiedNextToTheNoteAndNamedPlainly)
    {
        TempFolder temp;
        std::filesystem::create_directories(temp / L"pdfs");
        std::filesystem::create_directories(temp / L"notes");
        auto pdf = temp / L"pdfs/skript.pdf";
        WriteFile(pdf, "%PDF-1.7", false);
        auto note = temp / L"notes/n.xopp";
        io::DocumentFile::Save(*XoppDocument::FromPdf(pdf, { { 500, 700 }, { 500, 700 } }), note);
        auto doc = io::DocumentFile::Load(note);
        EXPECT_EQ(L"../pdfs/skript.pdf", doc->Pages()[0]->Background().AttributeOr(L"filename", L""));

        auto out = temp / L"export";
        auto copies = MakePortable(*doc, out);
        ASSERT_EQ(1u, copies.size());
        EXPECT_EQ(pdf, copies[0].source);
        EXPECT_EQ(out / L"skript.pdf", copies[0].copy);
        auto snapshot = TakeSnapshot(*doc, out / L"n.xopp");
        auto background = snapshot->Elements(L"page")[0]->Element(L"background");
        EXPECT_EQ(L"skript.pdf", background->AttributeOr(L"filename", L""));
        EXPECT_EQ(L"absolute", background->AttributeOr(L"domain", L""));
    }

    TEST(PortableCopy, PictureBackgroundsGoAlongEachOnceAndNamesDoNotCollide)
    {
        TempFolder temp;
        std::filesystem::create_directories(temp / L"a");
        std::filesystem::create_directories(temp / L"b");
        WriteBytes(temp / L"a/bild.png", "png-a");
        WriteBytes(temp / L"b/bild.png", "png-b");
        auto note = WriteFile(temp / L"n.xopp", R"(<?xml version="1.0" standalone="no"?>
<xournal creator="t" fileversion="4">
<page width="100" height="100"><background type="pixmap" domain="absolute" filename="a/bild.png"/><layer/></page>
<page width="100" height="100"><background type="pixmap" domain="absolute" filename="b/bild.png"/><layer/></page>
<page width="100" height="100"><background type="pixmap" domain="absolute" filename="a/bild.png"/><layer/></page>
</xournal>)", false);
        auto doc = io::DocumentFile::Load(note);
        auto out = temp / L"export";
        auto copies = MakePortable(*doc, out);
        ASSERT_EQ(2u, copies.size());
        EXPECT_EQ(out / L"bild.png", copies[0].copy);
        EXPECT_EQ(out / L"bild (2).png", copies[1].copy);
        auto snapshot = TakeSnapshot(*doc, out / L"n.xopp");
        auto pages = snapshot->Elements(L"page");
        EXPECT_EQ(L"bild.png", pages[0]->Element(L"background")->AttributeOr(L"filename", L""));
        EXPECT_EQ(L"bild (2).png", pages[1]->Element(L"background")->AttributeOr(L"filename", L""));
        EXPECT_EQ(L"bild.png", pages[2]->Element(L"background")->AttributeOr(L"filename", L""));
    }

    TEST(PortableCopy, ANoteWithoutAttachmentsNeedsNothing)
    {
        TempFolder temp;
        auto doc = XoppDocument::CreateNew();
        EXPECT_TRUE(MakePortable(*doc, temp / L"export").empty());
    }
}
