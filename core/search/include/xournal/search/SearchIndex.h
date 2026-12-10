#pragma once

// The library's full-text index: for every note its pages' typed texts, which page of its background PDF each page
// shows, its handwriting key and its pictures' key; the PDFs' texts by PDF; recognised handwriting and the text read in
// pictures by key (PageText.h). A note is read again only when its file changed (size, date); a PDF's text is extracted
// once per PDF; a page's handwriting and its pictures are recognised once per key - so after the first time, a search
// reads nothing but what changed.
//
// The index is a cache: it is stored in the app's Caches folder (never in the library, never synced) and an index
// that cannot be read is simply built again. Not thread-safe: the app keeps it on one serial queue.

#include <cstdint>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace xournal::search
{
    enum class Source : std::uint8_t { Text = 0, Pdf = 1, Handwriting = 2, Picture = 3 };

    /// What says a file changed: its size and modification time (nanoseconds since 1970).
    struct FileStamp
    {
        std::uint64_t size = 0;
        std::int64_t modified = 0;
        bool operator==(FileStamp const&) const = default;
    };

    struct IndexedPage
    {
        std::wstring text;      // typed texts
        int pdfPage = -1;       // the page of the note's PDF it shows (0-based), -1: none
        std::uint64_t ink = 0;      // handwriting key, 0: nothing written
        std::uint64_t pictures = 0; // pictures' key, 0: no picture
    };

    struct IndexedNote
    {
        FileStamp stamp;
        std::string pdf;        // key of its PDF's text (the app's: path, size, date), empty: none
        std::vector<IndexedPage> pages;
    };

    /// A page whose handwriting (source Handwriting) or pictures (source Picture) are not recognised yet.
    struct RecognitionTask
    {
        std::string note;
        int page = 0;
        Source source = Source::Handwriting;
        std::uint64_t key = 0;
    };

    /// A page of a PDF whose text layer is empty (a scan): its text is read from its picture once.
    struct ScanTask
    {
        std::string pdf;
        int page = 0;   // 0-based
    };

    struct SearchHit
    {
        std::string note;
        int page = 0;
        Source source = Source::Text;
        std::wstring context;   // the first match on the page from this source, with text around it
    };

    class SearchIndex
    {
    public:
        bool IsCurrent(std::string const& note, FileStamp stamp) const;
        void Update(std::string const& note, IndexedNote entry);
        void Remove(std::string const& note);
        /// Removes every note but these (the library as it is now).
        void Keep(std::set<std::string> const& notes);
        std::vector<std::string> Notes() const;

        /// PDFs notes show whose text is not extracted yet.
        std::vector<std::string> PdfsWithoutText() const;
        void StorePdfText(std::string const& pdf, std::vector<std::wstring> const& pages);

        /// Pages of PDFs that notes show with no text of their own (scans) and not read yet, in the notes' order, at most
        /// `limit`. Only pages a note shows: a PDF's other pages are never found anyway.
        std::vector<ScanTask> ScansToRead(size_t limit = SIZE_MAX) const;
        /// The text read from a scanned PDF page ("" when nothing legible): stored as the page's PDF text, not read
        /// again until the PDF changes (its key).
        void StoreScanText(std::string const& pdf, int page, std::wstring const& text);

        /// Pages to recognise, each key of each source once, in the notes' and pages' order (a page's handwriting before
        /// its pictures), at most `limit`.
        std::vector<RecognitionTask> ToRecognize(size_t limit = SIZE_MAX) const;
        /// Handwriting, pictures and scanned PDF pages still to read.
        size_t RecognitionPending() const;
        /// Whether a key's text is stored (handwriting or pictures).
        bool HasRecognized(Source source, std::uint64_t key) const;
        void StoreRecognized(Source source, std::uint64_t key, std::wstring const& text);

        /// Every page where the query occurs (one hit per page and source), notes in order, at most `limit`; with
        /// `note`, that note's only (the limit then counts its hits alone - the editor's search of the open note).
        std::vector<SearchHit> Find(std::wstring_view query, size_t limit = 500, std::string_view note = {}) const;

        /// Drops PDF texts and recognised texts no note refers to any more: the index stays as big as the library.
        void Prune();

        std::string Serialize() const;
        /// The stored index; an empty one when the data is not a complete index of this version.
        static SearchIndex Deserialize(std::string_view data);

    private:
        struct Text
        {
            std::wstring original;
            std::wstring folded; // FoldedText(original): kept so a query folds only itself
        };
        struct Note
        {
            FileStamp stamp;
            std::string pdf;
            std::vector<int> pdfPages;
            std::vector<std::uint64_t> ink;
            std::vector<std::uint64_t> pictures;
            std::vector<Text> texts;
        };
        using Recognized = std::unordered_map<std::uint64_t, Text>;

        static Text Make(std::wstring const& s);
        Recognized& Of(Source source) { return source == Source::Picture ? pictureText : handwriting; }
        Recognized const& Of(Source source) const { return source == Source::Picture ? pictureText : handwriting; }

        std::map<std::string, Note> notes;
        std::map<std::string, std::vector<Text>> pdfTexts;
        std::map<std::string, std::set<int>> pdfScansRead; // pages of a PDF whose text was read from their picture
        Recognized handwriting;
        Recognized pictureText;
    };
}
