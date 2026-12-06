#import "XSDocument+Internal.h"

#include "xournal/base/Error.h"
#include "xournal/base/Text.h"
#include "xournal/io/DocumentFile.h"
#include "xournal/model/DocumentNames.h"
#include "xournal/model/Snapshot.h"
#include "xournal/model/Strokes.h"
#include "xournal/model/XoppDocument.h"
#include "xournal/model/XoppFormat.h"

#import <ImageIO/ImageIO.h>
#import <UIKit/UIKit.h>

#include <map>
#include <memory>

NSNotificationName const XSDocumentPageDidChange = @"XSDocumentPageDidChange";
NSString *const XSPageKey = @"page", *const XSRectKey = @"rect", *const XSAddedKey = @"added";
NSNotificationName const XSDocumentPagesDidChange = @"XSDocumentPagesDidChange";

static const NSTimeInterval kAutosaveDelay = 2;

using namespace xournal;

static NSError *ErrorFrom(std::exception const &e) {
    return [NSError errorWithDomain:@"XournalStudio" code:1
                           userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:e.what()] ?: @"Fehler"}];
}

static std::filesystem::path PathOf(NSURL *url) { return std::filesystem::path(url.fileSystemRepresentation); }

// An erased stroke, for undo: its entry and its place in the drawing order.
struct XSRemoved {
    StrokeId id;
    xs::InkStore::Entry entry;
    size_t index;
};

static CGRect CGRectFrom(xournal::Rect r) { return CGRectMake(r.x, r.y, r.width, r.height); }

// Decodes a picture element's data (PNG/JPEG through ImageIO; a <teximage>'s one-page PDF as a PDF document).
static std::shared_ptr<xs::Picture> Decode(XmlElement const &e) {
    auto data = XoppImage::GetData(e);
    auto picture = std::make_shared<xs::Picture>();
    if (data.empty()) return picture;
    CFDataRef cf = CFDataCreate(nullptr, data.data(), static_cast<CFIndex>(data.size()));
    if (XoppImage::IsPdf(data)) {
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(cf);
        picture->pdf = CGPDFDocumentCreateWithProvider(provider);
        CGDataProviderRelease(provider);
    } else if (CGImageSourceRef source = CGImageSourceCreateWithData(cf, nullptr)) {
        picture->image = CGImageSourceCreateImageAtIndex(source, 0, nullptr);
        CFRelease(source);
    }
    CFRelease(cf);
    return picture;
}

@implementation XSDocument {
    CGPDFDocumentRef _pdf;
    NSUInteger _changes, _saved;                                   // change counter, the one last saved
    dispatch_queue_t _writer;
    NSTimer *_autosave;
    NSInteger _holds;                                              // syncs holding the saves
    NSMutableArray<void (^)(BOOL)> *_deferred;                     // saves asked for while held
    BOOL _saveDeferred, _abandoned;
}

+ (nullable instancetype)openURL:(NSURL *)url error:(NSError **)error {
    try {
        auto doc = io::DocumentFile::Load(PathOf(url));
        return [[self alloc] initWithDocument:std::move(doc) url:url];
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e);
        return nil;
    }
}

+ (BOOL)write:(XoppDocument &)doc to:(NSURL *)url error:(NSError **)error {
    try {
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
        _undoManager = [NSUndoManager new];
        _undoManager.levelsOfUndo = 200;
        _writer = dispatch_queue_create("xournal.save", DISPATCH_QUEUE_SERIAL);
        _nextPageID = 1;
        for (auto const &page : _doc->Pages()) _slots.push_back([self slotFor:*page]);
        if (_doc->PdfPath()) _pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:
            [NSString stringWithUTF8String:_doc->PdfPath()->c_str()]]);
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
    slot->ink = std::make_unique<xs::InkStore>();
    slot->id = _nextPageID++;
    std::vector<std::pair<StrokeId, XmlElementPtr>> attached;
    for (auto &record : page.Ink().ReadStrokes()) {
        attached.push_back({slot->ink->AddFromFile(std::move(record.ink), *record.element), record.element});
    }
    page.Ink().Attach(*slot->ink, attached);
    return slot;
}

- (NSInteger)pageCount { return (NSInteger)_doc->Pages().size(); }
- (CGPDFDocumentRef)pdf { return _pdf; }
- (NSInteger)pdfPageCount { return _pdf ? (NSInteger)CGPDFDocumentGetNumberOfPages(_pdf) : 0; }
- (BOOL)hasUnsavedChanges { return _changes != _saved; }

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
    auto &cached = _slots.at((size_t)index)->render;
    if (cached) return cached;
    XoppPage &page = *_doc->Pages()[(size_t)index];
    auto r = std::make_shared<xs::PageRender>();
    r->width = page.Width(), r->height = page.Height();
    r->paper = page.BackgroundColor();
    if (page.IsPdf()) r->pdfPage = page.PdfPageIndex();
    else if (!page.IsImageBackground())
        r->rulings = BackgroundRuling::For(page.Style(), page.BackgroundConfig(), r->paper, r->width, r->height);
    for (auto const &e : page.Images().List()) {
        auto &picture = _pictures[e.get()];
        if (!picture) picture = Decode(*e);
        r->pictures.push_back({picture, XoppImage::GetPlacement(*e), XoppImage::GetBounds(*e)});
    }
    for (auto const &e : page.DrawnStrokes()) {            // strokes ink can't hold (filled, dashed, ...), from the file
        if (auto shape = Strokes::ReadShape(*e)) r->strokes.push_back(*shape);
    }
    auto const &store = *_slots[(size_t)index]->ink;
    for (StrokeId id : store.Order()) r->strokes.push_back(store.Get(id).shape);
    for (auto const &e : page.Texts()) r->texts.push_back(XoppText::Read(*e));
    cached = r;
    return r;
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

- (void)pagesChangedShowing:(NSInteger)index {
    _changes++;
    [self scheduleAutosave];
    [[NSNotificationCenter defaultCenter] postNotificationName:XSDocumentPagesDidChange object:self userInfo:@{XSPageKey: @(index)}];
}

#pragma mark - Editing
// Undo steps name their page by its identity: pages may have moved, been inserted or removed in between (the step
// that removed a page is undone before any step on it, so the page is there again when it runs).

- (BOOL)addStroke:(StrokeInk const &)ink toPage:(NSInteger)index {
    auto &store = *_slots.at((size_t)index)->ink;
    auto id = store.AddNew(ink);
    if (!id) return NO;
    StrokeId added = *id;
    [self registerUndoForAdded:added page:index];
    [self pageChanged:index rect:CGRectFrom(store.Get(added).bounds) added:YES];
    return YES;
}

- (void)registerUndoForAdded:(StrokeId)idValue page:(NSInteger)index {
    __weak XSDocument *weakSelf = self;
    StrokeId id = idValue;
    uint64_t page = [self idOfPage:index];
    [_undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:page];
        if (now != NSNotFound) [s eraseStrokes:{id} onPage:now];
    }];
    [_undoManager setActionName:@"Strich"];
}

- (std::vector<StrokeId>)strokesNear:(xournal::Point)point radius:(double)radius onPage:(NSInteger)index {
    return _slots.at((size_t)index)->ink->Near(point, radius);
}

- (void)eraseStrokes:(std::vector<StrokeId> const &)ids onPage:(NSInteger)index {
    if (ids.empty()) return;
    auto &store = *_slots.at((size_t)index)->ink;
    auto removed = std::make_shared<std::vector<XSRemoved>>();
    CGRect area = CGRectNull;
    for (StrokeId id : ids) {
        auto [entry, place] = store.Remove(id);
        area = CGRectUnion(area, CGRectFrom(entry.bounds));
        removed->push_back({id, std::move(entry), place});
    }
    __weak XSDocument *weakSelf = self;
    uint64_t page = [self idOfPage:index];
    [_undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:page];
        if (now != NSNotFound) [s restore:removed page:now];
    }];
    [_undoManager setActionName:@"Radieren"];
    [self pageChanged:index rect:area added:NO];
}

// Puts erased strokes back at their places (in reverse: each index was taken after the ones before were removed).
- (void)restore:(std::shared_ptr<std::vector<XSRemoved>>)removed page:(NSInteger)index {
    auto &store = *_slots.at((size_t)index)->ink;
    CGRect area = CGRectNull;
    std::vector<StrokeId> ids;
    for (auto it = removed->rbegin(); it != removed->rend(); ++it) {
        area = CGRectUnion(area, CGRectFrom(it->entry.bounds));
        store.Restore(it->id, it->entry, it->index);
        ids.push_back(it->id);
    }
    __weak XSDocument *weakSelf = self;
    uint64_t page = [self idOfPage:index];
    [_undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:page];
        if (now != NSNotFound) [s eraseStrokes:ids onPage:now];
    }];
    [self pageChanged:index rect:area added:NO];
}

#pragma mark - Saving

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
        NSLog(@"save: snapshot failed: %s", e.what());
        if (completion) completion(NO);
        return;
    }
    NSURL *url = _url;
    __weak XSDocument *weakSelf = self;
    dispatch_async(_writer, ^{
        __block BOOL ok = NO;
        NSError *coordinationError = nil;
        [[[NSFileCoordinator alloc] initWithFilePresenter:nil] coordinateWritingItemAtURL:url
            options:NSFileCoordinatorWritingForReplacing error:&coordinationError byAccessor:^(NSURL *target) {
            try {
                io::DocumentFile::Write(*snapshot, PathOf(target));
                ok = YES;
            } catch (std::exception const &e) {
                NSLog(@"save %@: %s", target.lastPathComponent, e.what());
            }
        }];
        if (coordinationError) NSLog(@"save: %@", coordinationError);
        dispatch_async(dispatch_get_main_queue(), ^{
            XSDocument *s = weakSelf;
            if (ok && s && s->_saved < generation) s->_saved = generation;
            if (completion) completion(ok);
        });
    });
}

@end
