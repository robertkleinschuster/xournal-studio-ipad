// XSPageThumbnails - small pictures of an open document's pages for the page navigator: rendered only when asked for
// (the cells in sight), one at a time on a background queue with the editor's renderer, kept in a cache with a hard
// byte budget (the core's LruCache) keyed by the page's identity - a page keeps its thumbnail when it moves; a page
// that changed shows its old thumbnail until the new one is there. Requests for cells that left the screen are
// dropped before they are rendered. Main thread only.
#import <UIKit/UIKit.h>

@class XSDocument;

NS_ASSUME_NONNULL_BEGIN

@interface XSPageThumbnails : NSObject
- (instancetype)initWithDocument:(XSDocument *)document width:(CGFloat)pixels;
/// The page's thumbnail if one is at hand (possibly of an older revision: then a new one is on its way); `ready`
/// runs on the main thread when the current one is drawn.
- (nullable UIImage *)thumbnailOfPage:(NSInteger)index ready:(void (^)(UIImage *image))ready;
/// The cell of the page left the screen: a request not yet started is dropped.
- (void)forgetRequestForPage:(NSInteger)index;
/// Memory pressure: everything goes.
- (void)clear;
@end

NS_ASSUME_NONNULL_END
