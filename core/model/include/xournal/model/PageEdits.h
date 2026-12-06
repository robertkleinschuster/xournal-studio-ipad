#pragma once

// The page navigator's edits on a document's page list: new pages (blank with the document's ruling, a copy of a
// page's ruling, a page of the background PDF), insert, remove (the page is returned whole, to be put back by undo),
// move. Pages are moved as they are - their elements, ink and references go with them; what refers to a position is
// written from the order at save time (only the first PDF page names the file, a picture "clone" names an earlier
// page), so a reordered document is written exactly as upstream would write it.

#include "xournal/model/XoppDocument.h"

#include <memory>

namespace xournal::PageEdits
{
    /// The background a blank page of this document gets: a copy of the last solid (ruled, plain, ...) background
    /// among its pages, as written (style, color, config); graph paper - the app's new-note page - when it has none.
    XmlElementPtr DocumentRuling(XoppDocument const& doc);

    /// An empty page of the size of page `like` with the document's ruling.
    std::shared_ptr<XoppPage> BlankPage(XoppDocument const& doc, int like);

    /// An empty page with the background of page `of` (its size; a PDF page shows the same PDF page, a picture
    /// background the same picture, a "clone" clones the same page).
    std::shared_ptr<XoppPage> RulingCopy(XoppDocument const& doc, int of);

    /// Inserts a page so that it becomes page `at` (0 ... page count).
    void Insert(XoppDocument& doc, int at, std::shared_ptr<XoppPage> page);

    /// Takes page `at` out and returns it (Insert puts it back). The last page of a document cannot be removed.
    std::shared_ptr<XoppPage> Remove(XoppDocument& doc, int at);

    /// Moves page `from` so that it becomes page `to` (both 0-based indices of the list before/after the move).
    void Move(XoppDocument& doc, int from, int to);
}
