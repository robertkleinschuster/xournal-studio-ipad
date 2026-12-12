// XSToolPalette - the writing tools, in two layouts chosen by the editor from the size class:
//
//  - Regular width (iPad): a vertical bar at the left edge (right-handed: the hand never covers it): Stift, Bleistift,
//    Textmarker, Radierer, Lasso, Formen, Text; below them the current tool's colors and three sizes, and "Mit dem
//    Finger zeichnen". Tapping the current tool again opens its options (the shape, the eraser's mode, the text font,
//    straightening).
//  - Compact width (iPhone, narrow Split View or Slide Over) while editing: a horizontal bar at the bottom with Stift,
//    Textmarker, Radierer, one button for the color and size (a menu), undo and redo - light editing with a finger.
//
// Everything chosen is kept per tool (XSToolSettings). When there is less room than the bar needs (a short window), it
// scrolls instead of being cut off. Regular color and size slots keep their space when their controls are hidden,
// so switching tools keeps the bar's size, tool positions and scroll content length unchanged.
#import <UIKit/UIKit.h>

#import "XSToolSettings.h"

NS_ASSUME_NONNULL_BEGIN

@class XSToolPalette;
@protocol XSToolPaletteDelegate <NSObject>
/// The tool or one of its options changed (the settings hold it).
- (void)paletteChanged:(XSToolPalette *)palette;
/// An explicit palette selection or edit: persist its snapshot in the document.
- (void)paletteChangedColorPalette:(XSToolPalette *)palette;
/// "Mit dem Finger zeichnen" was switched (XSInputPolicy holds it).
- (void)paletteChangedFingerDrawing:(XSToolPalette *)palette;
/// The compact bar's undo and redo.
- (void)paletteUndo:(XSToolPalette *)palette;
- (void)paletteRedo:(XSToolPalette *)palette;
/// A color was tapped (also the one already chosen): with the lasso, the selection takes it.
- (void)palette:(XSToolPalette *)palette choseColor:(UIColor *)color;
@end

@interface XSToolPalette : UIView
- (instancetype)initWithSettings:(XSToolSettings *)settings compact:(BOOL)compact;
@property (nonatomic, weak) id<XSToolPaletteDelegate> delegate;
@property (nonatomic, readonly) XSToolSettings *settings;
@property (nonatomic, readonly) BOOL compact;
/// The tools this layout offers, in its order.
@property (nonatomic, readonly) NSArray<NSNumber *> *tools;
/// Shows the settings again (changed elsewhere: the Pencil's double tap, the finger drawing rule).
- (void)refresh;
/// The compact bar's undo and redo buttons follow the document.
- (void)setCanUndo:(BOOL)canUndo canRedo:(BOOL)canRedo;
@end

NS_ASSUME_NONNULL_END
