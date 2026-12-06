#include "xournal/search/PageText.h"

#include "xournal/model/XoppFormat.h"
#include "xournal/model/XoppText.h"

namespace xournal::search
{
    namespace
    {
        // FNV-1a, 64 bits: stable across runs and devices (the key is stored in the index on disk).
        struct Hash
        {
            std::uint64_t value = 0xcbf29ce484222325ull;
            void Add(std::wstring_view s)
            {
                for (wchar_t c : s)
                {
                    auto u = static_cast<std::uint32_t>(c);
                    for (int b = 0; b < 4; ++b)
                    {
                        value ^= (u >> (8 * b)) & 0xFF;
                        value *= 0x100000001b3ull;
                    }
                }
                value ^= 0xFF; // separator
                value *= 0x100000001b3ull;
            }
        };
    }

    std::wstring TypedText(XoppPage const& page)
    {
        std::wstring out;
        for (auto const& e : page.Texts())
        {
            auto text = e->Value();
            if (text.empty()) continue;
            if (!out.empty()) out += L'\n';
            out += text;
        }
        return out;
    }

    std::uint64_t InkKey(XoppPage const& page)
    {
        Hash h;
        bool any = false;
        h.Add(std::to_wstring(RecognitionVersion));
        h.Add(XoppFormat::FormatShortest(page.Width()));
        h.Add(XoppFormat::FormatShortest(page.Height()));
        for (auto const& layer : page.Layers())
        {
            for (auto const& e : layer->Elements(L"stroke"))
            {
                if (e->AttributeOr(L"tool", L"pen") == L"highlighter") continue;
                any = true;
                for (auto const& a : e->Attributes())
                {
                    h.Add(a.name);
                    h.Add(a.value);
                }
                h.Add(e->Value());
            }
        }
        return any ? (h.value ? h.value : 1) : 0;
    }

    std::uint64_t PictureKey(XoppPage const& page)
    {
        Hash h;
        bool any = false;
        h.Add(std::to_wstring(PictureRecognitionVersion));
        for (auto const& image : page.Images().List())
        {
            if (image->Name() != L"image") continue;
            any = true;
            h.Add(image->Value());
        }
        return any ? (h.value ? h.value : 1) : 0;
    }

    IndexedNote IndexNote(XoppDocument const& doc, FileStamp stamp, std::string pdfKey)
    {
        IndexedNote note;
        note.stamp = stamp;
        note.pdf = doc.PdfPath() ? std::move(pdfKey) : std::string();
        for (auto const& page : doc.Pages())
        {
            note.pages.push_back({ TypedText(*page), page->IsPdf() ? page->PdfPageIndex() : -1, InkKey(*page), PictureKey(*page) });
        }
        return note;
    }
}
