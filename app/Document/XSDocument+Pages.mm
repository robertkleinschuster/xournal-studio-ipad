// XSDocument's page edits (the page navigator): insert, move, remove - each one undo step. A page goes with its slot
// (ink layer, identity), so a removed page comes back by undo exactly as it was, strokes and their undo steps included.
#import "XSDocument+Internal.h"

#include "xournal/model/PageEdits.h"

using namespace xournal;

@implementation XSDocument (Pages)

// Puts a page with its slot at index; the undo step takes it out again.
- (void)place:(std::shared_ptr<XoppPage>)page slot:(xs::PageSlotPtr)slot at:(NSInteger)index action:(NSString *)action {
    PageEdits::Insert(*_doc, (int)index, page);
    _slots.insert(_slots.begin() + index, slot);
    __weak XSDocument *weakSelf = self;
    uint64_t pageID = slot->id;
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:pageID];
        if (now != NSNotFound) [s takeOut:now action:action];
    }];
    [self.undoManager setActionName:action];
    [self pagesChangedShowing:index];
}

// Takes page index out (keeping page and slot for the undo step, which puts them back).
- (void)takeOut:(NSInteger)index action:(NSString *)action {
    auto page = PageEdits::Remove(*_doc, (int)index);
    auto slot = _slots[(size_t)index];
    _slots.erase(_slots.begin() + index);
    __weak XSDocument *weakSelf = self;
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        [weakSelf place:page slot:slot at:index action:action];
    }];
    [self.undoManager setActionName:action];
    [self pagesChangedShowing:MIN(index, self.pageCount - 1)];
}

- (void)insertNew:(std::shared_ptr<XoppPage>)page at:(NSInteger)index {
    if (index < 0 || index > self.pageCount) return;
    [self.undoManager beginUndoGrouping];
    [self place:page slot:[self slotFor:*page] at:index action:@"Seite einfügen"];
    [self.undoManager endUndoGrouping];
}

- (void)insertPage:(XSNewPage)kind like:(NSInteger)model at:(NSInteger)index {
    if (model < 0 || model >= self.pageCount) return;
    auto page = kind == XSNewPageSameRuling ? PageEdits::RulingCopy(*_doc, (int)model) : PageEdits::BlankPage(*_doc, (int)model);
    [self insertNew:page at:index];
}

- (void)insertPDFPage:(NSInteger)pdfPage at:(NSInteger)index {
    if (pdfPage < 0 || pdfPage >= self.pdfPageCount) return;
    CGPDFPageRef p = CGPDFDocumentGetPage(self.pdf, (size_t)pdfPage + 1);
    CGRect box = CGPDFPageGetBoxRect(p, kCGPDFCropBox);
    bool turned = CGPDFPageGetRotationAngle(p) % 180 != 0;
    double w = turned ? box.size.height : box.size.width, h = turned ? box.size.width : box.size.height;
    [self insertNew:XoppPage::CreatePdf(w, h, (int)pdfPage) at:index];
}

- (void)movePageFrom:(NSInteger)from to:(NSInteger)to {
    NSInteger count = self.pageCount;
    if (from == to || from < 0 || to < 0 || from >= count || to >= count) return;
    PageEdits::Move(*_doc, (int)from, (int)to);
    auto slot = _slots[(size_t)from];
    _slots.erase(_slots.begin() + from);
    _slots.insert(_slots.begin() + to, slot);
    __weak XSDocument *weakSelf = self;
    uint64_t pageID = slot->id;
    [self.undoManager beginUndoGrouping];
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:pageID];
        if (now != NSNotFound) [s movePageFrom:now to:from];
    }];
    [self.undoManager setActionName:@"Seite verschieben"];
    [self.undoManager endUndoGrouping];
    [self pagesChangedShowing:to];
}

- (BOOL)deletePage:(NSInteger)index {
    if (self.pageCount <= 1 || index < 0 || index >= self.pageCount) return NO;
    [self.undoManager beginUndoGrouping];
    [self takeOut:index action:@"Seite löschen"];
    [self.undoManager endUndoGrouping];
    return YES;
}

@end
