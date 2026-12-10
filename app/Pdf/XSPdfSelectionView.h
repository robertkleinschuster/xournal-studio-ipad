// XSPdfSelectionView - selected PDF text on a page: its lines' rectangles tinted, above the page's tiles (a subview of
// the page view, so it scrolls and zooms with it). Draws nothing else and takes no touches.
#import <UIKit/UIKit.h>

@class XSPdfText;

NS_ASSUME_NONNULL_BEGIN

@interface XSPdfSelectionView : UIView
/// `unit`: the page view's points per page unit.
- (instancetype)initWithUnit:(CGFloat)unit;
@property (nonatomic, nullable) XSPdfText *text;
/// The selection's bounds in this view's coordinates (CGRectNull: none).
@property (nonatomic, readonly) CGRect selectionBounds;
@end

NS_ASSUME_NONNULL_END
