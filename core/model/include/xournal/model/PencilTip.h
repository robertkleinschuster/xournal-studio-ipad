#pragma once

// The pencil tool's geometry (pure, unit-tested): how wide a pencil's lead draws when it is tilted, and the stroke it
// writes. Xournal++ stores no tilt (its strokes are "pen", "highlighter" or "eraser" with a color, a width and one
// width per segment - SaveHandler::visitStroke), so the tilt is baked into the per-segment widths: a pencil stroke is
// an ordinary pen stroke with pressure, drawn identically by Xournal++, the Windows app and this app, and nothing of it
// is lost on a round trip (docs/editor.md "Bleistift").
//
// The model: the lead touches the paper in an ellipse. Upright (altitude pi/2) it is a circle of the tool's width; tilted,
// it stretches along the azimuth by 1 / sin(altitude) (a cone cut by a plane), at most MaxElongation. A stroke is as wide
// as that ellipse reaches across its direction: drawing along the azimuth stays thin, drawing across it shades wide.

#include "xournal/model/Color.h"
#include "xournal/model/Geometry.h"
#include "xournal/model/Ink.h"

#include <optional>
#include <vector>

namespace xournal
{
    /// A Pencil sample: where (page units), the force if the Pencil reports one (0..1; the Pencil USB-C has none),
    /// its altitude (radians: pi/2 upright, 0 flat) and azimuth (the direction the Pencil's tip points, in page
    /// coordinates; any length - only the direction counts; zero: no tilt known).
    struct PencilSample
    {
        Point position;
        std::optional<double> pressure;
        double altitude = 1.5707963267948966;
        Point azimuth;
    };

    namespace PencilTip
    {
        /// The ellipse's greatest stretch (at altitudes below about 14.5 degrees).
        constexpr double MaxElongation = 4;

        /// How much the lead stretches along the azimuth at `altitude` (1 upright, up to MaxElongation).
        double Elongation(double altitude);

        /// The drawn width of a stroke going in `direction` with a lead of `width` (the circle's diameter upright):
        /// width * sqrt(e^2 sin^2 t + cos^2 t), t = the angle between the direction and the azimuth. Without a direction
        /// (a dot) or an azimuth: `width`.
        double Width(double width, double altitude, Point azimuth, Point direction);

        /// The lead's width at a sample: the tool's width (a pen's: the width at full pressure) scaled by the pressure
        /// as the pen scales it (InkWidth), or the tool's width without pressure - as a pen stroke without pressure.
        double LeadWidth(double toolWidth, std::optional<double> pressure);

        /// The drawn width of each segment (segment i from sample i to i + 1, with sample i's pressure and tilt; a
        /// segment without length takes the last direction before it). One sample: the dot's width.
        std::vector<double> SegmentWidths(std::vector<PencilSample> const& samples, double toolWidth);

        /// The stroke as ink: a pen stroke with pressure whose segments have exactly these widths (the size is the
        /// widest segment's width at full pressure; each sample's pressure gives its segment's width - InkWidth).
        /// Widths below the narrowest the ink holds (InkWidth::Factor(0.01) / FullPressureFactor, about 15 % of the
        /// widest; the file reader's limit) are written at it.
        StrokeInk Ink(std::vector<PencilSample> const& samples, double toolWidth, Color color);
    }
}
