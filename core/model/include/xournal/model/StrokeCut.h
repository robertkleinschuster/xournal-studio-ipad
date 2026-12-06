#pragma once

// The exact eraser's cut (as Xournal++'s eraser and the Windows app's ExactEraser): what is left of a <stroke> when
// circles are erased from it. Each segment is intersected with the circle grown by half the segment's drawn width, so
// the ink's edge - not its centerline - ends at the circle and nothing outside it disappears.
//
// The pieces are copies of the element (every attribute kept: tool, color, audio, unknown ones) with the part of the
// points that is left: unchanged points keep their text exactly, a cut point is written as the file writes numbers;
// a stroke with per-segment widths keeps the width of every segment it still has, exactly (a piece that starts inside
// a segment continues that segment's width). MrWriter's "pressures" become per-segment widths in "width", as upstream
// reads and writes them.

#include "xournal/model/Geometry.h"
#include "xournal/model/Xml.h"

#include <optional>
#include <vector>

namespace xournal::StrokeCut
{
    /// The pieces left after erasing circles of `radius` around `centers` (in this order), or nothing when no circle
    /// touches the stroke; an empty list when all of it is erased. Pieces shorter than a hundredth of a point go.
    std::optional<std::vector<XmlElementPtr>> Erase(XmlElement const& stroke, std::vector<Point> const& centers, double radius);
}
