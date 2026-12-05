#import "XSThumbnails.h"

#import "XSDocument+Core.h"
#import "XSLibrary.h"
#include "XSPageRenderer.h"

#import <CommonCrypto/CommonDigest.h>

static const CGFloat kWidth = 300; // pixels: two columns of cells at 2x

@implementation XSThumbnails {
    NSCache<NSString *, UIImage *> *_memory;
    NSURL *_dir;
    dispatch_queue_t _queue;
    NSMutableDictionary<NSString *, NSMutableArray *> *_waiting; // key -> ready blocks (main thread)
}

+ (XSThumbnails *)shared {
    static XSThumbnails *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [XSThumbnails new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _memory = [NSCache new];
        _memory.countLimit = 200;
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        _dir = [caches URLByAppendingPathComponent:@"Thumbnails" isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:_dir withIntermediateDirectories:YES attributes:nil error:nil];
        _queue = dispatch_queue_create("thumbnails", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        _waiting = [NSMutableDictionary new];
    }
    return self;
}

- (NSString *)keyFor:(XSItem *)item {
    NSString *text = [NSString stringWithFormat:@"%@|%llu|%.3f", item.relativePath, item.size, item.modified.timeIntervalSince1970];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    NSData *d = [text dataUsingEncoding:NSUTF8StringEncoding];
    CC_SHA256(d.bytes, (CC_LONG)d.length, digest);
    NSMutableString *hex = [NSMutableString new];
    for (int i = 0; i < 16; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

- (nullable UIImage *)thumbnailFor:(XSItem *)item ready:(void (^)(UIImage *))ready {
    if (item.kind != XSItemNote && item.kind != XSItemPDF) return nil;
    NSString *key = [self keyFor:item];
    if (UIImage *m = [_memory objectForKey:key]) return m;
    if (_waiting[key]) {
        [_waiting[key] addObject:[ready copy]];
        return nil;
    }
    _waiting[key] = [NSMutableArray arrayWithObject:[ready copy]];
    NSURL *file = [_dir URLByAppendingPathComponent:[key stringByAppendingPathExtension:@"png"]];
    NSURL *url = item.url;
    XSItemKind kind = item.kind;
    dispatch_async(_queue, ^{
        UIImage *image = [UIImage imageWithContentsOfFile:file.path];
        if (!image) {
            image = kind == XSItemPDF ? [self renderPDF:url] : [self renderNote:url];
            if (image) [UIImagePNGRepresentation(image) writeToURL:file atomically:YES];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *blocks = self->_waiting[key];
            [self->_waiting removeObjectForKey:key];
            if (!image) return;
            [self->_memory setObject:image forKey:key];
            for (void (^b)(UIImage *) in blocks) b(image);
        });
    });
    return nil;
}

- (UIImage *)drawPage:(CGSize)size with:(void (^)(CGContextRef ctx))draw {
    if (size.width <= 0 || size.height <= 0) return nil;
    CGFloat scale = kWidth / size.width;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kWidth, ceil(size.height * scale)) format:format];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGContextScaleCTM(c.CGContext, scale, scale);
        draw(c.CGContext);
    }];
}

- (UIImage *)renderNote:(NSURL *)url {
    @autoreleasepool {
        XSDocument *doc = [XSDocument openURL:url error:nil];
        if (!doc || doc.pageCount == 0) return nil;
        xs::PageRenderPtr page = [doc renderOfPage:0];
        CGPDFDocumentRef pdf = doc.pdf;
        return [self drawPage:CGSizeMake(page->width, page->height) with:^(CGContextRef ctx) {
            xs::DrawPage(ctx, *page, pdf, CGRectMake(0, 0, page->width, page->height));
        }];
    }
}

- (UIImage *)renderPDF:(NSURL *)url {
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)url);
    if (!pdf || CGPDFDocumentGetNumberOfPages(pdf) == 0) {
        if (pdf) CGPDFDocumentRelease(pdf);
        return nil;
    }
    CGPDFPageRef page = CGPDFDocumentGetPage(pdf, 1);
    CGRect box = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
    BOOL turned = CGPDFPageGetRotationAngle(page) % 180 != 0;
    CGSize size = turned ? CGSizeMake(box.size.height, box.size.width) : box.size;
    UIImage *image = [self drawPage:size with:^(CGContextRef ctx) {
        CGContextSetFillColorWithColor(ctx, UIColor.whiteColor.CGColor);
        CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
        CGContextTranslateCTM(ctx, 0, size.height);
        CGContextScaleCTM(ctx, 1, -1);
        CGContextConcatCTM(ctx, CGPDFPageGetDrawingTransform(page, kCGPDFCropBox, CGRectMake(0, 0, size.width, size.height), 0, true));
        CGContextDrawPDFPage(ctx, page);
    }];
    CGPDFDocumentRelease(pdf);
    return image;
}

@end
