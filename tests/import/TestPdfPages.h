#pragma once

// The core tests' stand-ins for what the platform draws (core/pdf/PdfExport.h: ExportToMemory, Export, TextArea - the app
// draws with Core Graphics): plain qpdf pages of the right size with the strokes as paths, texts measured roughly. What
// the markup tests check is the structure (annotations, the original elements, the PencilKit drawing), never pixels.

#include <cstdint>
#include <filesystem>
#include <vector>

namespace xournal::tests
{
    std::vector<std::uint8_t> ReadBytes(std::filesystem::path const& file);
}
