#import "XSPageThumbnails.h"

#import "XSDocument+Core.h"
#include "XSPageRenderer.h"

#include "xournal/base/LruCache.h"

static const size_t kBudget = 16 * 1024 * 1024; // bytes of pixels: ~60 thumbnails of an A4 page at 240 px

namespace
{
    struct Thumbnail
    {
        UIImage *image;
        NSUInteger revision;
    };
}

@implementation XSPageThumbnails {
    __weak XSDocument *_document;
    CGFloat _pixels;
    std::unique_ptr<xournal::LruCache<uint64_t, Thumbnail>> _cache;
    NSOperationQueue *_queue;
    NSMutableDictionary<NSNumber *, NSOperation *> *_pending;          // page id -> render
    NSMutableDictionary<NSNumber *, NSMutableArray *> *_waiting;       // page id -> ready blocks
}

- (instancetype)initWithDocument:(XSDocument *)document width:(CGFloat)pixels {
    if ((self = [super init])) {
        _document = document;
        _pixels = pixels;
        _cache = std::make_unique<xournal::LruCache<uint64_t, Thumbnail>>(kBudget);
        _queue = [NSOperationQueue new];
        _queue.maxConcurrentOperationCount = 1;
        _queue.qualityOfService = NSQualityOfServiceUtility;
        _queue.name = @"page thumbnails";
        _pending = [NSMutableDictionary new];
        _waiting = [NSMutableDictionary new];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(clear)
                                                     name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    }
    return self;
}

- (void)dealloc { [_queue cancelAllOperations]; }

- (void)clear {
    [_queue cancelAllOperations];
    [_pending removeAllObjects];
    [_waiting removeAllObjects];
    _cache->Clear();
}

- (nullable UIImage *)thumbnailOfPage:(NSInteger)index ready:(void (^)(UIImage *))ready {
    XSDocument *doc = _document;
    if (!doc || index < 0 || index >= doc.pageCount) return nil;
    uint64_t pid = [doc idOfPage:index];
    NSUInteger revision = [doc revisionOfPage:index];
    auto found = _cache->Find(pid);
    if (found && found->revision == revision) return found->image;
    NSNumber *key = @(pid);
    if (!_waiting[key]) _waiting[key] = [NSMutableArray new];
    [_waiting[key] addObject:[ready copy]];
    if (!_pending[key]) [self render:index id:pid revision:revision];
    return found ? found->image : nil;
}

- (void)render:(NSInteger)index id:(uint64_t)pid revision:(NSUInteger)revision {
    XSDocument *doc = _document;
    xs::PageRenderPtr page = [doc renderOfPage:index];   // the list is read here, on the main thread
    CGPDFDocumentRef pdf = CGPDFDocumentRetain(doc.pdf);
    CGFloat pixels = _pixels;
    NSNumber *key = @(pid);
    __weak XSPageThumbnails *weakSelf = self;
    __block UIImage *image = nil;
    NSBlockOperation *op = [NSBlockOperation new];
    __weak NSBlockOperation *weakOp = op;
    [op addExecutionBlock:^{
        if (!weakOp.isCancelled && page->width > 0 && page->height > 0) {
            CGFloat scale = pixels / page->width;
            UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
            format.scale = 1;
            format.opaque = YES;
            UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(pixels, ceil(page->height * scale)) format:format];
            image = [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
                CGContextScaleCTM(c.CGContext, scale, scale);
                xs::DrawPage(c.CGContext, *page, pdf, CGRectMake(0, 0, page->width, page->height));
            }];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf rendered:image key:key revision:revision cancelled:weakOp.isCancelled]; });
    }];
    op.completionBlock = ^{ CGPDFDocumentRelease(pdf); };   // also when cancelled before it ran
    _pending[key] = op;
    [_queue addOperation:op];
}

- (void)rendered:(UIImage *)image key:(NSNumber *)key revision:(NSUInteger)revision cancelled:(BOOL)cancelled {
    [_pending removeObjectForKey:key];
    NSArray *blocks = _waiting[key];
    [_waiting removeObjectForKey:key];
    if (!image || cancelled) return;
    CGImageRef cg = image.CGImage;
    _cache->Store(key.unsignedLongLongValue, {image, revision}, CGImageGetBytesPerRow(cg) * CGImageGetHeight(cg));
    for (void (^b)(UIImage *) in blocks) b(image);
}

- (void)forgetRequestForPage:(NSInteger)index {
    XSDocument *doc = _document;
    if (!doc || index < 0 || index >= doc.pageCount) return;
    NSNumber *key = @([doc idOfPage:index]);
    NSOperation *op = _pending[key];
    if (op && !op.isExecuting) {
        [op cancel];
        [_pending removeObjectForKey:key];
        [_waiting removeObjectForKey:key];
    }
}

@end
