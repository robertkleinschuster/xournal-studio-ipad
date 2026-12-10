// The iPad markup formats (ported from the Windows app's tests/import/ImportTests.cpp, the format part): PencilKit
// drawings (both variants), PaperKit, binary plists, Apple's markup archive - synthetic inputs, protobuf written with
// protozero. The PDF parts (import, export, round trip) are in MarkupPdfTests.cpp.
// The iPad import (port of XournalStudio.Tests/MarkupImportTests.cs): PencilKit drawings (both variants), Apple's
// markup archive (binary plist) and the import of a PDF built here the way iPadOS writes its markup. Synthetic inputs
// only: protobuf written with protozero, binary plists with the small writer below, PDFs with qpdf.

#include "TestSupport.h"

#include "../../core/import/src/BinaryPlist.h"
#include "../../core/import/src/BinaryPlistWriter.h"



#include "xournal/base/Base64.h"
#include "xournal/base/Error.h"
#include "xournal/base/Paths.h"
#include "xournal/base/Text.h"
#include "xournal/import/AppleMarkup.h"
#include "xournal/import/PencilKitDrawing.h"
#include "xournal/io/DocumentFile.h"
#include "xournal/io/Gzip.h"
#include "xournal/model/Snapshot.h"
#include "xournal/model/XoppFormat.h"
#include "xournal/model/XoppImage.h"

#include <protozero/pbf_reader.hpp>
#include <protozero/pbf_writer.hpp>

#include <gtest/gtest.h>

#include <bit>
#include <cstring>
#include <format>
#include <functional>
#include <map>
#include <memory>
#include <sstream>
#include <variant>

namespace xournal::tests
{
    namespace
    {
        using namespace xournal::import;

        // ------------------------------------------------------------------ protobuf builders (protozero)

        using Writer = std::function<void(protozero::pbf_writer&)>;

        std::string Message(Writer const& write)
        {
            std::string buffer;
            {
                protozero::pbf_writer w(buffer);
                write(w);
            }
            return buffer;
        }

        template <class T>
        void Append(std::string& s, T value)
        {
            char bytes[sizeof(T)];
            std::memcpy(bytes, &value, sizeof(T));
            s.append(bytes, sizeof(T));
        }

        std::string Ink(std::string const& id, float r, float g, float b, float a)
        {
            return Message([&](protozero::pbf_writer& o) {
                o.add_bytes(1, Message([&](protozero::pbf_writer& c) { c.add_float(1, r); c.add_float(2, g); c.add_float(3, b); c.add_float(4, a); }));
                o.add_bytes(2, id);
            });
        }

        // A path with location (bit 0) and width (bit 2) per point.
        std::string Path(std::vector<std::pair<float, float>> const& points, float width)
        {
            return Message([&](protozero::pbf_writer& o) {
                o.add_uint64(3, points.size());
                o.add_uint64(4, 0b101);
                o.add_uint64(5, 0xFFF & ~0b101ull);
                // The other channels, constant: time, aspect 1, edge, force 1, azimuth, altitude, opacity 1, radius,
                // threshold, elevation.
                std::string constants;
                Append(constants, 0.0f);
                for (std::uint16_t v : std::initializer_list<std::uint16_t>{ 1000, 0, 1000, 0, 0, 32768 }) Append(constants, v);
                Append(constants, 0.0f);
                Append(constants, std::uint16_t{ 0 });
                Append(constants, 0.0f);
                o.add_bytes(6, constants);
                std::string records;
                for (auto [x, y] : points)
                {
                    Append(records, x);
                    Append(records, y);
                    Append(records, width);
                }
                o.add_bytes(7, records);
            });
        }

        std::vector<std::uint8_t> Wrd(std::vector<std::string> const& inks, std::vector<std::string> const& strokes)
        {
            std::string body = Message([&](protozero::pbf_writer& o) {
                for (auto const& ink : inks) o.add_bytes(4, ink);
                for (auto const& stroke : strokes) o.add_bytes(5, stroke);
            });
            std::vector<std::uint8_t> data{ 'w', 'r', 'd', 0xf0, 1, 0 };
            data.insert(data.end(), body.begin(), body.end());
            return data;
        }

        std::string Square(std::vector<std::pair<float, float>> const& corners)
        {
            std::string s;
            for (auto [x, y] : corners)
            {
                Append(s, x);
                Append(s, y);
            }
            return s;
        }

        std::vector<std::pair<float, float>> const Line{ { 10.f, 10.f }, { 20.f, 10.f }, { 30.f, 10.f } };

        std::vector<std::uint8_t> SampleDrawing()
        {
            auto stroke = [](Writer const& w) { return Message(w); };
            return Wrd({ Ink("com.apple.ink.pen", 0, 0, 1, 1), Ink("com.apple.ink.marker", 1, 1, 0, 0.6f) },
                       {
                           // plain pen stroke
                           stroke([](protozero::pbf_writer& o) { o.add_uint64(4, 0); o.add_bytes(5, Path(Line, 2.5f)); }),
                           // moved marker stroke
                           stroke([](protozero::pbf_writer& o) {
                               o.add_uint64(4, 1);
                               o.add_bytes(5, Path(Line, 5));
                               o.add_bytes(7, Message([](protozero::pbf_writer& t) {
                                   t.add_float(1, 1); t.add_float(2, 0); t.add_float(3, 0); t.add_float(4, 1); t.add_float(5, 0); t.add_float(6, 100);
                               }));
                           }),
                           // partly erased: the range of its first point and a half
                           stroke([](protozero::pbf_writer& o) {
                               o.add_uint64(4, 0);
                               o.add_bytes(5, Path(Line, 2.5f));
                               o.add_bytes(11, Message([](protozero::pbf_writer& p) { p.add_float(12, 0); p.add_float(12, 1.5f); }));
                           }),
                           // erased: a mask beside all its points
                           stroke([](protozero::pbf_writer& o) {
                               o.add_uint64(4, 0);
                               o.add_bytes(5, Path(Line, 2.5f));
                               o.add_bytes(11, Message([](protozero::pbf_writer& p) { p.add_bytes(10, Square({ { 50.f, 50.f }, { 60.f, 50.f }, { 60.f, 60.f }, { 50.f, 60.f } })); }));
                           }),
                           // clipped by a mask: only x 15..25 stays
                           stroke([](protozero::pbf_writer& o) {
                               o.add_uint64(4, 0);
                               o.add_bytes(5, Path(Line, 2.5f));
                               o.add_bytes(11, Message([](protozero::pbf_writer& p) { p.add_bytes(10, Square({ { 15.f, 0.f }, { 25.f, 0.f }, { 25.f, 20.f }, { 15.f, 20.f } })); }));
                           }),
                           // deleted (no path)
                           stroke([](protozero::pbf_writer& o) { o.add_uint64(4, 0); }),
                       });
        }

        // ------------------------------------------------------------------ binary plist writer (bplist00)

        struct Plist;
        using PlistPtr = std::shared_ptr<Plist>;
        struct Plist
        {
            struct Uid { std::uint64_t value; };
            std::variant<std::string, std::vector<std::uint8_t>, std::int64_t, double, Uid, std::vector<PlistPtr>,
                         std::vector<std::pair<std::string, PlistPtr>>> value;
        };
        PlistPtr Str(std::string s) { return std::make_shared<Plist>(Plist{ std::move(s) }); }
        PlistPtr Data(std::vector<std::uint8_t> d) { return std::make_shared<Plist>(Plist{ std::move(d) }); }
        PlistPtr Int(std::int64_t v) { return std::make_shared<Plist>(Plist{ v }); }
        PlistPtr Real(double v) { return std::make_shared<Plist>(Plist{ v }); }
        PlistPtr Ref(std::uint64_t v) { return std::make_shared<Plist>(Plist{ Plist::Uid{ v } }); }
        PlistPtr Arr(std::vector<PlistPtr> items) { return std::make_shared<Plist>(Plist{ std::move(items) }); }
        PlistPtr Dict(std::vector<std::pair<std::string, PlistPtr>> entries) { return std::make_shared<Plist>(Plist{ std::move(entries) }); }

        class PlistWriter
        {
        public:
            std::vector<std::uint8_t> Write(PlistPtr const& root)
            {
                Add(root);
                std::vector<std::uint8_t> out{ 'b', 'p', 'l', 'i', 's', 't', '0', '0' };
                std::vector<std::uint32_t> offsets;
                for (auto const& o : objects)
                {
                    offsets.push_back(static_cast<std::uint32_t>(out.size()));
                    out.insert(out.end(), o.begin(), o.end());
                }
                auto table = static_cast<std::uint64_t>(out.size());
                for (auto offset : offsets) Big(out, offset, 4);
                out.insert(out.end(), 6, 0);
                out.push_back(4); // offset size
                out.push_back(1); // reference size (fewer than 256 objects)
                Big(out, objects.size(), 8);
                Big(out, 0, 8);   // top object
                Big(out, table, 8);
                return out;
            }

        private:
            static void Big(std::vector<std::uint8_t>& out, std::uint64_t v, int size)
            {
                for (int i = size - 1; i >= 0; --i) out.push_back(static_cast<std::uint8_t>(v >> (8 * i)));
            }
            static void Marker(std::vector<std::uint8_t>& out, std::uint8_t high, size_t length)
            {
                if (length < 15)
                {
                    out.push_back(static_cast<std::uint8_t>(high << 4 | length));
                    return;
                }
                out.push_back(static_cast<std::uint8_t>(high << 4 | 0x0F));
                out.push_back(0x12);
                Big(out, length, 4);
            }
            size_t Add(PlistPtr const& node)
            {
                size_t number = objects.size();
                objects.emplace_back();
                std::vector<std::uint8_t> o;
                std::visit([&](auto const& v) {
                    using T = std::decay_t<decltype(v)>;
                    if constexpr (std::is_same_v<T, std::string>) { Marker(o, 0x5, v.size()); o.insert(o.end(), v.begin(), v.end()); }
                    else if constexpr (std::is_same_v<T, std::vector<std::uint8_t>>) { Marker(o, 0x4, v.size()); o.insert(o.end(), v.begin(), v.end()); }
                    else if constexpr (std::is_same_v<T, std::int64_t>) { o.push_back(0x13); Big(o, static_cast<std::uint64_t>(v), 8); }
                    else if constexpr (std::is_same_v<T, double>) { o.push_back(0x23); Big(o, std::bit_cast<std::uint64_t>(v), 8); }
                    else if constexpr (std::is_same_v<T, Plist::Uid>) { o.push_back(0x80); o.push_back(static_cast<std::uint8_t>(v.value)); }
                    else if constexpr (std::is_same_v<T, std::vector<PlistPtr>>)
                    {
                        std::vector<size_t> refs;
                        for (auto const& item : v) refs.push_back(Add(item));
                        Marker(o, 0xA, refs.size());
                        for (auto r : refs) o.push_back(static_cast<std::uint8_t>(r));
                    }
                    else
                    {
                        std::vector<size_t> keys, values;
                        for (auto const& [k, value] : v)
                        {
                            keys.push_back(Add(Str(k)));
                            values.push_back(Add(value));
                        }
                        Marker(o, 0xD, keys.size());
                        for (auto r : keys) o.push_back(static_cast<std::uint8_t>(r));
                        for (auto r : values) o.push_back(static_cast<std::uint8_t>(r));
                    }
                }, node->value);
                objects[number] = std::move(o);
                return number;
            }
            std::vector<std::vector<std::uint8_t>> objects;
        };

        std::string Base64(std::vector<std::uint8_t> const& data)
        {
            std::wstring text = Base64Encode(data); // iOS: the core's Base64 (Windows: CryptBinaryToStringA)
            return std::string(text.begin(), text.end());
        }

        // An NSKeyedArchiver archive as Apple's markup writes it (root -> $class, drawing, drawingSize).
        std::string Archive(std::string const& className, std::optional<std::vector<std::uint8_t>> const& drawing)
        {
            std::vector<std::pair<std::string, PlistPtr>> root{ { "$class", Ref(2) } };
            if (drawing)
            {
                root.emplace_back("drawing", Ref(3));
                root.emplace_back("drawingSize", Ref(4));
            }
            auto objects = Arr({ Str("$null"), Dict(root), Dict({ { "$classname", Str(className) } }), Data(drawing.value_or(std::vector<std::uint8_t>{})),
                                 Dict({ { "NS.keys", Arr({ Ref(5), Ref(6) }) }, { "NS.objects", Arr({ Ref(7), Ref(8) }) } }),
                                 Str("Width"), Str("Height"), Real(595.276), Real(841.89) });
            auto archive = Dict({ { "$archiver", Str("NSKeyedArchiver") }, { "$top", Dict({ { "root", Ref(1) } }) },
                                  { "$objects", objects }, { "$version", Int(100000) } });
            return Base64(PlistWriter().Write(archive));
        }

    }

    TEST(PencilKit, StrokesWithTransformsErasedRangesAndMasks)
    {
        auto strokes = PencilKitDrawing::Read(SampleDrawing());
        ASSERT_EQ(strokes.size(), 4u);
        auto const& pen = strokes[0];
        EXPECT_EQ(pen.ink, "com.apple.ink.pen");
        EXPECT_FALSE(pen.IsMarker());
        EXPECT_NEAR(pen.width, 2.5, 1e-3);
        EXPECT_EQ(pen.points, (std::vector<Point>{ { 10, 10 }, { 20, 10 }, { 30, 10 } }));
        EXPECT_EQ(pen.color, (Color{ 255, 0, 0, 255 }));

        auto const& marker = strokes[1];
        EXPECT_TRUE(marker.IsMarker());
        EXPECT_NEAR(marker.points[0].y, 110, 1e-3); // moved by its transform
        EXPECT_EQ(marker.color.a, 153);

        auto const& cut = strokes[2];
        EXPECT_NEAR(cut.points.front().x, 10, 1e-3);
        EXPECT_NEAR(cut.points.back().x, 25, 1e-3); // parameter 1.5: halfway from the 2nd to the 3rd point

        auto const& clipped = strokes[3];
        EXPECT_GE(clipped.points.front().x, 15);
        EXPECT_LE(clipped.points.front().x, 15.3);
        EXPECT_GE(clipped.points.back().x, 24.7);
        EXPECT_LE(clipped.points.back().x, 25);
    }

    TEST(PencilKit, OlderGzipDrawings)
    {
        auto point = [](float x, float y) {
            std::string p;
            Append(p, 0.0f);
            Append(p, x);
            Append(p, y);
            for (std::uint16_t v : std::initializer_list<std::uint16_t>{ 25, 1000, 0, 1000, 0, 0 }) Append(p, v);
            return p;
        };
        std::string drawing = Message([&](protozero::pbf_writer& o) {
            o.add_bytes(4, Ink("com.apple.ink.pen", 1, 0, 0, 1));
            o.add_bytes(5, Message([&](protozero::pbf_writer& s) { s.add_uint64(3, 0); s.add_uint64(4, 2); s.add_bytes(5, point(1, 2) + point(3, 4)); }));
        });
        std::string root = Message([&](protozero::pbf_writer& o) {
            o.add_uint64(1, 0);
            o.add_bytes(2, Message([&](protozero::pbf_writer& m) { m.add_bytes(3, drawing); }));
        });
        auto gzipped = io::Gzip::Compress(std::span<std::uint8_t const>(reinterpret_cast<std::uint8_t const*>(root.data()), root.size()));

        auto strokes = PencilKitDrawing::Read(gzipped);
        ASSERT_EQ(strokes.size(), 1u);
        EXPECT_EQ(strokes[0].points, (std::vector<Point>{ { 1, 2 }, { 3, 4 } }));
        EXPECT_NEAR(strokes[0].width, 2.5, 1e-3);
    }

    TEST(PencilKit, DataThatIsNoDrawingThrows)
    {
        EXPECT_THROW(PencilKitDrawing::Read(std::vector<std::uint8_t>{ 1, 2, 3 }), Error);
        EXPECT_THROW(PencilKitDrawing::Read(std::vector<std::uint8_t>{ 'w', 'r', 'd', 0xf0, 1, 0, 0xff, 0xff }), Error);
    }

    TEST(BinaryPlist, ReadsObjectsAndRejectsDamagedData)
    {
        std::string longText(40, 'x');
        auto bytes = PlistWriter().Write(Dict({ { "text", Str(longText) }, { "n", Int(-5) }, { "r", Real(1.5) }, { "list", Arr({ Ref(7), Data({ 1, 2 }) }) } }));
        import::detail::BinaryPlist plist(bytes);
        auto top = plist.Object(plist.Top());
        auto const& dict = std::get<import::detail::BinaryPlist::Dictionary>(top);
        EXPECT_EQ(std::get<std::wstring>(plist.Object(*plist.Find(dict, L"text"))), std::wstring(40, L'x'));
        EXPECT_EQ(std::get<std::int64_t>(plist.Object(*plist.Find(dict, L"n"))), -5);
        EXPECT_EQ(std::get<double>(plist.Object(*plist.Find(dict, L"r"))), 1.5);
        auto list = std::get<import::detail::BinaryPlist::Array>(plist.Object(*plist.Find(dict, L"list")));
        ASSERT_EQ(list.items.size(), 2u);
        EXPECT_EQ(std::get<import::detail::BinaryPlist::Uid>(plist.Object(list.items[0])).value, 7u);
        EXPECT_FALSE(plist.Find(dict, L"missing"));

        EXPECT_THROW(import::detail::BinaryPlist(std::vector<std::uint8_t>{ 'b', 'p' }), Error);
        auto cut = bytes;
        cut[cut.size() - 1] = 0xFF; // the offset table beyond the data
        EXPECT_THROW(import::detail::BinaryPlist{ cut }, Error);
    }

    TEST(AppleMarkupArchive, NamesItsClassAndDrawing)
    {
        auto markup = AppleMarkup::Read(Archive("AKInkAnnotation2", std::vector<std::uint8_t>{ 1, 2, 3 }));
        EXPECT_EQ(markup.className, AppleMarkup::InkClass);
        ASSERT_TRUE(markup.drawing);
        EXPECT_EQ(*markup.drawing, (std::vector<std::uint8_t>{ 1, 2, 3 }));
        EXPECT_NEAR(markup.drawingWidth, 595.276, 1e-3);
        EXPECT_NEAR(markup.drawingHeight, 841.89, 1e-3);
        EXPECT_FALSE(AppleMarkup::Read(Archive("AKImageAnnotation", std::nullopt)).drawing);
        EXPECT_THROW(AppleMarkup::Read("bm90IGEgcGxpc3Q="), Error); // "not a plist"
    }


    namespace
    {
        // An item of the replicated document the way iPadOS writes it: {#3 meta, #4 payload, #5 {#2 id}}.
        std::string PpkItem(std::string const& id, std::string const& payload)
        {
            return Message([&](protozero::pbf_writer& o) {
                o.add_bytes(3, std::string("\x0a\x05\x00\x01\x02\x03\x04", 7));
                o.add_bytes(4, payload);
                o.add_bytes(5, Message([&](protozero::pbf_writer& i) { i.add_bytes(2, id); }));
            });
        }

        std::string PpkId(char tag) { return std::string("\x02", 1) + std::string(15, 'x') + tag; } // 17 bytes, 0x02 + 16

        // A message that names an item (as the real ones do, nested: #8 {#5 {#2 id}}).
        std::string PpkRef(std::string const& id)
        {
            return Message([&](protozero::pbf_writer& o) {
                o.add_bytes(8, Message([&](protozero::pbf_writer& r) { r.add_bytes(5, Message([&](protozero::pbf_writer& i) { i.add_bytes(2, id); })); }));
            });
        }

        std::vector<std::uint8_t> PpkDocument(std::vector<std::string> const& items)
        {
            std::string body = Message([&](protozero::pbf_writer& o) { for (auto const& item : items) o.add_bytes(4, item); });
            std::vector<std::uint8_t> data{ 'c', 'r', 'd', 't', 6, 0, 3, 0 };
            data.insert(data.end(), body.begin(), body.end());
            return data;
        }

        // The four items of one stroke: its ink, the stroke, the assignment that names both, the list entry that names that.
        std::vector<std::string> PpkStroke(char n, std::string const& ink, std::string const& path, bool listed)
        {
            std::string inkId = PpkId(static_cast<char>('a' + n)), strokeId = PpkId(static_cast<char>('A' + n)),
                        assignId = PpkId(static_cast<char>('0' + n)), listId = PpkId(static_cast<char>('p' + n));
            auto wrapInk = Message([&](protozero::pbf_writer& o) {
                o.add_bytes(4, Message([&](protozero::pbf_writer& a) { a.add_bytes(2, Message([&](protozero::pbf_writer& b) { b.add_bytes(9, Message([&](protozero::pbf_writer& c) { c.add_bytes(1, ink); })); })); }));
            });
            auto stroke = Message([&](protozero::pbf_writer& o) {
                o.add_bytes(10, Message([&](protozero::pbf_writer& a) { a.add_bytes(1, Message([&](protozero::pbf_writer& b) { b.add_bytes(2, path); })); }));
            });
            auto assign = Message([&](protozero::pbf_writer& o) {
                o.add_bytes(4, Message([&](protozero::pbf_writer& a) { a.add_bytes(2, PpkRef(inkId)); a.add_bytes(2, PpkRef(strokeId)); }));
            });
            auto list = Message([&](protozero::pbf_writer& o) { o.add_bytes(1, PpkRef(assignId)); });
            std::vector<std::string> items{ PpkItem(inkId, wrapInk), PpkItem(strokeId, stroke), PpkItem(assignId, assign) };
            if (listed) items.push_back(PpkItem(listId, list));
            return items;
        }
    }

    TEST(PaperKit, StrokesAreFoundThroughTheirListEntryAssignmentAndInk)
    {
        std::vector<std::string> items;
        for (auto const& i : PpkStroke(1, Ink("com.apple.ink.pen", 0.2f, 0.2f, 0.8f, 0.996f), Path(Line, 2.5f), true)) items.push_back(i);
        for (auto const& i : PpkStroke(2, Ink("com.apple.ink.marker", 1, 1, 0, 0.5f), Path({ { 50.f, 50.f }, { 60.f, 50.f } }, 5), false)) items.push_back(i);
        for (auto const& i : PpkStroke(3, Ink("com.apple.ink.pen", 1, 0, 0, 1), Path({ { 70.f, 70.f }, { 80.f, 75.f } }, 2.5f), true)) items.push_back(i);

        auto strokes = PencilKitDrawing::ReadPaperKit(PpkDocument(items));

        // The second stroke is in no list entry: not part of the drawing. The first keeps its blue (an opaque 0.996 is opaque).
        ASSERT_EQ(strokes.size(), 2u);
        EXPECT_EQ(strokes[0].color, (Color{ 0xFF, 51, 51, 204 }));
        EXPECT_EQ(strokes[0].points.size(), 3u);
        EXPECT_NEAR(strokes[0].points[2].x, 30, 1e-4);
        EXPECT_NEAR(strokes[0].width, 2.5, 1e-9);
        EXPECT_EQ(strokes[1].color, (Color{ 0xFF, 255, 0, 0 }));
        EXPECT_NEAR(strokes[1].points[1].y, 75, 1e-4);
        EXPECT_THROW(PencilKitDrawing::ReadPaperKit(std::vector<std::uint8_t>{ 'n', 'o', 'p', 'e', 0, 0, 0, 0, 1 }), Error);
    }


    // An edited drawing as iPadOS 26 saves it: the annotation has only /PPK (no archive, no drawing size) - the strokes
    // come back all the same, on the page's coordinates.

    TEST(PaperKit, TheStrokesListNamesTheStrokesInDrawingOrder)
    {
        std::vector<std::string> items;
        auto first = PpkStroke(1, Ink("com.apple.ink.pen", 1, 0, 0, 1), Path(Line, 2.5f), true);
        auto second = PpkStroke(2, Ink("com.apple.ink.pen", 0, 1, 0, 1), Path({ { 50.f, 50.f }, { 60.f, 50.f } }, 2.5f), true);
        auto third = PpkStroke(3, Ink("com.apple.ink.pen", 0, 0, 1, 1), Path({ { 70.f, 70.f }, { 80.f, 75.f } }, 2.5f), true); // dropped from the list
        for (auto const& i : first) items.push_back(i);
        for (auto const& i : second) items.push_back(i);
        for (auto const& i : third) items.push_back(i);
        // The list item (what names the list entries) puts the second stroke first and leaves the third out.
        std::string container = Message([&](protozero::pbf_writer& o) {
            o.add_bytes(4, Message([&](protozero::pbf_writer& a) { a.add_bytes(2, PpkRef(PpkId('p' + 2))); a.add_bytes(2, PpkRef(PpkId('p' + 1))); }));
        });
        items.push_back(PpkItem(PpkId('Z'), container));

        auto strokes = PencilKitDrawing::ReadPaperKit(PpkDocument(items));

        ASSERT_EQ(strokes.size(), 2u);
        EXPECT_EQ(strokes[0].color, (Color{ 0xFF, 0, 255, 0 }));
        EXPECT_EQ(strokes[1].color, (Color{ 0xFF, 255, 0, 0 }));
    }

    TEST(PaperKit, ADocumentWithoutStrokesIsNotThisFormat)
    {
        auto assigned = PpkStroke(1, Ink("com.apple.ink.pen", 1, 0, 0, 1), Path(Line, 2.5f), false);
        // No list entry at all (a version that has none): every assigned stroke counts.
        EXPECT_EQ(PencilKitDrawing::ReadPaperKit(PpkDocument({ assigned[0], assigned[1], assigned[2] })).size(), 1u);
        EXPECT_THROW(PencilKitDrawing::ReadPaperKit(PpkDocument({})), Error); // nothing like a stroke in it: the caller reads the older archive
    }

    // ------------------------------------------------------------------ the iPad export

    TEST(BinaryPlistWriter, WritesWhatTheReaderReads)
    {
        using import::detail::BinaryPlist;
        import::detail::BinaryPlistWriter w;
        auto key = w.String("drawing");
        auto data = w.Data(std::vector<std::uint8_t>(40, 7));
        auto name = w.String("\xC3\xA4rger"); // UTF-8 of a-umlaut: written as UTF-16
        auto list = w.Array({ w.Int(5), w.Int(70000), w.Real(2.5), w.Bool(true), w.Uid(3) });
        auto top = w.Dictionary({ { key, data }, { w.String("name"), name }, { w.String("list"), list } });
        auto bytes = w.Finish(top);

        BinaryPlist plist(bytes);
        auto root = std::get<BinaryPlist::Dictionary>(plist.Object(plist.Top()));
        auto drawing = plist.Find(root, L"drawing");
        ASSERT_TRUE(drawing);
        EXPECT_EQ(std::get<BinaryPlist::Bytes>(plist.Object(*drawing)).size(), 40u);
        EXPECT_EQ(std::get<std::wstring>(plist.Object(*plist.Find(root, L"name"))), L"ärger");
        auto items = std::get<BinaryPlist::Array>(plist.Object(*plist.Find(root, L"list"))).items;
        ASSERT_EQ(items.size(), 5u);
        EXPECT_EQ(std::get<std::int64_t>(plist.Object(items[1])), 70000);
        EXPECT_EQ(std::get<double>(plist.Object(items[2])), 2.5);
        EXPECT_EQ(std::get<BinaryPlist::Uid>(plist.Object(items[4])).value, 3u);
    }

    TEST(PencilKitWriter, WritesWhatTheReaderReadsInTheLayoutOfIpadOs)
    {
        PencilKitStroke pen;
        pen.ink = "com.apple.ink.pen";
        pen.color = Color{ 0xFF, 0, 0, 0xFF };
        pen.points = { { 10, 20 }, { 30, 40 }, { 50, 20 } };
        pen.width = 2.5;
        PencilKitStroke red = pen;
        red.color = Color{ 0xFF, 0xFF, 0, 0 };
        red.points = { { 100, 100 }, { 110, 105 } };
        red.widths = { 3, 6 };
        std::vector<PencilKitStroke> strokes{ pen, red };

        auto data = PencilKitDrawing::WriteLegacy(strokes);

        auto read = PencilKitDrawing::Read(data);
        ASSERT_EQ(read.size(), 2u);
        EXPECT_EQ(read[0].color, pen.color);
        EXPECT_EQ(read[1].color, red.color);
        ASSERT_EQ(read[0].points.size(), 3u);
        EXPECT_NEAR(read[0].points[1].x, 30, 1e-4);
        EXPECT_NEAR(read[0].points[1].y, 40, 1e-4);
        EXPECT_NEAR(read[0].width, 2.5, 1e-9);
        EXPECT_NEAR(read[1].width, 6, 1e-9); // the median of 3 and 6 (the second one of two)

        // The layout of the user's drawings: a gzip of {1: 0, 2: {1: 10, 2: 10, 3: drawing}}; the drawing has the version,
        // two ids, the ordering records {n,0,n} and {0,1,0}, the inks (#4), the strokes (#5) with {i,0,i+1}, {0,0,0}, the
        // ink index, the point count and the 24-byte points, then an id and {0,1,0}.
        auto raw = io::Gzip::Decompress(data);
        protozero::pbf_reader root(reinterpret_cast<char const*>(raw.data()), raw.size());
        ASSERT_TRUE(root.next(1));
        EXPECT_EQ(root.get_uint32(), 0u);
        ASSERT_TRUE(root.next(2));
        auto container = root.get_message();
        ASSERT_TRUE(container.next(1));
        EXPECT_EQ(container.get_uint32(), 10u);
        ASSERT_TRUE(container.next(2));
        EXPECT_EQ(container.get_uint32(), 10u);
        ASSERT_TRUE(container.next(3));
        auto drawing = container.get_message();
        std::vector<int> order;
        int inks = 0, strokeCount = 0;
        while (drawing.next())
        {
            order.push_back(static_cast<int>(drawing.tag()));
            if (drawing.tag() == 4) ++inks;
            if (drawing.tag() == 5)
            {
                auto stroke = drawing.get_message();
                std::vector<int> fields;
                while (stroke.next())
                {
                    fields.push_back(static_cast<int>(stroke.tag()));
                    if (stroke.tag() == 5) EXPECT_EQ(stroke.get_view().size(), (strokeCount == 0 ? 3u : 2u) * 24);
                    else stroke.skip();
                }
                EXPECT_EQ(fields, (std::vector<int>{ 1, 2, 3, 4, 5, 6, 9, 11, 13, 14 }));
                ++strokeCount;
            }
            else drawing.skip();
        }
        EXPECT_EQ(order, (std::vector<int>{ 1, 2, 2, 3, 3, 4, 4, 5, 5, 9, 10 }));
        EXPECT_EQ(inks, 2);
        EXPECT_THROW(PencilKitDrawing::WriteLegacy({}), Error);
    }

    TEST(AppleMarkupArchive, WrittenInkReadsBack)
    {
        std::vector<std::uint8_t> drawing{ 1, 2, 3, 4 };
        auto text = AppleMarkup::WriteInk(drawing, 595.276, 841.89, 40.5, 700.25, 81, 85, "196366F7-B305-4FFB-BC01-9897D82136CA");
        auto markup = AppleMarkup::Read(text);
        EXPECT_EQ(markup.className, AppleMarkup::InkClass);
        ASSERT_TRUE(markup.drawing);
        EXPECT_EQ(*markup.drawing, drawing);
        EXPECT_NEAR(markup.drawingWidth, 595.276, 1e-9);
        EXPECT_NEAR(markup.drawingHeight, 841.89, 1e-9);
    }

}
