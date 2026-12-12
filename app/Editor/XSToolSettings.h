// XSToolSettings - what the user chose in the tool palette, kept across launches (NSUserDefaults): the tool, and for
// each tool its own last color and size (pen, pencil, highlighter, shapes and text each remember theirs), the eraser's mode, the
// shape, the text font, whether holding the Pencil still straightens a stroke and whether the pen recognizes shapes.
// Values are Xournal++'s.
#import <UIKit/UIKit.h>
#import "XSSelectionInput.h"

NS_ASSUME_NONNULL_BEGIN

/// Stored by value (NSUserDefaults): new tools are added at the end. Bleistift (XSToolPencil) is written as a pen stroke
/// whose per-segment widths carry pressure and tilt (core PencilTip; Xournal++ has no pencil and stores no tilt).
typedef NS_ENUM(NSInteger, XSTool) { XSToolPen, XSToolHighlighter, XSToolEraser, XSToolLasso, XSToolShape, XSToolText, XSToolPencil,
                                     XSToolLaser };
/// The order of xournal::ShapeKind.
typedef NS_ENUM(NSInteger, XSShape) { XSShapeLine, XSShapeArrow, XSShapeRectangle, XSShapeEllipse, XSShapeFill };
/// Stift and Bleistift: how strongly the Pencil's pressure changes the width (core InkWidth::Sensitive).
typedef NS_ENUM(NSInteger, XSPressure) { XSPressureOff, XSPressureLight, XSPressureStrong };
/// Pango's generic families, as Xournal++ writes them.
typedef NS_ENUM(NSInteger, XSTextFont) { XSTextFontSans, XSTextFontSerif, XSTextFontMono };

extern const NSInteger XSToolSizeSteps;   // sizes offered per tool (fine, medium, thick)

@class XSColorPalette;

@interface XSToolSettings : NSObject
/// Nil preserves the original tool-specific palettes; otherwise all color tools use this snapshot.
@property (nonatomic, strong, nullable) XSColorPalette *colorPalette;

/// The settings as last saved (defaults: pen, black, medium).
+ (instancetype)load;

@property (nonatomic) XSTool tool;
/// The tool before the current one (Pencil double tap "switch to previous").
@property (nonatomic, readonly) XSTool previousTool;
@property (nonatomic) BOOL wholeStrokeEraser;
/// "Quadratischer Radierer" (Xournal++'s square eraser): a square of side 2 x size instead of a circle.
@property (nonatomic) BOOL squareEraser;
/// Additional eraser size: radius of one screen point, independent of page scale and zoom.
@property (nonatomic) BOOL preciseEraser;
@property (nonatomic) XSShape shape;
@property (nonatomic) XSTextFont textFont;
@property (nonatomic) BOOL holdToStraighten;
/// "Druck" (TestFlight feedback 2026-12-11): Aus (one even width, a ballpoint), Leicht (default), Stark (the full
/// curve, as before build 49). The share of the pressure that reaches the width: 0, 0.4, 1.
@property (nonatomic) XSPressure pressure;
@property (nonatomic, readonly) double pressureSensitivity;
/// Stift, Bleistift, Textmarker (core StrokeSnap; TestFlight feedback 2026-12-10): a stroke's ends go onto the strokes
/// they end near ("Enden verbinden"), straight lines onto horizontal/vertical ("Waagrecht und senkrecht einrasten").
/// Both on by default.
@property (nonatomic) BOOL snapEnds;
@property (nonatomic) BOOL snapAxes;
/// Stift: a stroke drawn as a line, rectangle, triangle, circle, ellipse or arrow becomes that shape (core
/// ShapeRecognizer); off by default, as in Xournal++.
@property (nonatomic) BOOL recognizeShapes;
/// Laserpointer: seconds the trail stays after the Pencil lifts (1, 2 or 4).
@property (nonatomic) NSInteger laserSeconds;
/// Auswählen: a rectangle dragged from corner to corner instead of a lasso drawn around (as the Windows app offers).
@property (nonatomic) BOOL rectangleSelection;
/// Auswählen: independently of finger drawing; applies to selecting, moving and resizing.
@property (nonatomic) XSSelectionInput selectionInput;

/// The palette's colors for a tool (Xournal++'s pen colors; its usual highlighter colors; graphite greys and three
/// colored leads for the pencil), or a chosen custom palette; none for eraser and laser. The lasso uses pen colors to recolor.
- (NSArray<UIColor *> *)colorsFor:(XSTool)tool;
/// The colors' names (VoiceOver, menus), in the same order.
- (NSArray<NSString *> *)colorNamesFor:(XSTool)tool;
- (NSInteger)colorIndexFor:(XSTool)tool;
- (void)setColorIndex:(NSInteger)index for:(XSTool)tool;
/// The size step (0 ..< XSToolSizeSteps) of a tool and its value: a pen's or shape's Xournal++ width at full pressure,
/// the highlighter's width, the eraser's radius, the text's font size (page units).
- (NSInteger)sizeIndexFor:(XSTool)tool;
- (void)setSizeIndex:(NSInteger)index for:(XSTool)tool;
- (double)sizeOf:(XSTool)tool step:(NSInteger)step;

/// The current color and size of a tool.
- (UIColor *)colorFor:(XSTool)tool;
- (double)sizeFor:(XSTool)tool;

@end

NS_ASSUME_NONNULL_END
