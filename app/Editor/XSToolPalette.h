// XSToolPalette - the writing tools, a vertical bar at the left edge (right-handed: the hand never covers it):
// Stift, Textmarker, Radierer, the colors and three widths of the tool. Shown in regular width (iPad); the compact
// width (iPhone, narrow split view) shows documents to read, without it.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XSTool) { XSToolPen, XSToolHighlighter, XSToolEraser };

@class XSToolPalette;
@protocol XSToolPaletteDelegate <NSObject>
- (void)paletteChanged:(XSToolPalette *)palette;
@end

@interface XSToolPalette : UIView
@property (nonatomic, weak) id<XSToolPaletteDelegate> delegate;
@property (nonatomic, readonly) XSTool tool;
/// The current tool's color (opaque) and Xournal++ width (at full pressure), page units.
@property (nonatomic, readonly) UIColor *color;
@property (nonatomic, readonly) double width;
@end

NS_ASSUME_NONNULL_END
