// The pencil tool's geometry: the tilted lead's width across a stroke, and the stroke written as a pen stroke whose
// per-segment widths carry pressure and tilt (Xournal++ stores no tilt).

#include "TestSupport.h"

#include "xournal/base/Text.h"
#include "xournal/model/PencilTip.h"
#include "xournal/model/Strokes.h"

#include <gtest/gtest.h>

#include <cmath>
#include <numbers>

namespace xournal::tests
{
    namespace
    {
        constexpr double Upright = std::numbers::pi / 2;

        std::vector<double> FileWidths(XmlElement const& stroke)
        {
            std::vector<double> widths;
            for (auto part : SplitWhitespace(stroke.AttributeOr(L"width", L""))) widths.push_back(std::stod(std::wstring(part)));
            return widths;
        }
    }

    TEST(PencilTip, UprightDrawsTheToolWidthInEveryDirection)
    {
        EXPECT_DOUBLE_EQ(1, PencilTip::Elongation(Upright));
        EXPECT_DOUBLE_EQ(2, PencilTip::Width(2, Upright, { 1, 0 }, { 0, 1 }));
        EXPECT_DOUBLE_EQ(2, PencilTip::Width(2, Upright, { 1, 0 }, { 1, 0 }));
        EXPECT_DOUBLE_EQ(2, PencilTip::Width(2, 0.3, {}, { 1, 0 }));   // no azimuth known
        EXPECT_DOUBLE_EQ(2, PencilTip::Width(2, 0.3, { 1, 0 }, {}));   // no direction (a dot)
    }

    TEST(PencilTip, TiltedLeadShadesAcrossItsAzimuthAndStaysThinAlongIt)
    {
        double at45 = std::numbers::pi / 4;
        EXPECT_NEAR(std::sqrt(2.0), PencilTip::Elongation(at45), 1e-12);
        EXPECT_NEAR(1, PencilTip::Width(1, at45, { 1, 0 }, { 3, 0 }), 1e-12);            // along the azimuth
        EXPECT_NEAR(1, PencilTip::Width(1, at45, { 1, 0 }, { -3, 0 }), 1e-12);           // against it: the same
        EXPECT_NEAR(std::sqrt(2.0), PencilTip::Width(1, at45, { 1, 0 }, { 0, 5 }), 1e-12); // across
        // 60 degrees between them: sqrt(e^2 sin^2 + cos^2) = sqrt(2 * 3/4 + 1/4)
        EXPECT_NEAR(std::sqrt(1.75), PencilTip::Width(1, at45, { 1, 0 }, { 0.5, std::sqrt(3.0) / 2 }), 1e-12);
        // flat: never more than the greatest stretch
        EXPECT_DOUBLE_EQ(PencilTip::MaxElongation, PencilTip::Elongation(0));
        EXPECT_DOUBLE_EQ(PencilTip::MaxElongation, PencilTip::Elongation(0.1));
        EXPECT_DOUBLE_EQ(PencilTip::MaxElongation * 1.5, PencilTip::Width(1.5, 0, { 0, 2 }, { 1, 0 }));
    }

    TEST(PencilTip, PressureScalesTheLeadAsThePen)
    {
        EXPECT_DOUBLE_EQ(1.41, PencilTip::LeadWidth(1.41, std::nullopt));   // the Pencil USB-C: no force
        EXPECT_DOUBLE_EQ(1.41, PencilTip::LeadWidth(1.41, 1.0));             // full pressure: the tool's width
        EXPECT_DOUBLE_EQ(1.41 / 1.75, PencilTip::LeadWidth(1.41, 0.5));
    }

    TEST(PencilTip, EachSegmentUsesItsSampleAndTheLastDirection)
    {
        std::vector<PencilSample> s{
            { { 0, 0 }, std::nullopt, std::numbers::pi / 4, { 0, 1 } },
            { { 10, 0 }, std::nullopt, std::numbers::pi / 4, { 0, 1 } },   // no move to the next: still going along x
            { { 10, 0 }, std::nullopt, Upright, { 0, 1 } },
            { { 10, 10 }, std::nullopt, Upright, { 0, 1 } },
        };
        std::vector<double> w = PencilTip::SegmentWidths(s, 1);
        ASSERT_EQ(3u, w.size());
        EXPECT_NEAR(std::sqrt(2.0), w[0], 1e-12);   // across the azimuth (it points along y)
        EXPECT_NEAR(std::sqrt(2.0), w[1], 1e-12);   // without length: the last direction (x), across too
        EXPECT_NEAR(1, w[2], 1e-12);                // upright
        EXPECT_EQ((std::vector<double>{ 0.85 }), PencilTip::SegmentWidths({ { { 1, 1 }, std::nullopt, 0, { 1, 0 } } }, 0.85));
    }

    TEST(PencilTip, TheStrokeIsAPenStrokeWithItsWidthsInTheFile)
    {
        double at30 = std::numbers::pi / 6;   // stretched twice
        std::vector<PencilSample> s{
            { { 0, 0 }, 1.0, at30, { 0, 1 } },     // across: twice the lead
            { { 10, 0 }, 0.5, Upright, { 0, 1 } }, // upright, half pressure
            { { 20, 0 }, 1.0, at30, { 1, 0 } },    // along: the lead
            { { 30, 0 }, 0.5, at30, { 1, 0 } },
        };
        StrokeInk ink = PencilTip::Ink(s, 1.41, { 0xFF, 0x40, 0x40, 0x40 });
        EXPECT_FALSE(ink.look.ignorePressure);
        EXPECT_FALSE(ink.look.highlighter);
        ASSERT_EQ(4u, ink.samples.size());
        EXPECT_NEAR(2 * 1.41 / 1.75, ink.look.size, 1e-12);   // the widest segment at full pressure

        XmlElementPtr e = Strokes::ToXml(ink);
        EXPECT_EQ(L"pen", e->AttributeOr(L"tool", L""));
        EXPECT_EQ(L"#404040ff", e->AttributeOr(L"color", L""));
        std::vector<double> widths = FileWidths(*e);
        std::vector<double> expected{ 2 * 1.41, 2 * 1.41, 1.41 / 1.75, 1.41 };
        ASSERT_EQ(expected.size(), widths.size());   // the stroke's width, then one per segment
        for (size_t i = 0; i < expected.size(); i++) EXPECT_NEAR(expected[i], widths[i], 1e-3) << i;

        // read back as any pen stroke with pressure: the same widths
        std::optional<StrokeInk> back = Strokes::InkOf(*e);
        ASSERT_TRUE(back);
        EXPECT_NEAR(ink.look.size, back->look.size, 1e-4);
        for (size_t i = 0; i + 1 < s.size(); i++) EXPECT_NEAR(ink.samples[i].pressure, back->samples[i].pressure, 1e-4) << i;
    }

    TEST(PencilTip, WidthsBelowWhatTheFileHoldsAreWrittenAtTheNarrowest)
    {
        std::vector<PencilSample> s{
            { { 0, 0 }, 1.0, 0, { 0, 1 } },     // flat, across: four times the lead
            { { 10, 0 }, 0.0, Upright, {} },     // no pressure at all: a quarter of the lead
            { { 20, 0 }, 0.0, Upright, {} },
        };
        StrokeInk ink = PencilTip::Ink(s, 1, Colors::Black);
        EXPECT_FLOAT_EQ(1, ink.samples[0].pressure);
        EXPECT_FLOAT_EQ(0.01f, ink.samples[1].pressure);   // 1/16 of the widest is below the reader's 0.265/1.75
    }
}
