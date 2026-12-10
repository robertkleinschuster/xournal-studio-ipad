// XSDocument's page edits (the page navigator): insert (also pages of another PDF or note), move, remove - each one undo
// step. A page goes with its slot
// (ink layer, identity), so a removed page comes back by undo exactly as it was, strokes and their undo steps included.
#import "XSDocument+Internal.h"

#import "XSSyncCenter.h"

#include "xournal/base/Text.h"
#include "xournal/io/DocumentFile.h"
#include "xournal/model/CopyPages.h"
#include "xournal/model/PageEdits.h"

#import <PDFKit/PDFKit.h>

#include <algorithm>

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

- (NSString *)paperOfPage:(NSInteger)index {
    if (index < 0 || index >= self.pageCount) return nil;
    XoppPage &page = [self xoppPage:index];
    if (page.IsPdf() || page.IsImageBackground()) return nil;
    return [NSString stringWithUTF8String:ToUtf8(page.Background().AttributeOr(L"style", L"plain")).c_str()];
}

- (BOOL)setPaper:(NSString *)style ofPage:(NSInteger)index {
    NSString *old = [self paperOfPage:index];
    if (!old || [old isEqualToString:style]) return NO;
    XoppPage &page = [self xoppPage:index];
    page.Background().SetAttribute(L"style", FromUtf8(style.UTF8String));
    __weak XSDocument *weakSelf = self;
    uint64_t pageID = _slots[(size_t)index]->id;
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:pageID];
        if (now != NSNotFound) [s setPaper:old ofPage:now];
    }];
    [self.undoManager setActionName:@"Hintergrund"];
    [self pageChanged:index rect:CGRectMake(0, 0, page.Width(), page.Height()) added:NO];
    return YES;
}

- (void)insertPDFPage:(NSInteger)pdfPage at:(NSInteger)index {
    if (pdfPage < 0 || pdfPage >= self.pdfPageCount) return;
    CGPDFPageRef p = CGPDFDocumentGetPage(self.pdf, (size_t)pdfPage + 1);
    CGRect box = CGPDFPageGetBoxRect(p, kCGPDFCropBox);
    bool turned = CGPDFPageGetRotationAngle(p) % 180 != 0;
    double w = turned ? box.size.height : box.size.width, h = turned ? box.size.width : box.size.height;
    [self insertNew:XoppPage::CreatePdf(w, h, (int)pdfPage) at:index];
}

#pragma mark - Pages of another PDF or note

static BOOL SameFile(NSURL *a, NSURL *b) {
    return a && b && [a.URLByStandardizingPath.URLByResolvingSymlinksInPath.path
                         isEqualToString:b.URLByStandardizingPath.URLByResolvingSymlinksInPath.path];
}

static CGSize SizeOfPdfPage(CGPDFDocumentRef pdf, NSInteger index) {
    CGPDFPageRef p = CGPDFDocumentGetPage(pdf, (size_t)index + 1);
    CGRect box = CGPDFPageGetBoxRect(p, kCGPDFCropBox);
    bool turned = CGPDFPageGetRotationAngle(p) % 180 != 0;
    return turned ? CGSizeMake(box.size.height, box.size.width) : box.size;
}

// Appends pages of `from` to the end of the PDF at `to` (written next to it, then replacing it, coordinated with the
// Files app); the index the first appended page has, or -1 with `error`.
static NSInteger AppendPdfPages(NSURL *to, NSURL *from, std::vector<int> const &pages, NSString **error) {
    PDFDocument *target = [[PDFDocument alloc] initWithURL:to], *source = [[PDFDocument alloc] initWithURL:from];
    if (!target || target.isLocked) { *error = @"Das PDF der Notiz lässt sich nicht lesen."; return -1; }
    if (!source || source.isLocked) { *error = @"Das PDF der Seiten lässt sich nicht lesen."; return -1; }
    NSInteger first = (NSInteger)target.pageCount;
    for (int p : pages) {
        PDFPage *page = p >= 0 && p < (int)source.pageCount ? [[source pageAtIndex:(NSUInteger)p] copy] : nil;
        if (!page) { *error = @"Eine PDF-Seite fehlt."; return -1; }
        [target insertPage:page atIndex:target.pageCount];
    }
    __block BOOL written = NO;
    NSError *coordination = nil;
    [[[NSFileCoordinator alloc] initWithFilePresenter:nil] coordinateWritingItemAtURL:to options:NSFileCoordinatorWritingForReplacing
                                                                                error:&coordination byAccessor:^(NSURL *url) {
        NSURL *temp = [url.URLByDeletingLastPathComponent URLByAppendingPathComponent:[@"." stringByAppendingString:
                          [url.lastPathComponent stringByAppendingString:@".neu"]]];
        written = [target writeToURL:temp] &&
                  [NSFileManager.defaultManager replaceItemAtURL:url withItemAtURL:temp backupItemName:nil options:0
                                                resultingItemURL:nil error:nil];
        [NSFileManager.defaultManager removeItemAtURL:temp error:nil];
    }];
    if (!written) { *error = @"Das PDF der Notiz konnte nicht geschrieben werden."; return -1; }
    return first;
}

- (void)insertPagesOf:(NSURL *)sourceURL pages:(NSArray<NSNumber *> *)chosenPages at:(NSInteger)index
                 done:(void (^)(NSString *))done {
    if (index < 0 || index > self.pageCount || !chosenPages.count) return done(nil);
    std::vector<int> chosen;
    for (NSNumber *n in chosenPages) chosen.push_back(n.intValue);
    // the source: a note (its pages and the PDF its PDF pages come from) or a PDF
    std::shared_ptr<XoppDocument> note;
    NSURL *sourcePdf = nil;
    std::vector<CGSize> pdfSizes;
    if ([sourceURL.pathExtension.lowercaseString isEqualToString:@"xopp"]) {
        try {
            note = io::DocumentFile::Load(std::filesystem::path(sourceURL.fileSystemRepresentation));
        } catch (std::exception const &e) {
            return done([NSString stringWithFormat:@"%@ lässt sich nicht lesen: %s", sourceURL.lastPathComponent, e.what()]);
        }
        for (int p : chosen) if (p < 0 || p >= (int)note->Pages().size()) return done(@"Eine Seite fehlt.");
        if (note->PdfPath()) sourcePdf = [NSURL fileURLWithPath:[NSString stringWithUTF8String:note->PdfPath()->c_str()]];
    } else {
        sourcePdf = sourceURL;
        CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)sourceURL);
        size_t count = pdf ? CGPDFDocumentGetNumberOfPages(pdf) : 0;
        for (int p : chosen) {
            if (p < 0 || (size_t)p >= count) {
                if (pdf) CGPDFDocumentRelease(pdf);
                return done(@"Das PDF lässt sich nicht lesen.");
            }
            pdfSizes.push_back(SizeOfPdfPage(pdf, p));
        }
        CGPDFDocumentRelease(pdf);
    }
    std::vector<int> needed = note ? note->PdfPagesOf(chosen) : chosen;
    auto identity = [](int p) { return p; };
    __weak XSDocument *weakSelf = self;
    auto finish = [weakSelf, note, chosen, pdfSizes, index, done](std::function<int(int)> pageOf) {
        XSDocument *s = weakSelf;
        if (!s) return;
        std::vector<std::shared_ptr<XoppPage>> pages;
        if (note) pages = CopyPages(*note, chosen, pageOf);
        else for (size_t i = 0; i < chosen.size(); i++)
            pages.push_back(XoppPage::CreatePdf(pdfSizes[i].width, pdfSizes[i].height, pageOf(chosen[i])));
        NSInteger at = MIN(index, s.pageCount);
        [s.undoManager beginUndoGrouping];
        for (size_t i = 0; i < pages.size(); i++)
            [s place:pages[i] slot:[s slotFor:*pages[i]] at:at + (NSInteger)i action:@"Seiten einfügen"];
        [s.undoManager endUndoGrouping];
        [s pagesChangedShowing:at];
        done(nil);
    };
    if (needed.empty() || (sourcePdf && SameFile(sourcePdf, self.pdfURL))) return finish(identity);
    if (!sourcePdf || ![NSFileManager.defaultManager fileExistsAtPath:sourcePdf.path])
        return done([NSString stringWithFormat:@"Das PDF der Seiten fehlt (%@).", sourcePdf.lastPathComponent ?: sourceURL.lastPathComponent]);
    if (!self.pdfURL) {
        [self adoptPdf:sourcePdf];   // the note takes the source's PDF as its PDF
        return finish(identity);
    }
    // appending writes the note's PDF, which git may be working on: between syncs
    NSURL *target = self.pdfURL;
    [XSSyncCenter.shared performBetweenSyncs:^{
        NSString *error = nil;
        NSInteger first = AppendPdfPages(target, sourcePdf, needed, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            XSDocument *s = weakSelf;
            if (!s) return;
            if (first < 0) return done(error);
            [s adoptPdf:nil];
            finish([needed, first](int p) {
                return (int)first + (int)(std::find(needed.begin(), needed.end(), p) - needed.begin());
            });
        });
    }];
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
