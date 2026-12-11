#pragma once

// Strokes as the ink layer takes them: plain samples with pressure and a look - independent of the ink API that draws
// them (InkPages on Windows ink). While a page has a view, its strokes live in the ink layer; the page sees them through
// InkView and writes them back into its XML (see PageInk).

#include "xournal/model/Color.h"
#include "xournal/model/Geometry.h"

#include <cstdint>
#include <vector>

namespace xournal
{
    /// The ink layer's identity of a stroke (Windows ink's InkStroke.Id).
    using StrokeId = std::uint32_t;

    struct InkSample
    {
        Point position;
        float pressure = 0.5f;
        bool operator==(InkSample const&) const = default;
    };

    struct InkLook
    {
        Color color = Colors::Black; // opaque; a highlighter's transparency is the ink's
        double size = 1;             // Windows ink's size: the drawn width at half pressure
        bool ignorePressure = true;
        bool highlighter = false;
        bool operator==(InkLook const&) const = default;
    };

    /// A stroke as ink: polyline samples (drawn without curve fitting, as Xournal++ draws) and its look.
    struct StrokeInk
    {
        std::vector<InkSample> samples;
        InkLook look;
        bool operator==(StrokeInk const&) const = default;
    };

    /// Windows ink draws a stroke wider with pressure (measured): exactly its size at p = 0.5, 1.75 times it at p = 1.
    /// Xournal++'s width is the width at full pressure, so a pen of Xournal width w is ink of size w / 1.75.
    namespace InkWidth
    {
        constexpr double Factor(double pressure) { return 0.25 + 1.5 * pressure; }
        constexpr double PressureFor(double factor) { return (factor - 0.25) / 1.5; }
        constexpr double FullPressureFactor = Factor(1);
        /// The width of a stroke without pressure (a straightened line, a shape, a finger's or USB-C Pencil's stroke)
        /// from the tool's width at full pressure: what average pressure writes, so it is as wide as the handwriting
        /// beside it (TestFlight feedback "Automatisierte Linien gleich dick wie per Hand gezeichnete").
        constexpr double EvenWidth(double toolWidth) { return toolWidth / FullPressureFactor * Factor(0.5); }

        /// The Apple Pencil's force as pressure: UIKit's force is 1 for an average touch (Apple's definition), up to
        /// about 4.17. Average writing is half pressure - the tool's nominal size, as Windows ink's average pen - and
        /// pressure saturates softly above it (f / (f + 1): 0.3 -> 0.23, 1 -> 0.5, 2 -> 0.67, 4.17 -> 0.81) rather than
        /// being cut at a maximum. Linear force / maximum made average writing a quarter pressure: strokes a third of
        /// their width, light ones vanishing.
        constexpr double PressureOfForce(double force) { return force <= 0 ? 0 : force / (force + 1); }

        /// The pen's "Druck" setting (TestFlight feedback 2026-12-11: "Stift Druck Sensitivität ist zu stark …
        /// inkonsistente Strichstärken und Knubbel am Anfang und Ende"): how much of the pressure's deviation from
        /// average writing reaches the width - 1 the full curve ("Stark"), 0.4 a gentle one ("Leicht"); average
        /// writing stays the nominal width either way. "Aus" writes without pressure (EvenWidth: a ballpoint).
        constexpr double Sensitive(double pressure, double sensitivity) { return 0.5 + (pressure - 0.5) * sensitivity; }
        /// Successive samples' pressure is smoothed (each moves this share of the way to the Pencil's): a force spike
        /// when the Pencil lands, presses to stop or lifts no longer makes a blob or a notch.
        constexpr double PressureSmoothing = 0.3;
        constexpr double Smoothed(double previous, double pressure) { return previous + (pressure - previous) * PressureSmoothing; }
    }

    /// A page's strokes in the ink layer while the page has a view (implemented by the app over InkPages).
    class InkView
    {
    public:
        virtual ~InkView() = default;
        /// The page's strokes in drawing order.
        virtual std::vector<StrokeId> Strokes() const = 0;
        /// The transform the ink shows the stroke with (a move or scale; Windows ink's PointTransform).
        virtual Matrix TransformOf(StrokeId id) const = 0;
        /// The stroke's untransformed samples and look.
        virtual StrokeInk InkOf(StrokeId id) const = 0;
    };
}
