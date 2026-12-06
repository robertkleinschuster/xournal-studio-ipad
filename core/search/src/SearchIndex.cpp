#include "xournal/search/SearchIndex.h"

#include "xournal/base/Text.h"
#include "xournal/search/TextMatch.h"

#include <cstring>

namespace xournal::search
{
    namespace
    {
        constexpr char Magic[4] = { 'X', 'S', 'S', 'I' };
        constexpr std::uint32_t FormatVersion = 1;

        struct Writer
        {
            std::string out;
            void U64(std::uint64_t v)
            {
                for (int i = 0; i < 8; ++i) out += static_cast<char>((v >> (8 * i)) & 0xFF);
            }
            void Str(std::string_view s)
            {
                U64(s.size());
                out.append(s);
            }
            void WStr(std::wstring_view s) { Str(ToUtf8(s)); }
        };

        struct Reader
        {
            std::string_view in;
            bool ok = true;
            std::uint64_t U64()
            {
                if (in.size() < 8) return ok = false, 0;
                std::uint64_t v = 0;
                for (int i = 0; i < 8; ++i) v |= static_cast<std::uint64_t>(static_cast<unsigned char>(in[i])) << (8 * i);
                in.remove_prefix(8);
                return v;
            }
            std::string Str()
            {
                auto n = U64();
                if (!ok || n > in.size()) return ok = false, std::string();
                std::string s(in.substr(0, n));
                in.remove_prefix(n);
                return s;
            }
            std::wstring WStr() { return FromUtf8(Str()); }
            // a count that cannot be larger than what is left (every entry takes at least a byte)
            std::uint64_t Count()
            {
                auto n = U64();
                if (n > in.size()) ok = false;
                return ok ? n : 0;
            }
        };

        bool Contains(std::wstring const& folded, std::wstring const& needle) { return folded.find(needle) != std::wstring::npos; }
    }

    SearchIndex::Text SearchIndex::Make(std::wstring const& s) { return { s, FoldedText(s) }; }

    bool SearchIndex::IsCurrent(std::string const& note, FileStamp stamp) const
    {
        auto it = notes.find(note);
        return it != notes.end() && it->second.stamp == stamp;
    }

    void SearchIndex::Update(std::string const& note, IndexedNote entry)
    {
        Note n;
        n.stamp = entry.stamp;
        n.pdf = std::move(entry.pdf);
        for (auto const& p : entry.pages)
        {
            n.pdfPages.push_back(p.pdfPage);
            n.ink.push_back(p.ink);
            n.texts.push_back(Make(p.text));
        }
        notes[note] = std::move(n);
    }

    void SearchIndex::Remove(std::string const& note) { notes.erase(note); }

    void SearchIndex::Keep(std::set<std::string> const& keep)
    {
        for (auto it = notes.begin(); it != notes.end();) it = keep.count(it->first) ? std::next(it) : notes.erase(it);
    }

    std::vector<std::string> SearchIndex::Notes() const
    {
        std::vector<std::string> out;
        for (auto const& [id, n] : notes) out.push_back(id);
        return out;
    }

    std::vector<std::string> SearchIndex::PdfsWithoutText() const
    {
        std::set<std::string> missing;
        for (auto const& [id, n] : notes)
        {
            if (!n.pdf.empty() && !pdfTexts.count(n.pdf)) missing.insert(n.pdf);
        }
        return { missing.begin(), missing.end() };
    }

    void SearchIndex::StorePdfText(std::string const& pdf, std::vector<std::wstring> const& pages)
    {
        auto& texts = pdfTexts[pdf];
        texts.clear();
        for (auto const& p : pages) texts.push_back(Make(p));
    }

    std::vector<InkTask> SearchIndex::InkToRecognize(size_t limit) const
    {
        std::vector<InkTask> tasks;
        std::set<std::uint64_t> seen;
        for (auto const& [id, n] : notes)
        {
            for (size_t p = 0; p < n.ink.size() && tasks.size() < limit; ++p)
            {
                auto key = n.ink[p];
                if (key == 0 || handwriting.count(key) || !seen.insert(key).second) continue;
                tasks.push_back({ id, static_cast<int>(p), key });
            }
        }
        return tasks;
    }

    size_t SearchIndex::InkPending() const { return InkToRecognize().size(); }

    void SearchIndex::StoreHandwriting(std::uint64_t ink, std::wstring const& text) { handwriting[ink] = Make(text); }

    std::vector<SearchHit> SearchIndex::Find(std::wstring_view query, size_t limit) const
    {
        std::vector<SearchHit> hits;
        std::wstring needle = FoldedText(query);
        if (needle.empty()) return hits;
        auto add = [&](std::string const& note, size_t page, Source source, Text const& text) {
            if (hits.size() >= limit || !Contains(text.folded, needle)) return;
            auto match = FindFirst(text.original, query);
            if (!match) return; // cannot differ from the folded text's answer; kept as a guard
            hits.push_back({ note, static_cast<int>(page), source, ContextOf(text.original, *match) });
        };
        for (auto const& [id, n] : notes)
        {
            auto pdf = n.pdf.empty() ? pdfTexts.end() : pdfTexts.find(n.pdf);
            for (size_t p = 0; p < n.texts.size() && hits.size() < limit; ++p)
            {
                add(id, p, Source::Text, n.texts[p]);
                int pdfPage = n.pdfPages[p];
                if (pdf != pdfTexts.end() && pdfPage >= 0 && static_cast<size_t>(pdfPage) < pdf->second.size())
                {
                    add(id, p, Source::Pdf, pdf->second[static_cast<size_t>(pdfPage)]);
                }
                auto ink = n.ink[p] ? handwriting.find(n.ink[p]) : handwriting.end();
                if (ink != handwriting.end()) add(id, p, Source::Handwriting, ink->second);
            }
        }
        return hits;
    }

    void SearchIndex::Prune()
    {
        std::set<std::string> pdfs;
        std::set<std::uint64_t> keys;
        for (auto const& [id, n] : notes)
        {
            if (!n.pdf.empty()) pdfs.insert(n.pdf);
            keys.insert(n.ink.begin(), n.ink.end());
        }
        for (auto it = pdfTexts.begin(); it != pdfTexts.end();) it = pdfs.count(it->first) ? std::next(it) : pdfTexts.erase(it);
        for (auto it = handwriting.begin(); it != handwriting.end();) it = keys.count(it->first) ? std::next(it) : handwriting.erase(it);
    }

    std::string SearchIndex::Serialize() const
    {
        Writer w;
        w.out.append(Magic, 4);
        w.U64(FormatVersion);
        w.U64(notes.size());
        for (auto const& [id, n] : notes)
        {
            w.Str(id);
            w.U64(n.stamp.size);
            w.U64(static_cast<std::uint64_t>(n.stamp.modified));
            w.Str(n.pdf);
            w.U64(n.texts.size());
            for (size_t p = 0; p < n.texts.size(); ++p)
            {
                w.WStr(n.texts[p].original);
                w.U64(static_cast<std::uint64_t>(static_cast<std::int64_t>(n.pdfPages[p])));
                w.U64(n.ink[p]);
            }
        }
        w.U64(pdfTexts.size());
        for (auto const& [pdf, pages] : pdfTexts)
        {
            w.Str(pdf);
            w.U64(pages.size());
            for (auto const& t : pages) w.WStr(t.original);
        }
        w.U64(handwriting.size());
        for (auto const& [key, t] : handwriting)
        {
            w.U64(key);
            w.WStr(t.original);
        }
        return w.out;
    }

    SearchIndex SearchIndex::Deserialize(std::string_view data)
    {
        SearchIndex index;
        if (data.size() < 4 || std::memcmp(data.data(), Magic, 4) != 0) return index;
        Reader r{ data.substr(4) };
        if (r.U64() != FormatVersion) return {};
        for (auto count = r.Count(); r.ok && count--;)
        {
            std::string id = r.Str();
            IndexedNote n;
            n.stamp.size = r.U64();
            n.stamp.modified = static_cast<std::int64_t>(r.U64());
            n.pdf = r.Str();
            for (auto pages = r.Count(); r.ok && pages--;)
            {
                IndexedPage p;
                p.text = r.WStr();
                p.pdfPage = static_cast<int>(static_cast<std::int64_t>(r.U64()));
                p.ink = r.U64();
                n.pages.push_back(std::move(p));
            }
            index.Update(id, std::move(n));
        }
        for (auto count = r.Count(); r.ok && count--;)
        {
            std::string pdf = r.Str();
            std::vector<std::wstring> pages;
            for (auto n = r.Count(); r.ok && n--;) pages.push_back(r.WStr());
            index.StorePdfText(pdf, pages);
        }
        for (auto count = r.Count(); r.ok && count--;)
        {
            auto key = r.U64();
            index.StoreHandwriting(key, r.WStr());
        }
        if (!r.ok || !r.in.empty()) return {};
        return index;
    }
}
