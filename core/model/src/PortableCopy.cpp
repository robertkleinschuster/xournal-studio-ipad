#include "xournal/model/PortableCopy.h"

#include "xournal/base/Paths.h"

#include <set>
#include <string>

namespace xournal
{
    namespace
    {
        // Where a file goes in the folder: its own name, or "name (n).ext" when another file took it.
        struct Placer
        {
            std::filesystem::path folder;
            AttachmentCopies copies;
            std::set<std::wstring> taken;

            std::optional<std::filesystem::path> Place(std::filesystem::path const& source)
            {
                for (auto const& c : copies)
                {
                    if (Paths::Same(c.source, source)) return c.copy; // the same file, once
                }
                std::error_code error;
                if (!std::filesystem::is_regular_file(source, error)) return std::nullopt;
                std::wstring stem = source.stem().wstring(), extension = source.extension().wstring();
                std::wstring name = stem + extension;
                for (int n = 2; taken.count(name); ++n) name = stem + L" (" + std::to_wstring(n) + L")" + extension;
                taken.insert(name);
                auto copy = folder / name;
                copies.push_back({ source, copy });
                return copy;
            }
        };
    }

    AttachmentCopies MakePortable(XoppDocument& doc, std::filesystem::path const& folder)
    {
        Placer placer{ folder, {}, {} };
        if (doc.PdfPath())
        {
            if (auto copy = placer.Place(*doc.PdfPath()))
            {
                doc.MovePdf(*copy);
                doc.SetLoadedPdfReference({}); // written as the copy's name next to the note, never a rooted path
            }
        }
        for (auto const& page : doc.Pages())
        {
            if (!page->IsImageBackground() || page->BackgroundCloneSource() || !page->BackgroundImagePath()) continue;
            if (auto copy = placer.Place(*page->BackgroundImagePath()))
            {
                page->SetBackgroundImagePath(*copy);
                // named plainly, next to the note (a rooted or attached name would point back into this app)
                page->Background().SetAttribute(L"domain", L"absolute");
                page->Background().SetAttribute(L"filename", copy->filename().wstring());
            }
        }
        return placer.copies;
    }
}
