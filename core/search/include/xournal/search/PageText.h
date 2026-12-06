#pragma once

// What full-text search reads from a page of a note: its typed texts (<text>, <link>), a key of its handwriting - a
// hash of the strokes that are written (not highlighters) with the page's size - and a key of its pictures - a hash of
// the <image> elements' data in drawing order (where a picture lies does not change what it shows). A page whose
// writing or pictures did not change is never recognised again, whatever happens to the file around it (renamed, moved,
// other pages edited).

#include "xournal/model/XoppDocument.h"
#include "xournal/search/SearchIndex.h"

#include <cstdint>
#include <string>

namespace xournal::search
{
    /// Raised when the way pages are recognised changes: every key changes with it, old results are not used.
    constexpr std::uint32_t RecognitionVersion = 1;
    /// The same for reading pictures.
    constexpr std::uint32_t PictureRecognitionVersion = 1;

    /// The page's typed texts, one per line, bottom layer first.
    std::wstring TypedText(XoppPage const& page);

    /// The handwriting's key, 0 when the page has no written stroke (nothing to recognise). Reads the page's elements:
    /// call on a page without view (a document opened for indexing).
    std::uint64_t InkKey(XoppPage const& page);

    /// The pictures' key, 0 when the page has no <image> (<teximage>s are typed formulas or copied PDF areas: not
    /// read). Reads the page's elements, as InkKey.
    std::uint64_t PictureKey(XoppPage const& page);

    /// A note's entry for the index: every page's texts, PDF page, handwriting and pictures' keys (a document opened for
    /// this).
    IndexedNote IndexNote(XoppDocument const& doc, FileStamp stamp, std::string pdfKey);
}
