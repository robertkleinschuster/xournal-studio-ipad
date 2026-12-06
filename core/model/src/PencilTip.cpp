#include "xournal/model/PencilTip.h"

#include <algorithm>
#include <cmath>

namespace xournal
{
    namespace
    {
        double Length(Point p) { return std::hypot(p.x, p.y); }
    }

    double PencilTip::Elongation(double altitude)
    {
        double s = std::sin(std::clamp(altitude, 0.0, 1.5707963267948966));
        return s * MaxElongation <= 1 ? MaxElongation : 1 / s;
    }

    double PencilTip::Width(double width, double altitude, Point azimuth, Point direction)
    {
        double a = Length(azimuth), d = Length(direction);
        if (a == 0 || d == 0)
        {
            return width;
        }
        double cos = (azimuth.x * direction.x + azimuth.y * direction.y) / (a * d);
        cos = std::clamp(cos, -1.0, 1.0);
        double sin2 = 1 - cos * cos;
        double e = Elongation(altitude);
        return width * std::sqrt(e * e * sin2 + cos * cos);
    }

    double PencilTip::LeadWidth(double toolWidth, std::optional<double> pressure)
    {
        if (!pressure)
        {
            return toolWidth;
        }
        return toolWidth / InkWidth::FullPressureFactor * InkWidth::Factor(std::clamp(*pressure, 0.0, 1.0));
    }

    std::vector<double> PencilTip::SegmentWidths(std::vector<PencilSample> const& samples, double toolWidth)
    {
        std::vector<double> widths;
        if (samples.size() == 1)
        {
            widths.push_back(LeadWidth(toolWidth, samples[0].pressure));
            return widths;
        }
        Point direction;
        for (size_t i = 0; i + 1 < samples.size(); ++i)
        {
            PencilSample const& s = samples[i];
            Point step{ samples[i + 1].position.x - s.position.x, samples[i + 1].position.y - s.position.y };
            if (Length(step) > 0)
            {
                direction = step;
            }
            widths.push_back(Width(LeadWidth(toolWidth, s.pressure), s.altitude, s.azimuth, direction));
        }
        return widths;
    }

    StrokeInk PencilTip::Ink(std::vector<PencilSample> const& samples, double toolWidth, Color color)
    {
        StrokeInk ink;
        ink.look.color = color;
        ink.look.color.a = 0xFF;
        ink.look.highlighter = false;
        ink.look.ignorePressure = false;
        if (samples.empty())
        {
            ink.look.size = toolWidth / InkWidth::FullPressureFactor;
            return ink;
        }
        std::vector<double> widths = SegmentWidths(samples, toolWidth);
        double widest = *std::max_element(widths.begin(), widths.end());
        double size = (widest > 0 ? widest : toolWidth) / InkWidth::FullPressureFactor;
        ink.look.size = size;
        ink.samples.reserve(samples.size());
        for (size_t i = 0; i < samples.size(); ++i)
        {
            double w = widths[std::min(i, widths.size() - 1)];   // the last point has no segment: its last one's
            auto pressure = static_cast<float>(std::clamp(InkWidth::PressureFor(w / size), 0.01, 1.0));
            ink.samples.push_back({ samples[i].position, pressure });
        }
        return ink;
    }
}
