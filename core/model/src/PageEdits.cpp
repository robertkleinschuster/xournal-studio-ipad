#include "xournal/model/PageEdits.h"

#include "xournal/model/XoppFormat.h"

#include <stdexcept>

namespace xournal::PageEdits
{
    namespace
    {
        XmlElementPtr EmptyPage(double width, double height, XmlElementPtr background)
        {
            auto e = XmlElement::Make(L"page", { { L"width", XoppFormat::FormatShortest(width) },
                { L"height", XoppFormat::FormatShortest(height) } });
            e->Append(std::move(background));
            e->Append(XmlElement::Make(L"layer"));
            return e;
        }

        XoppPage const& PageAt(XoppDocument const& doc, int index)
        {
            if (index < 0 || static_cast<size_t>(index) >= doc.Pages().size()) throw std::out_of_range("PageEdits: no such page");
            return *doc.Pages()[static_cast<size_t>(index)];
        }
    }

    XmlElementPtr DocumentRuling(XoppDocument const& doc)
    {
        for (auto it = doc.Pages().rbegin(); it != doc.Pages().rend(); ++it)
        {
            auto const& page = **it;
            if (!page.IsPdf() && !page.IsImageBackground()) return page.Background().Clone();
        }
        return Background::Solid(L"graph");
    }

    std::shared_ptr<XoppPage> BlankPage(XoppDocument const& doc, int like)
    {
        auto const& model = PageAt(doc, like);
        return XoppPage::FromXml(EmptyPage(model.Width(), model.Height(), DocumentRuling(doc)));
    }

    std::shared_ptr<XoppPage> RulingCopy(XoppDocument const& doc, int of)
    {
        auto const& model = PageAt(doc, of);
        auto background = model.Background().Clone();
        if (model.IsPdf())
        {
            // only the document's first PDF page names the file (written at save time from the order)
            background->RemoveAttribute(L"domain");
            background->RemoveAttribute(L"filename");
        }
        auto page = XoppPage::FromXml(EmptyPage(model.Width(), model.Height(), background));
        if (model.IsImageBackground())
        {
            page->SetBackgroundImagePath(model.BackgroundImagePath());
            if (auto source = model.BackgroundCloneSource()) page->SetBackgroundCloneSource(source);
        }
        return page;
    }

    void Insert(XoppDocument& doc, int at, std::shared_ptr<XoppPage> page)
    {
        auto& pages = doc.Pages();
        if (at < 0 || static_cast<size_t>(at) > pages.size() || !page) throw std::out_of_range("PageEdits: insert position");
        pages.insert(pages.begin() + at, std::move(page));
    }

    std::shared_ptr<XoppPage> Remove(XoppDocument& doc, int at)
    {
        auto& pages = doc.Pages();
        if (at < 0 || static_cast<size_t>(at) >= pages.size()) throw std::out_of_range("PageEdits: no such page");
        if (pages.size() == 1) throw std::logic_error("PageEdits: a document keeps at least one page");
        auto page = pages[static_cast<size_t>(at)];
        pages.erase(pages.begin() + at);
        return page;
    }

    void Move(XoppDocument& doc, int from, int to)
    {
        auto& pages = doc.Pages();
        int count = static_cast<int>(pages.size());
        if (from < 0 || from >= count || to < 0 || to >= count) throw std::out_of_range("PageEdits: move positions");
        if (from == to) return;
        auto page = pages[static_cast<size_t>(from)];
        pages.erase(pages.begin() + from);
        pages.insert(pages.begin() + to, std::move(page));
    }
}
