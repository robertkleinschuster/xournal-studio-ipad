// XSPageView - one page on screen, drawn in tiles: 512 px bitmaps at a power-of-two resolution for the zoom, rendered
// lazily (only tiles in the visible area, on a background queue, at most two at a time) and dropped when they leave
// it - nothing of the whole document is held as pixels. A stroke added on top is drawn into the tiles that are already
// there (no re-render, no flicker); any other change re-renders the tiles it touches, the old ones staying until then.
#import <UIKit/UIKit.h>

@class XSDocument;

NS_ASSUME_NONNULL_BEGIN

@interface XSPageView : UIView

- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page unit:(CGFloat)unit;

@property (nonatomic, readonly) NSInteger page;
/// The page's identity (XSDocument idOfPage:) and its index now: a tool finishing after pages moved works on its page.
@property (nonatomic, readonly) uint64_t pageID;
- (NSInteger)currentIndex;
/// Points of this view per page unit (the layout's scale, without zoom).
@property (nonatomic, readonly) CGFloat unit;

/// Shows the tiles for `visible` (this view's coordinates) at the zoom `zoom` (the scroll view's zoom scale).
- (void)showRect:(CGRect)visible zoom:(CGFloat)zoom;
/// Releases every tile (memory pressure, page scrolled far away).
- (void)dropTiles;
/// Runs `block` (main thread) once every tile shows the page as it is now - at once when they do. A lifted selection
/// stays above the page until then, so dropping it never flickers.
- (void)whenTilesCurrent:(void (^)(void))block;

@end

NS_ASSUME_NONNULL_END
