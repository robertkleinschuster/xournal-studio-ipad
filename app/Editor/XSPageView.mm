#import "XSPageView.h"

#import "XSDocument+Core.h"
#import "XSMetrics.h"
#include "XSPageRenderer.h"

#import <QuartzCore/QuartzCore.h>

#include <cmath>

static const int kTilePixels = 512;
static const CGFloat kMaxPixelsPerUnit = 16; // deepest zoom resolution (a 595-unit page: 9520 px wide)

// One queue for every page's tiles: two at a time keeps the A14 responsive while ink is being drawn.
static NSOperationQueue *TileQueue(void) {
    static NSOperationQueue *q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = [NSOperationQueue new];
        q.maxConcurrentOperationCount = 2;
        q.qualityOfService = NSQualityOfServiceUserInitiated;
        q.name = @"tiles";
    });
    return q;
}

// A bitmap context for one tile, y down, in page units.
static CGContextRef TileContext(CGFloat pixelsPerUnit, CGPoint origin) {
    static CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, kTilePixels, kTilePixels, 8, 0, rgb,
                                             (uint32_t)kCGImageAlphaPremultipliedFirst | (uint32_t)kCGBitmapByteOrder32Little);
    if (!ctx) return nullptr;
    CGContextTranslateCTM(ctx, 0, kTilePixels);
    CGContextScaleCTM(ctx, pixelsPerUnit, -pixelsPerUnit);
    CGContextTranslateCTM(ctx, -origin.x, -origin.y);
    CGContextSetShouldAntialias(ctx, true);
    return ctx;
}

@interface XSTile : NSObject
@property (nonatomic) CALayer *layer;
@property (nonatomic) NSOperation *operation;   // rendering, nil when done
@property (nonatomic) BOOL dirty;               // the page changed while it was rendering: render again
@property (nonatomic) CGRect units;             // the tile's area, page units
@end
@implementation XSTile
@end

@implementation XSPageView {
    __weak XSDocument *_document;
    CGFloat _pixelsPerUnit;                         // the tiles' resolution (a power of two)
    NSMutableDictionary<NSValue *, XSTile *> *_tiles; // by (column, row)
    CGRect _visible;
    NSMutableArray<void (^)(void)> *_whenCurrent;
}

- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page unit:(CGFloat)unit {
    CGSize size = [document sizeOfPage:page];
    if ((self = [super initWithFrame:CGRectMake(0, 0, size.width * unit, size.height * unit)])) {
        _document = document;
        _page = page;
        _pageID = [document idOfPage:page];
        _unit = unit;
        _tiles = [NSMutableDictionary new];
        self.multipleTouchEnabled = YES;   // forward a second finger to the editor's cancellation rule
        self.backgroundColor = UIColor.whiteColor;
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = 0.12;
        self.layer.shadowRadius = 6;
        self.layer.shadowOffset = CGSizeMake(0, 2);
        self.layer.shadowPath = [UIBezierPath bezierPathWithRect:self.bounds].CGPath;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pageChanged:)
                                                     name:XSDocumentPageDidChange object:document];
    }
    return self;
}

- (NSInteger)currentIndex {
    XSDocument *doc = _document;
    return doc ? [doc indexOfPageID:_pageID] : NSNotFound;
}

- (void)dealloc {
    for (XSTile *t in _tiles.allValues) [t.operation cancel];
    for (void (^b)(void) in _whenCurrent) dispatch_async(dispatch_get_main_queue(), b);
}

- (void)dropTiles {
    for (XSTile *t in _tiles.allValues) {
        [t.operation cancel];
        [t.layer removeFromSuperlayer];
    }
    [_tiles removeAllObjects];
    _visible = CGRectZero;
    [self checkCurrent];
}

- (BOOL)tilesCurrent {
    for (XSTile *t in _tiles.allValues) if (t.operation || t.dirty) return NO;
    return YES;
}

- (void)whenTilesCurrent:(void (^)(void))block {
    if ([self tilesCurrent]) {
        block();
        return;
    }
    [_whenCurrent ?: (_whenCurrent = [NSMutableArray new]) addObject:[block copy]];
}

- (void)checkCurrent {
    if (!_whenCurrent.count || ![self tilesCurrent]) return;
    NSArray *blocks = _whenCurrent;
    _whenCurrent = nil;
    for (void (^b)(void) in blocks) b();
}

- (void)showRect:(CGRect)visible zoom:(CGFloat)zoom {
    CGFloat screen = self.traitCollection.displayScale ?: 2;
    CGFloat wanted = MIN(kMaxPixelsPerUnit, _unit * zoom * screen);
    CGFloat level = std::pow(2.0, std::ceil(std::log2(MAX(wanted, 0.125))));
    if (level != _pixelsPerUnit) {
        // a new resolution: the old tiles stay below until the new ones cover them
        for (XSTile *t in _tiles.allValues) {
            [t.operation cancel];
            t.layer.zPosition = -1;
        }
        NSArray *old = _tiles.allValues;
        _tiles = [NSMutableDictionary new];
        _pixelsPerUnit = level;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            for (XSTile *t in old) [t.layer removeFromSuperlayer];
        });
    }
    _visible = visible;
    CGRect units = CGRectMake(visible.origin.x / _unit, visible.origin.y / _unit, visible.size.width / _unit, visible.size.height / _unit);
    CGSize page = [_document sizeOfPage:_page];
    units = CGRectIntersection(units, CGRectMake(0, 0, page.width, page.height));
    CGFloat tileUnits = kTilePixels / _pixelsPerUnit;
    NSMutableSet *keep = [NSMutableSet new];
    if (!CGRectIsNull(units) && !CGRectIsEmpty(units)) {
        int c0 = (int)std::floor(units.origin.x / tileUnits), c1 = (int)std::floor(CGRectGetMaxX(units) / tileUnits);
        int r0 = (int)std::floor(units.origin.y / tileUnits), r1 = (int)std::floor(CGRectGetMaxY(units) / tileUnits);
        for (int r = r0; r <= r1; r++) {
            for (int c = c0; c <= c1; c++) {
                NSValue *key = [NSValue valueWithCGPoint:CGPointMake(c, r)];
                [keep addObject:key];
                if (!_tiles[key]) [self loadTile:key rect:CGRectMake(c * tileUnits, r * tileUnits, tileUnits, tileUnits)];
            }
        }
    }
    for (NSValue *key in _tiles.allKeys) {       // tiles out of sight go: memory stays bounded by the screen
        if ([keep containsObject:key]) continue;
        [_tiles[key].operation cancel];
        [_tiles[key].layer removeFromSuperlayer];
        [_tiles removeObjectForKey:key];
    }
    [self checkCurrent];
}

- (void)loadTile:(NSValue *)key rect:(CGRect)units {
    XSTile *tile = _tiles[key];
    if (!tile) {
        tile = [XSTile new];
        tile.units = units;
        tile.layer = [CALayer layer];
        tile.layer.frame = CGRectMake(units.origin.x * _unit, units.origin.y * _unit, units.size.width * _unit, units.size.height * _unit);
        tile.layer.actions = @{@"contents": [NSNull null], @"position": [NSNull null], @"bounds": [NSNull null]};
        tile.layer.contentsGravity = kCAGravityResize;
        tile.layer.opaque = YES;
        [self.layer addSublayer:tile.layer];
        _tiles[key] = tile;
    }
    [tile.operation cancel];
    tile.dirty = NO;
    XSDocument *doc = _document;
    if (!doc) return;
    xs::PageRenderPtr render = [doc renderOfPage:_page];
    CGPDFDocumentRef pdf = CGPDFDocumentRetain(doc.pdf);
    CGFloat ppu = _pixelsPerUnit;
    __weak XSPageView *weakSelf = self;
    __weak XSTile *weakTile = tile;
    NSBlockOperation *op = [NSBlockOperation new];
    __weak NSBlockOperation *weakOp = op;
    [op addExecutionBlock:^{
        if (weakOp.isCancelled) { CGPDFDocumentRelease(pdf); return; }
        XSInterval measured = XSIntervalBegin(XSMetricTile);
        CGContextRef ctx = TileContext(ppu, units.origin);
        CGImageRef image = nullptr;
        if (ctx) {
            xs::DrawPage(ctx, *render, pdf, units);
            image = CGBitmapContextCreateImage(ctx);
            CGContextRelease(ctx);
        }
        CGPDFDocumentRelease(pdf);
        XSIntervalEnd(measured);
        dispatch_async(dispatch_get_main_queue(), ^{
            XSTile *t = weakTile;
            XSPageView *s = weakSelf;
            if (t && s && t.operation == weakOp && !weakOp.isCancelled) {
                t.layer.contents = (__bridge id)image;
                t.operation = nil;
                if (t.dirty) [s loadTile:key rect:t.units]; // changed while drawing
                [s checkCurrent];
            }
            if (image) CGImageRelease(image);
        });
    }];
    tile.operation = op;
    [TileQueue() addOperation:op];
}

// A stroke added on top: drawn into the finished tiles it touches, at once. Other changes render the tiles they touch
// again; a tile still rendering finishes and renders once more (never cancelled: a stream of changes - the eraser - still
// shows its progress).
- (void)pageChanged:(NSNotification *)n {
    if ([n.userInfo[XSPageKey] integerValue] != _page) return;
    CGRect rect = [n.userInfo[XSRectKey] CGRectValue];
    BOOL added = [n.userInfo[XSAddedKey] boolValue];
    XSDocument *doc = _document;
    xs::PageRenderPtr render = doc ? [doc renderOfPage:_page] : nullptr;
    for (NSValue *key in _tiles.allKeys) {
        XSTile *t = _tiles[key];
        if (!CGRectIntersectsRect(t.units, rect)) continue;
        if (t.operation) {
            t.dirty = YES;
            continue;
        }
        if (added && t.layer.contents && render && !render->strokes.empty()) {
            CGContextRef ctx = TileContext(_pixelsPerUnit, t.units.origin);
            if (ctx) {
                CGImageRef old = (__bridge CGImageRef)t.layer.contents;
                CGContextSaveGState(ctx);
                CGContextTranslateCTM(ctx, t.units.origin.x, t.units.origin.y + t.units.size.height);
                CGContextScaleCTM(ctx, 1, -1);
                CGContextDrawImage(ctx, CGRectMake(0, 0, t.units.size.width, t.units.size.height), old);
                CGContextRestoreGState(ctx);
                xs::DrawStroke(ctx, render->strokes.back());
                CGImageRef image = CGBitmapContextCreateImage(ctx);
                CGContextRelease(ctx);
                t.layer.contents = (__bridge id)image;
                CGImageRelease(image);
                continue;
            }
        }
        [self loadTile:key rect:t.units];
    }
}

@end
