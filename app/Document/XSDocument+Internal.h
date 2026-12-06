// XSDocument's state, shared by its implementation files (XSDocument.mm: opening, ink, saving; +Pages: inserting,
// moving, removing pages; +Pictures: pictures). Objective-C++ only.
#import "XSDocument+Core.h"

#include "XSInkStore.h"

#include "xournal/model/XoppDocument.h"

#include <map>
#include <memory>
#include <vector>

namespace xs
{
    /// What the app keeps per page beside the model's XoppPage: its ink layer, its render list (null: to build), its
    /// identity and revision. Shared: an undo step keeps a removed page's slot with the page.
    struct PageSlot
    {
        std::unique_ptr<InkStore> ink;
        PageRenderPtr render;
        uint64_t id = 0;
        NSUInteger revision = 0;
    };
    using PageSlotPtr = std::shared_ptr<PageSlot>;
}

@interface XSDocument () {
  @package
    std::unique_ptr<xournal::XoppDocument> _doc;
    std::vector<xs::PageSlotPtr> _slots;                          // parallel to _doc->Pages()
    std::map<xournal::XmlElement const *, std::shared_ptr<xs::Picture>> _pictures;
    uint64_t _nextPageID;
}
/// A slot for a page of the model: its strokes go into a new ink layer, attached to the page.
- (xs::PageSlotPtr)slotFor:(xournal::XoppPage &)page;
/// The page's content changed (render list dropped, autosave, XSDocumentPageDidChange).
- (void)pageChanged:(NSInteger)index rect:(CGRect)rect added:(BOOL)added;
/// Pages were inserted, removed or moved (autosave, XSDocumentPagesDidChange).
- (void)pagesChangedShowing:(NSInteger)index;
@end
