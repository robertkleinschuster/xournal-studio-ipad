#pragma once

// A PDF's annotations drawn into its pages, for Core Graphics: CGContextDrawPDFPage draws a page's content only, never
// its annotations - an earlier iPad's Markierungen, stamps, filled-in form fields of a background PDF were missing on
// screen and in every export (review 2026-12-10; the Windows app's renderer, Windows.Data.Pdf, draws them). qpdf
// flattens every shown annotation's appearance into its page's content (hidden and no-view ones stay out, as viewers
// leave them out); links and other annotations without an appearance draw nothing either way.

#include <cstdint>
#include <filesystem>
#include <optional>
#include <vector>

namespace xournal::pdf
{
    /// The PDF with its annotations in the page content, or nothing when no page has one with an appearance (the file
    /// draws as it is) - or when it cannot be read by qpdf or is larger than `limit` bytes (drawn as it is: never worse
    /// than before). Any thread.
    std::optional<std::vector<std::uint8_t>> WithAnnotationsDrawn(std::filesystem::path const& pdf,
        std::uintmax_t limit = 256u << 20);
}
