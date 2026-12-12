#import "XSDocument+Internal.h"
#import "XSColorPalette+Core.h"
#include "XSPageRenderer.h"
#import "XSDiagnostics.h"

#include "xournal/base/Error.h"
#include "xournal/base/Text.h"
#include "xournal/io/DocumentFile.h"
#include "xournal/model/DocumentNames.h"
#include "xournal/model/Snapshot.h"
#include "xournal/model/Strokes.h"
#include "xournal/model/ToolGeometry.h"
#include "xournal/model/XoppDocument.h"
#include "xournal/model/XoppFormat.h"

#import <ImageIO/ImageIO.h>
#import <UIKit/UIKit.h>

#include <algorithm>
#include <map>
#include <memory>

NSNotificationName const XSDocumentPageDidChange = @"XSDocumentPageDidChange";
NSString *const XSPageKey = @"page", *const XSRectKey = @"rect", *const XSAddedKey = @"added";
NSNotificationName const XSDocumentPagesDidChange = @"XSDocumentPagesDidChange";
NSNotificationName const XSDocumentChangedOutside = @"XSDocumentChangedOutside";

static const NSTimeInterval kAutosaveDelay = 2;

using namespace xournal;

static NSError *ErrorFrom(std::exception const &e) {
    return [NSError errorWithDomain:@"XournalStudio" code:1
                           userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:e.what()] ?: @"Fehler"}];
}

static std::filesystem::path PathOf(NSURL *url) { return std::filesystem::path(url.fileSystemRepresentation); }

// Decodes a picture element's data (xs::DecodePicture: PNG/JPEG through ImageIO; a <teximage>'s one-page PDF).
static std::shared_ptr<xs::Picture> Decode(XmlElement const &e) { return xs::DecodePicture(XoppImage::GetData(e)); }

@implementation XSDocument {
    CGPDFDocumentRef _pdf;
    NSUndoManager *_undoManager;
    BOOL _watching;                                                // registered as the file's presenter                                   // made on first use (-undoManager)
    NSUInteger _changes, _saved;                                   // change counter, the one last saved
    dispatch_queue_t _writer;
    NSTimer *_autosave;
    NSInteger _holds;                                              // syncs holding the saves
    NSMutableArray<void (^)(BOOL)> *_deferred;                     // saves asked for while held
    BOOL _saveDeferred, _abandoned;
}

+ (nullable instancetype)openURL:(NSURL *)url error:(NSError **)error {
    // read coordinated: in an opened folder of another provider (iCloud Drive, ...) that brings the file to the device
    // first; its PDF likewise
    __block std::unique_ptr<XoppDocument> doc;
    __block NSError *failed = nil;
    NSError *coordination = nil;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:url options:0 error:&coordination byAccessor:^(NSURL *readable) {
        try {
            doc = io::DocumentFile::Load(PathOf(readable));
        } catch (std::exception const &e) {
            failed = ErrorFrom(e);
        }
    }];
    if (!doc) {
        if (error) *error = failed ?: coordination;
        return nil;
    }
    if (doc->PdfPath()) {
        NSURL *pdf = [NSURL fileURLWithPath:[NSString stringWithUTF8String:doc->PdfPath()->c_str()]];
        [coordinator coordinateReadingItemAtURL:pdf options:NSFileCoordinatorReadingWithoutChanges error:nil byAccessor:^(NSURL *u) {}];
    }
    return [[self alloc] initWithDocument:std::move(doc) url:url];
}

+ (void)openURL:(NSURL *)url done:(void (^)(XSDocument *, NSError *))done {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        XSDocument *doc = [self openURL:url error:&error];   // the undo manager is made on the main thread, when asked
        dispatch_async(dispatch_get_main_queue(), ^{ done(doc, error); });
    });
}

+ (BOOL)write:(XoppDocument &)doc to:(NSURL *)url error:(NSError **)error {
    try {
        XSSetDefaultPalette(doc.Root());
        io::DocumentFile::Save(doc, PathOf(url));
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e);
        return NO;
    }
}

+ (BOOL)createNoteAt:(NSURL *)url error:(NSError **)error {
    auto doc = XoppDocument::CreateNew();
    return [self write:*doc to:url error:error];
}

+ (BOOL)createNoteAt:(NSURL *)url forPDF:(NSURL *)pdf error:(NSError **)error {
    CGPDFDocumentRef p = CGPDFDocumentCreateWithURL((__bridge CFURLRef)pdf);
    if (!p || CGPDFDocumentGetNumberOfPages(p) == 0) {
        if (p) CGPDFDocumentRelease(p);
        if (error) *error = [NSError errorWithDomain:@"XournalStudio" code:2
                                            userInfo:@{NSLocalizedDescriptionKey: @"Die PDF-Datei lässt sich nicht lesen."}];
        return NO;
    }
    std::vector<xournal::Size> sizes;
    for (size_t i = 1; i <= CGPDFDocumentGetNumberOfPages(p); i++) {
        CGPDFPageRef page = CGPDFDocumentGetPage(p, i);
        CGRect box = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
        int rotation = CGPDFPageGetRotationAngle(page);
        bool turned = rotation % 180 != 0;
        sizes.push_back({turned ? box.size.height : box.size.width, turned ? box.size.width : box.size.height});
    }
    CGPDFDocumentRelease(p);
    auto doc = XoppDocument::FromPdf(PathOf(pdf), sizes);
    return [self write:*doc to:url error:error];
}

+ (NSString *)defaultName {
    return [NSString stringWithUTF8String:ToUtf8(DocumentNames::DefaultName(DateTime::Now())).c_str()];
}

- (instancetype)initWithDocument:(std::unique_ptr<XoppDocument>)doc url:(NSURL *)url {
    if ((self = [super init])) {
        _doc = std::move(doc);
        _url = url;
        _writer = dispatch_queue_create("xournal.save", DISPATCH_QUEUE_SERIAL);
        _nextPageID = 1;
        for (auto const &page : _doc->Pages()) _slots.push_back([self slotFor:*page]);
        if (_doc->PdfPath()) _pdf = xs::OpenPdfForDrawing(PathOf(self.pdfURL));   // its annotations drawn in
    }
    return self;
}

- (void)dealloc {
    [_autosave invalidate];
    if (_pdf) CGPDFDocumentRelease(_pdf);
    for (auto const &page : _doc->Pages()) if (page->Ink().IsAttached()) page->Ink().Detach();
}

// The page's strokes that can be ink go into its store; PageInk keeps their elements for writing back.
- (xs::PageSlotPtr)slotFor:(XoppPage &)page {
    auto slot = std::make_shared<xs::PageSlot>();
    slot->ink = std::make_unique<InkStore>();
    slot->id = _nextPageID++;
    std::vector<std::pair<StrokeId, XmlElementPtr>> attached;
    for (auto &record : page.Ink().ReadStrokes()) {
        attached.push_back({slot->ink->AddFromElement(std::move(record.ink), *record.element), record.element});
    }
    page.Ink().Attach(*slot->ink, attached);
    return slot;
}

#pragma mark - Watching the file

- (void)watchFile {
    if (_watching) return;
    _watching = YES;
    [NSFileCoordinator addFilePresenter:self];
}

- (void)stopWatchingFile {
    if (!_watching) return;
    _watching = NO;
    [NSFileCoordinator removeFilePresenter:self];
}

- (NSURL *)presentedItemURL { return _url; }
- (NSOperationQueue *)presentedItemOperationQueue { return NSOperationQueue.mainQueue; }

// Another app wrote the file (own saves are coordinated with this presenter and do not come here).
- (void)presentedItemDidChange {
    if (!_watching || _abandoned) return;
    [NSNotificationCenter.defaultCenter postNotificationName:XSDocumentChangedOutside object:self];
}

- (void)presentedItemDidMoveToURL:(NSURL *)newURL { _url = newURL; }

// Made on first use, on the main thread where it is used (the document may be opened on another one).
- (NSUndoManager *)undoManager {
    if (!_undoManager) {
        _undoManager = [NSUndoManager new];
        _undoManager.levelsOfUndo = 200;
    }
    return _undoManager;
}

- (NSInteger)pageCount { return (NSInteger)_doc->Pages().size(); }
- (CGPDFDocumentRef)pdf { return _pdf; }
- (NSInteger)pdfPageCount { return _pdf ? (NSInteger)CGPDFDocumentGetNumberOfPages(_pdf) : 0; }
- (BOOL)hasUnsavedChanges { return _changes != _saved; }

- (void)adoptPdf:(NSURL *)url {
    if (url) _doc->MovePdf(PathOf(url));
    if (_pdf) CGPDFDocumentRelease(_pdf);   // tiles being drawn hold their own reference
    _pdf = _doc->PdfPath() ? xs::OpenPdfForDrawing(PathOf(self.pdfURL)) : nullptr;
}

- (NSURL *)pdfURL {
    if (!_doc->PdfPath()) return nil;
    return [NSURL fileURLWithPath:[NSString stringWithUTF8String:_doc->PdfPath()->c_str()]];
}

- (NSInteger)pdfPageOfPage:(NSInteger)index {
    auto const &page = *_doc->Pages().at((size_t)index);
    return page.IsPdf() ? page.PdfPageIndex() : -1;
}

- (NSInteger)pageShowingPdfPage:(NSInteger)pdfPage {
    auto const &pages = _doc->Pages();
    for (size_t i = 0; i < pages.size(); i++) if (pages[i]->IsPdf() && pages[i]->PdfPageIndex() == pdfPage) return (NSInteger)i;
    return NSNotFound;
}

- (CGSize)sizeOfPage:(NSInteger)index {
    auto const &p = _doc->Pages().at((size_t)index);
    return CGSizeMake(p->Width(), p->Height());
}

- (uint64_t)idOfPage:(NSInteger)index { return _slots.at((size_t)index)->id; }
- (NSUInteger)revisionOfPage:(NSInteger)index { return _slots.at((size_t)index)->revision; }

- (NSInteger)indexOfPageID:(uint64_t)pageID {
    for (size_t i = 0; i < _slots.size(); i++) if (_slots[i]->id == pageID) return (NSInteger)i;
    return NSNotFound;
}

#pragma mark - Rendering

- (xs::PageRenderPtr)renderOfPage:(NSInteger)index {
    auto &slot = *_slots.at((size_t)index);
    if (slot.render) return slot.render;
    XoppPage &page = *_doc->Pages()[(size_t)index];
    auto r = std::make_shared<xs::PageRender>();
    r->width = page.Width(), r->height = page.Height();
    r->paper = page.BackgroundColor();
    if (page.IsPdf()) r->pdfPage = page.PdfPageIndex();
    else if (!page.IsImageBackground())
        r->rulings = BackgroundRuling::For(page.Style(), page.BackgroundConfig(), r->paper, r->width, r->height);
    for (auto const &e : page.DrawnStrokes()) {            // strokes ink can't hold (filled, dashed, ...), from the file
        if (auto shape = Strokes::ReadShape(*e)) r->strokes.push_back(*shape);
    }
    [self addContentOf:index to:*r only:nullptr except:slot.hidden.Empty() ? nullptr : &slot.hidden];
    slot.render = r;
    return r;
}

- (xs::PageRenderPtr)renderOfSelection:(Selection const &)selection onPage:(NSInteger)index {
    XoppPage &page = *_doc->Pages().at((size_t)index);
    auto r = std::make_shared<xs::PageRender>();
    r->width = page.Width(), r->height = page.Height();
    [self addContentOf:index to:*r only:&selection except:nullptr];
    return r;
}

static bool Holds(Selection const *s, StrokeId id) {
    return std::find(s->strokes.begin(), s->strokes.end(), id) != s->strokes.end();
}
static bool Holds(Selection const *s, XmlElementPtr const &e) {
    return std::find(s->items.begin(), s->items.end(), e) != s->items.end();
}

// The decoded picture of an element, cached while the element lives.
- (std::shared_ptr<xs::Picture>)pictureOf:(XmlElementPtr const &)e {
    std::erase_if(_pictures, [](auto const &entry) { return entry.second.element.expired(); });
    auto &cached = _pictures[e.get()];
    if (!cached.picture || cached.element.lock() != e) cached = {e, Decode(*e)};
    return cached.picture;
}

// Pictures, ink and texts, bottom to top: all of them, `only` those of a selection, or all `except` one.
- (void)addContentOf:(NSInteger)index to:(xs::PageRender &)r only:(Selection const *)only except:(Selection const *)except {
    XoppPage &page = *_doc->Pages()[(size_t)index];
    for (auto const &e : page.Images().List()) {
        if ((only && !Holds(only, e)) || (except && Holds(except, e))) continue;
        r.pictures.push_back({[self pictureOf:e], XoppImage::GetPlacement(*e), XoppImage::GetBounds(*e)});
    }
    auto const &store = *_slots[(size_t)index]->ink;
    for (StrokeId id : store.Order()) {
        if ((only && !Holds(only, id)) || (except && Holds(except, id))) continue;
        r.strokes.push_back(store.Get(id).shape);
    }
    for (auto const &e : page.Texts()) {
        if ((only && !Holds(only, e)) || (except && Holds(except, e))) continue;
        r.texts.push_back(XoppText::Read(*e));
    }
}

- (void)releaseRenderOfPage:(NSInteger)index { _slots.at((size_t)index)->render = nullptr; }

- (void)pageChanged:(NSInteger)index rect:(CGRect)rect added:(BOOL)added {
    auto &slot = *_slots.at((size_t)index);
    slot.render = nullptr;
    slot.revision++;
    _changes++;
    [self scheduleAutosave];
    [[NSNotificationCenter defaultCenter] postNotificationName:XSDocumentPageDidChange object:self
        userInfo:@{XSPageKey: @(index), XSRectKey: [NSValue valueWithCGRect:rect], XSAddedKey: @(added)}];
}

- (void)displayChanged:(NSInteger)index rect:(CGRect)rect {
    _slots.at((size_t)index)->render = nullptr;
    [[NSNotificationCenter defaultCenter] postNotificationName:XSDocumentPageDidChange object:self
        userInfo:@{XSPageKey: @(index), XSRectKey: [NSValue valueWithCGRect:rect], XSAddedKey: @NO}];
}

- (XoppPage &)xoppPage:(NSInteger)index { return *_doc->Pages().at((size_t)index); }
- (InkStore &)inkOfPage:(NSInteger)index { return *_slots.at((size_t)index)->ink; }
- (PageEditor)editorOfPage:(NSInteger)index { return PageEditor([self xoppPage:index], [self inkOfPage:index]); }

- (void)hide:(Selection const &)selection onPage:(NSInteger)index {
    _slots.at((size_t)index)->hidden = selection;
    [self displayChanged:index rect:XSCGRect([self boundsOfSelection:selection onPage:index])];
}

- (void)unhidePage:(NSInteger)index {
    if (index < 0 || index >= self.pageCount) return;
    auto &slot = *_slots[(size_t)index];
    if (slot.hidden.Empty()) return;
    Selection was = std::move(slot.hidden);
    slot.hidden = {};
    [self displayChanged:index rect:XSCGRect([self boundsOfSelection:was onPage:index])];
}

- (void)pagesChangedShowing:(NSInteger)index {
    _changes++;
    [self scheduleAutosave];
    [[NSNotificationCenter defaultCenter] postNotificationName:XSDocumentPagesDidChange object:self userInfo:@{XSPageKey: @(index)}];
}

#pragma mark - Editing
// Undo steps name their page by its identity: pages may have moved, been inserted or removed in between (the step
// that removed a page is undone before any step on it, so the page is there again when it runs). The tools' edits:
// XSDocument+Editing.mm.

- (std::optional<StrokeId>)addStroke:(StrokeInk const &)ink toPage:(NSInteger)index {
    auto &store = *_slots.at((size_t)index)->ink;
    auto id = store.AddNew(ink);
    if (!id) return std::nullopt;
    [self registerSwap:PageSwap{{*id}, {}, {}, {}} page:index name:@"Strich"];
    [self pageChanged:index rect:XSCGRect(store.Get(*id).bounds) added:YES];
    return id;
}

- (std::optional<StrokeId>)addStroke:(StrokeInk const &)ink recognizedAs:(StrokeInk const &)shape
                             joining:(std::vector<StrokeId> const &)joined toPage:(NSInteger)index {
    auto &store = *_slots.at((size_t)index)->ink;
    auto id = store.AddNew(ink);
    if (!id) return std::nullopt;
    [self registerSwap:PageSwap{{*id}, {}, {}, {}} page:index name:@"Strich"];
    xournal::Rect area = store.Get(*id).bounds;
    std::vector<StrokeId> replaced = joined;
    replaced.push_back(*id);
    auto undo = [self editorOfPage:index].ReplaceStrokes(replaced, shape);
    std::optional<StrokeId> written;
    if (undo) {
        written = undo->removeStrokes.front();
        area = Union(area, store.Get(*written).bounds);
        for (auto const &old : undo->restoreStrokes) area = Union(area, old.entry.bounds);
        [self registerSwap:std::move(*undo) page:index name:@"Formerkennung"];
    }
    [self pageChanged:index rect:XSCGRect(area) added:NO];   // the drawn stroke never reached the tiles
    return written;
}

#pragma mark - Saving

- (XSColorPalette *)colorPalette { return XSAppPalette(ReadColorPalette(_doc->Root())); }

- (void)setColorPalette:(XSColorPalette *)palette {
    if (!WriteColorPalette(_doc->Root(), XSCorePalette(palette))) return;
    _changes++;
    [self scheduleAutosave];
}

- (void)setURL:(NSURL *)url { _url = url; }

- (void)scheduleAutosave {
    [_autosave invalidate];
    __weak XSDocument *weakSelf = self;
    _autosave = [NSTimer scheduledTimerWithTimeInterval:kAutosaveDelay repeats:NO block:^(NSTimer *t) {
        [weakSelf saveWithCompletion:nil];
    }];
}

- (void)saveWithCompletion:(void (^)(BOOL))completion {
    [_autosave invalidate];
    _autosave = nil;
    if (_abandoned) {
        if (completion) completion(YES);
        return;
    }
    if (_holds > 0) {   // a sync is reading the workspace: written when it ends (XSSyncCenter)
        _saveDeferred = YES;
        if (completion) [_deferred ?: (_deferred = [NSMutableArray new]) addObject:[completion copy]];
        return;
    }
    [self writeNow:completion];
}

- (void)holdForSync:(void (^)(void))ready {
    _holds++;
    void (^queued)(void) = [ready copy];
    [self writeNow:^(BOOL ok) {
        // after every write queued before (the writer is serial)
        dispatch_async(self->_writer, ^{ dispatch_async(dispatch_get_main_queue(), queued); });
    }];
}

- (void)holdSaves { _holds++; }

- (void)releaseSyncHold {
    if (_holds > 0) _holds--;
    if (_holds > 0 || !_saveDeferred) return;
    _saveDeferred = NO;
    NSArray *completions = _deferred;
    _deferred = nil;
    [self saveWithCompletion:^(BOOL ok) { for (void (^c)(BOOL) in completions) c(ok); }];
}

- (void)abandonChangesForSync {
    _abandoned = YES;
    _saved = _changes;
    [_autosave invalidate];
    _autosave = nil;
    _holds = 0;
    _saveDeferred = NO;
    NSArray *completions = _deferred;
    _deferred = nil;
    for (void (^c)(BOOL) in completions) c(YES);
}

- (BOOL)writeCopyTo:(NSURL *)url error:(NSError **)error {
    try {
        auto snapshot = TakeSnapshot(*_doc, PathOf(url));
        io::DocumentFile::Write(*snapshot, PathOf(url));
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e);
        return NO;
    }
}

// Snapshot on the main thread, written on the serial writer, coordinated with the Files app.
- (void)writeNow:(void (^)(BOOL))completion {
    if (_changes == _saved) {
        if (completion) completion(YES);
        return;
    }
    NSUInteger generation = _changes;
    std::shared_ptr<XmlElement> snapshot;
    std::filesystem::path path = PathOf(_url);
    try {
        snapshot = TakeSnapshot(*_doc, path);       // reads the ink: here, on the main thread
    } catch (std::exception const &e) {
        XSLogError([NSString stringWithFormat:@"save: snapshot failed: %s", e.what()]);
        if (completion) completion(NO);
        return;
    }
    NSURL *url = _url;
    __weak XSDocument *weakSelf = self;
    XSDocument *watching = _watching ? self : nil;   // its own write is no change from outside
    dispatch_async(_writer, ^{
        __block BOOL ok = NO;
        NSError *coordinationError = nil;
        [[[NSFileCoordinator alloc] initWithFilePresenter:watching] coordinateWritingItemAtURL:url
            options:NSFileCoordinatorWritingForReplacing error:&coordinationError byAccessor:^(NSURL *target) {
            try {
                io::DocumentFile::Write(*snapshot, PathOf(target));
                ok = YES;
            } catch (std::exception const &e) {
                XSLogError([NSString stringWithFormat:@"save %@: %s", target.lastPathComponent, e.what()]);
            }
        }];
        if (coordinationError) XSLogError([NSString stringWithFormat:@"save: %@", coordinationError]);
        dispatch_async(dispatch_get_main_queue(), ^{
            XSDocument *s = weakSelf;
            if (ok && s && s->_saved < generation) s->_saved = generation;
            if (completion) completion(ok);
        });
    });
}

@end
