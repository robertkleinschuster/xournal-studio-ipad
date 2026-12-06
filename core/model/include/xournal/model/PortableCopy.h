#pragma once

// A copy of a note that travels on its own (the share sheet, "In Dateien sichern"): the files it shows - the
// background PDF, picture backgrounds - are copied next to it into one folder and the document refers to those copies,
// so the shared .xopp and its PDF open together anywhere (Xournal++, the Windows app) without a path into this app.

#include "xournal/model/XoppDocument.h"

namespace xournal
{
    /// Points the document's attachments at copies in `folder` (each once, names kept; a second file of the same name
    /// gets " (2)"), and returns what the caller has to copy (source -> copy). Call on a document opened for the copy:
    /// it refers to the copies from then on. A missing file is left out (the copy refers to nothing, as the note did).
    AttachmentCopies MakePortable(XoppDocument& doc, std::filesystem::path const& folder);
}
