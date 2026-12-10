#import "XSSearchIndexer.h"

#import "XSHandwriting.h"
#import "XSLibrary.h"
#import "XSPdfScanText.h"
#import "XSPictureText.h"

#include "xournal/base/Text.h"
#include "xournal/io/DocumentFile.h"
#include "xournal/search/PageText.h"
#include "xournal/search/SearchIndex.h"

#import <PDFKit/PDFKit.h>
#import <UIKit/UIKit.h>

#include <memory>

using namespace xournal;

NSNotificationName const XSSearchIndexDidChange = @"XSSearchIndexDidChange";

static const NSUInteger kSaveEvery = 10;    // recognised pages between two writes of the index

@interface XSSearchHit ()
@property (nonatomic, readwrite) NSURL *url;
@property (nonatomic, readwrite) NSInteger page;
@property (nonatomic, readwrite) XSHitSource source;
@property (nonatomic, readwrite) NSString *context;
@end
@implementation XSSearchHit
@end

static NSString *NS(std::wstring const &s) { return [NSString stringWithUTF8String:ToUtf8(s).c_str()] ?: @""; }

@implementation XSSearchIndexer {
    dispatch_queue_t _queue;          // owns _index (and everything below)
    dispatch_queue_t _recognizer;     // Vision, one page (its handwriting or its pictures) at a time
    std::unique_ptr<search::SearchIndex> _index;
    NSURL *_root, *_file;
    BOOL _recognizing, _paused;
    NSUInteger _unsaved;
    // on _recognizer: the note read last (its pages come one after another), released when nothing is left to read
    std::unique_ptr<XoppDocument> _open;
    NSURL *_openURL;
    search::FileStamp _openStamp;
}

+ (XSSearchIndexer *)shared {
    static XSSearchIndexer *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [XSSearchIndexer new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("search index", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        _recognizer = dispatch_queue_create("recognition", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_BACKGROUND, 0));
        _root = XSLibrary.shared.root;
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        _file = [caches URLByAppendingPathComponent:@"SearchIndex.bin"];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
        [nc addObserver:self selector:@selector(foreground) name:UIApplicationWillEnterForegroundNotification object:nil];
    }
    return self;
}

#pragma mark - The index (on _queue)

- (search::SearchIndex &)index {
    if (!_index) {
        NSData *data = [NSData dataWithContentsOfURL:_file options:NSDataReadingMappedIfSafe error:nil];
        _index = std::make_unique<search::SearchIndex>(search::SearchIndex::Deserialize(
            data ? std::string_view(static_cast<char const *>(data.bytes), data.length) : std::string_view()));
    }
    return *_index;
}

- (void)save {
    if (!_index) return;
    std::string bytes = _index->Serialize();
    [[NSData dataWithBytes:bytes.data() length:bytes.size()] writeToURL:_file atomically:YES];
    _unsaved = 0;
}

- (NSString *)relative:(NSURL *)url {
    NSString *root = _root.path, *path = url.URLByStandardizingPath.path;
    if (![path hasPrefix:[root stringByAppendingString:@"/"]]) return path;   // outside the library: kept absolute
    return [path substringFromIndex:root.length + 1];
}

- (NSURL *)absolute:(NSString *)relative {
    return [relative hasPrefix:@"/"] ? [NSURL fileURLWithPath:relative] : [_root URLByAppendingPathComponent:relative];
}

static search::FileStamp StampOf(NSURL *url) {
    NSDictionary *a = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
    return {a.fileSize, (int64_t)llround(a.fileModificationDate.timeIntervalSince1970 * 1e9)};
}

// A PDF's key: where it is in the library, its size and date (another file there is another PDF).
- (std::string)pdfKeyOf:(std::filesystem::path const &)pdf {
    NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:pdf.c_str()]];
    auto stamp = StampOf(url);
    return std::string([self relative:url].UTF8String) + "|" + std::to_string(stamp.size) + "|" + std::to_string(stamp.modified);
}

- (NSURL *)pdfOfKey:(std::string const &)key {
    auto bar = key.rfind('|');
    bar = bar == std::string::npos || bar == 0 ? std::string::npos : key.rfind('|', bar - 1);
    if (bar == std::string::npos) return nil;
    return [self absolute:[NSString stringWithUTF8String:key.substr(0, bar).c_str()]];
}

// Reads a note into the index if its file changed; YES when it did.
- (BOOL)indexNote:(NSURL *)url {
    NSString *rel = [self relative:url];
    std::string id = rel.UTF8String;
    auto stamp = StampOf(url);
    if ([self index].IsCurrent(id, stamp)) return NO;
    @autoreleasepool {
        try {
            auto doc = io::DocumentFile::Load(std::filesystem::path(url.fileSystemRepresentation));
            std::string pdf = doc->PdfPath() ? [self pdfKeyOf:*doc->PdfPath()] : std::string();
            [self index].Update(id, search::IndexNote(*doc, stamp, pdf));
        } catch (std::exception const &e) {
            NSLog(@"search: %@ not readable: %s", rel, e.what());
            [self index].Update(id, {stamp, {}, {}});   // not read again until it changes
        }
    }
    return YES;
}

- (void)extractPdfTexts {
    for (auto const &key : [self index].PdfsWithoutText()) {
        @autoreleasepool {
            NSURL *url = [self pdfOfKey:key];
            PDFDocument *pdf = url ? [[PDFDocument alloc] initWithURL:url] : nil;
            std::vector<std::wstring> pages;
            for (NSUInteger i = 0; i < pdf.pageCount; i++) {
                @autoreleasepool { pages.push_back(FromUtf8([pdf pageAtIndex:i].string.UTF8String ?: "")); }
            }
            [self index].StorePdfText(key, pages);   // a missing PDF: no text, not tried again until it changes
        }
    }
}

- (void)changed {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:XSSearchIndexDidChange object:self];
    });
}

#pragma mark - Keeping it up to date

- (void)refresh {
    dispatch_async(_queue, ^{
        NSMutableSet<NSString *> *seen = [NSMutableSet new];
        std::set<std::string> keep;
        BOOL changed = NO;
        NSMutableArray<NSURL *> *notes = [NSMutableArray array];   // the library's and the opened folders'
        for (NSURL *root in XSLibrary.shared.roots) {
            NSDirectoryEnumerator *e = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:nil
                                                                             options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
            for (NSURL *u in e) [notes addObject:u];
        }
        for (NSURL *u in notes) {
            if (![u.pathExtension.lowercaseString isEqualToString:@"xopp"]) continue;
            NSString *rel = [self relative:u];
            if ([seen containsObject:rel]) continue;
            [seen addObject:rel];
            keep.insert(rel.UTF8String);
            changed |= [self indexNote:u];
        }
        size_t before = [self index].Notes().size();
        [self index].Keep(keep);
        changed |= [self index].Notes().size() != before;
        [self extractPdfTexts];
        [self index].Prune();
        if (changed || ![NSFileManager.defaultManager fileExistsAtPath:self->_file.path]) [self save];
        [self changed];
        [self recognizeNext];
    });
}

- (void)noteChanged:(NSURL *)note {
    dispatch_async(_queue, ^{
        if (!self->_index && ![NSFileManager.defaultManager fileExistsAtPath:self->_file.path]) return;   // no search yet
        if (![self indexNote:note]) return;
        [self extractPdfTexts];
        [self save];
        [self changed];
        [self recognizeNext];
    });
}

#pragma mark - Handwriting and pictures (one page at a time)

// On _recognizer: what the page's handwriting or pictures say, and the page's key for it now.
static NSString *Recognize(xournal::XoppPage const &page, search::Source source, std::uint64_t &key) {
    if (source == search::Source::Picture) {
        key = search::PictureKey(page);
        return [XSPictureText textOfPage:page];
    }
    key = search::InkKey(page);
    return [XSHandwriting textOfPage:page];
}

// On _queue: the next page to recognise goes to the recognizer; its result comes back here.
- (void)recognizeNext {
    if (_recognizing || _paused) return;
    auto tasks = [self index].ToRecognize(1);
    if (tasks.empty() && [self readNextScan]) return;
    if (tasks.empty()) {
        if (_unsaved) [self save];
        dispatch_async(_recognizer, ^{ self->_open.reset(); self->_openURL = nil; });
        return;
    }
    _recognizing = YES;
    search::RecognitionTask task = tasks.front();
    NSURL *url = [self absolute:[NSString stringWithUTF8String:task.note.c_str()]];
    dispatch_async(_recognizer, ^{
        NSString *text = nil;
        std::uint64_t key = task.key;
        try {
            auto stamp = StampOf(url);
            if (!self->_open || ![self->_openURL isEqual:url] || !(self->_openStamp == stamp)) {
                self->_open.reset();
                self->_open = io::DocumentFile::Load(std::filesystem::path(url.fileSystemRepresentation));
                self->_openURL = url;
                self->_openStamp = stamp;
            }
            auto &doc = self->_open;
            if ((size_t)task.page < doc->Pages().size()) {
                // the key again: the file may have changed since it was indexed
                text = Recognize(*doc->Pages()[(size_t)task.page], task.source, key);
            }
        } catch (std::exception const &e) {
            NSLog(@"search: recognising %@: %s", url.lastPathComponent, e.what());
        }
        dispatch_async(self->_queue, ^{
            self->_recognizing = NO;
            // a failure is stored as nothing legible: it is tried again only when the page changes
            [self index].StoreRecognized(task.source, task.key, key == task.key ? FromUtf8((text ?: @"").UTF8String) : std::wstring());
            if (key != task.key) [self indexNote:url];
            if (++self->_unsaved >= kSaveEvery) [self save];
            [self changed];
            [self recognizeNext];
        });
    });
}

// On _queue: the next PDF page without a text layer (a scan) to the recognizer, after handwriting and pictures; NO
// when there is none.
- (BOOL)readNextScan {
    auto scans = [self index].ScansToRead(1);
    if (scans.empty()) return NO;
    _recognizing = YES;
    search::ScanTask task = scans.front();
    NSURL *pdf = [self pdfOfKey:task.pdf];
    dispatch_async(_recognizer, ^{
        NSString *text = nil;
        @autoreleasepool { text = pdf ? [XSPdfScanText textOfPage:task.page inPDF:pdf] : @""; }
        dispatch_async(self->_queue, ^{
            self->_recognizing = NO;
            // a failure is stored as nothing legible: read again only when the PDF changes
            [self index].StoreScanText(task.pdf, task.page, FromUtf8((text ?: @"").UTF8String));
            if (++self->_unsaved >= kSaveEvery) [self save];
            [self changed];
            [self recognizeNext];
        });
    });
    return YES;
}

- (void)background {
    dispatch_async(_queue, ^{
        self->_paused = YES;
        if (self->_unsaved) [self save];
    });
}

- (void)foreground {
    dispatch_async(_queue, ^{
        self->_paused = NO;
        if (self->_index) [self recognizeNext];
    });
}

#pragma mark - Searching

static XSHitSource SourceOf(search::Source s) {
    switch (s) {
        case search::Source::Pdf: return XSHitPDF;
        case search::Source::Handwriting: return XSHitHandwriting;
        case search::Source::Picture: return XSHitPicture;
        case search::Source::Text: break;
    }
    return XSHitText;
}

- (void)find:(NSString *)query done:(void (^)(NSArray<XSSearchHit *> *, NSInteger))done {
    [self find:query only:nil done:done];
}

- (void)find:(NSString *)query inNote:(NSURL *)note done:(void (^)(NSArray<XSSearchHit *> *, NSInteger))done {
    [self find:query only:[self relative:note] done:done];
}

- (void)find:(NSString *)query only:(nullable NSString *)note done:(void (^)(NSArray<XSSearchHit *> *, NSInteger))done {
    std::wstring q = FromUtf8(query.UTF8String ?: "");
    std::string only = note.UTF8String ?: "";
    dispatch_async(_queue, ^{
        NSMutableArray *hits = [NSMutableArray new];
        for (auto const &h : [self index].Find(q, 300, only)) {
            XSSearchHit *hit = [XSSearchHit new];
            hit.url = [self absolute:[NSString stringWithUTF8String:h.note.c_str()]];
            hit.page = h.page;
            hit.source = SourceOf(h.source);
            hit.context = NS(h.context);
            [hits addObject:hit];
        }
        NSInteger pending = (NSInteger)[self index].RecognitionPending();
        dispatch_async(dispatch_get_main_queue(), ^{ done(hits, pending); });
    });
}

@end
