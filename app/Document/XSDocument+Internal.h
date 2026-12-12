// XSDocument's state, shared by its implementation files (XSDocument.mm: opening, ink, saving; +Pages: inserting,
// moving, removing pages; +Pictures: pictures; +Editing: the editor's tools). Objective-C++ only.
#import "XSDocument+Core.h"

#include "xournal/model/InkStore.h"
#include "xournal/model/XoppDocument.h"

#include <map>
#include <memory>
#include <vector>

namespace xs
{
    /// What the app keeps per page beside the model's XoppPage: its ink layer, its render list (null: to build), its
    /// identity and revision, what its tiles leave out (a lifted selection, a text being edited). Shared: an undo step
    /// keeps a removed page's slot with the page.
    struct PageSlot
    {
        std::unique_ptr<xournal::InkStore> ink;
        PageRenderPtr render;
        uint64_t id = 0;
        NSUInteger revision = 0;
        xournal::Selection hidden;
    };
    using PageSlotPtr = std::shared_ptr<PageSlot>;

    /// A decoded picture of an element (the element checked on use: a freed element's address may be reused).
    struct CachedPicture
    {
        std::weak_ptr<xournal::XmlElement> element;
        std::shared_ptr<Picture> picture;
    };
}

@interface XSDocument () {
  @package
    std::unique_ptr<xournal::XoppDocument> _doc;
    std::vector<xs::PageSlotPtr> _slots;                          // parallel to _doc->Pages()
    std::map<xournal::XmlElement const *, xs::CachedPicture> _pictures;
    uint64_t _nextPageID;
}
/// A slot for a page of the model: its strokes go into a new ink layer, attached to the page.
- (xs::PageSlotPtr)slotFor:(xournal::XoppPage &)page;
/// The page's content changed (render list dropped, autosave, XSDocumentPageDidChange); `added`: only a stroke was
/// added on top.
- (void)pageChanged:(NSInteger)index rect:(CGRect)rect added:(BOOL)added;
/// Only what is shown changed (hidden or shown again), not the document: no autosave, no new revision.
- (void)displayChanged:(NSInteger)index rect:(CGRect)rect;
/// Pages were inserted, removed or moved (autosave, XSDocumentPagesDidChange).
- (void)pagesChangedShowing:(NSInteger)index;

/// Reads the background PDF again (pages were appended to it); with a url, the note takes that PDF first (it had none).
- (void)adoptPdf:(NSURL *)url;

- (xournal::XoppPage &)xoppPage:(NSInteger)index;
- (xournal::InkStore &)inkOfPage:(NSInteger)index;
/// The core's editor of a page (a light object: made per call).
- (xournal::PageEditor)editorOfPage:(NSInteger)index;
@end

@interface XSDocument (Editing)
/// One named undo step, explicitly grouped outside undo/redo (the editor does not group by event).
- (void)registerStep:(void (^)(XSDocument *target))handler name:(NSString *)name;
/// Undo: applying `swap` (the core's PageEditor) undoes the last change of the page; its inverse becomes the redo, and
/// so on. The step names the page by its identity (pages may move in between).
- (void)registerSwap:(xournal::PageSwap)swap page:(NSInteger)index name:(NSString *)name;
@end

/// Page rectangles between the core and Core Graphics.
static inline CGRect XSCGRect(xournal::Rect r) { return CGRectMake(r.x, r.y, r.width, r.height); }
