#include "TestSupport.h"
#include "xournal/model/ColorPalette.h"
#include "xournal/model/Snapshot.h"
#include "xournal/model/XoppDocument.h"
#include "xournal/io/DocumentFile.h"
#include "xournal/io/XmlText.h"
#include <gtest/gtest.h>

namespace xournal::tests
{
    TEST(ColorPalette, SnapshotRoundTripKeepsColorsOrderAndUnicodeName)
    {
        auto doc = XoppDocument::CreateNew();
        ColorPalette p{L"local-id", L"Übung & Farben", {Colors::Black, {255, 12, 34, 56}, Colors::White}};
        EXPECT_TRUE(WriteColorPalette(doc->Root(), p));
        EXPECT_FALSE(WriteColorPalette(doc->Root(), p));
        TempFolder temp;
        auto file = temp / L"palette.xopp";
        io::DocumentFile::Save(*doc, file);
        auto loaded = io::DocumentFile::Load(file);
        ASSERT_TRUE(ReadColorPalette(loaded->Root()));
        EXPECT_EQ(p, *ReadColorPalette(loaded->Root()));
        EXPECT_EQ(1u, loaded->Pages().size());
        // Metadata changes never change page data, unknown attributes, or unrelated root content.
        auto before = TakeSnapshot(*loaded, file);
        EXPECT_TRUE(WriteColorPalette(loaded->Root(), std::nullopt));
        EXPECT_FALSE(ReadColorPalette(loaded->Root()));
        EXPECT_FALSE(WriteColorPalette(loaded->Root(), std::nullopt));
        auto after = TakeSnapshot(*loaded, file);
        EXPECT_TRUE(before->Element(L"page")->DeepEquals(*after->Element(L"page")));
    }

    TEST(ColorPalette, RejectsInvalidMetadataWithoutTouchingIt)
    {
        for (auto colors : {"", "#12345g", "#12345678", "red", "#123456 invalid"})
        {
            auto root = Xml(std::string("<xournal studio-palette-id='a' studio-palette-name='Name' studio-palette-colors='") + colors + "' vendor='keep'/>");
            auto before = root->Clone();
            EXPECT_FALSE(ReadColorPalette(*root));
            EXPECT_TRUE(root->DeepEquals(*before));
        }
        auto root = Xml("<xournal studio-palette-id='a' studio-palette-name=' ' studio-palette-colors='#123456'/>");
        EXPECT_FALSE(ReadColorPalette(*root));
        root->SetAttribute(L"studio-palette-name", L"Name");
        root->SetAttribute(L"studio-palette-colors", L"#aBcDeF\t#000000\n#ffffff");
        ASSERT_TRUE(ReadColorPalette(*root));
        EXPECT_EQ((Color{255, 0xab, 0xcd, 0xef}), ReadColorPalette(*root)->colors[0]);
        root->SetAttribute(L"vendor", L"keep");
        WriteColorPalette(*root, std::nullopt);
        EXPECT_EQ(L"keep", root->AttributeOr(L"vendor", L""));
    }

    TEST(ColorPalette, OldDocumentsStayUnchangedAndMoreThanSixColorsSurvive)
    {
        auto root = Xml("<xournal creator='other'><title>Keep</title><!-- extension --></xournal>");
        auto before = root->Clone();
        EXPECT_FALSE(ReadColorPalette(*root));
        EXPECT_FALSE(WriteColorPalette(*root, std::nullopt));
        EXPECT_TRUE(root->DeepEquals(*before));
        ColorPalette p{L"id", L"Many", {}};
        for (int i = 0; i < 40; ++i) p.colors.push_back({255, (uint8_t)i, 20, 30});
        WriteColorPalette(*root, p);
        auto loaded = io::ParseXml(io::SerializeXml(*root));
        ASSERT_TRUE(ReadColorPalette(*loaded));
        EXPECT_EQ(p, *ReadColorPalette(*loaded));
        EXPECT_EQ(L"Keep", loaded->Element(L"title")->Value());
    }
}
