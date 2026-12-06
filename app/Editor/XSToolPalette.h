// XSToolPalette - the writing tools, a vertical bar at the left edge (right-handed: the hand never covers it): Stift,
// Textmarker, Radierer, Lasso, Formen, Text; below them the current tool's colors and three sizes. Tapping the current
// tool again opens its options (the shape, the eraser's mode, the text font, straightening). Everything chosen is kept
// per tool (XSToolSettings). Shown in regular width (iPad); the compact width (iPhone, narrow split view) is the viewer.
#import <UIKit/UIKit.h>

#import "XSToolSettings.h"

NS_ASSUME_NONNULL_BEGIN

@class XSToolPalette;
@protocol XSToolPaletteDelegate <NSObject>
/// The tool or one of its options changed (the settings hold it).
- (void)paletteChanged:(XSToolPalette *)palette;
@end

@interface XSToolPalette : UIView
- (instancetype)initWithSettings:(XSToolSettings *)settings;
@property (nonatomic, weak) id<XSToolPaletteDelegate> delegate;
@property (nonatomic, readonly) XSToolSettings *settings;
/// Shows the settings again (changed elsewhere: the Pencil's double tap).
- (void)refresh;
@end

NS_ASSUME_NONNULL_END
