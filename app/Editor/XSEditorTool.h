// The editor's tools (XSInkTool, XSEraserTool, XSShapeTool, XSLassoTool, XSTextTool) and what the editor gives them
// (XSEditorHost). The editor routes the Apple Pencil to the current tool - and a finger when fingers write
// (XSInputPolicy), through the same calls ("pencil" in their names is the writing touch); a tool works on one
// page at a time, in that page's coordinates (page units = Xournal points; XSPageView.unit points each at zoom 1).
#import <UIKit/UIKit.h>

@class XSDocument, XSPageView, XSToolSettings;

NS_ASSUME_NONNULL_BEGIN

@protocol XSEditorHost <NSObject>
@property (nonatomic, readonly) XSDocument *document;
@property (nonatomic, readonly) XSToolSettings *settings;
/// Above the pages, not zoomed: chrome that keeps its size on the screen (the selection's frame, the text editor).
@property (nonatomic, readonly) UIView *overlayView;
@property (nonatomic, readonly) CGFloat zoomScale;
/// The page view of a page while it is in sight (nil otherwise).
- (nullable XSPageView *)pageViewOfPage:(NSInteger)page;
/// The page view at a point of the overlay view (finger taps).
- (nullable XSPageView *)pageViewAtOverlayPoint:(CGPoint)point;
/// The document changed through a tool (the undo buttons follow).
- (void)toolChangedDocument;
/// The ruler's long edge a stroke starting at `point` (in `view`) follows, its ends in `view`; NO: no ruler or not at an
/// edge (XSRuler).
- (BOOL)rulerEdgeNear:(CGPoint)point inView:(UIView *)view a:(CGPoint *)a b:(CGPoint *)b;
/// The protractor's rim near `point` (in `view`), its center and radius in `view`; NO: no protractor or not near it.
- (BOOL)protractorRimNear:(CGPoint)point inView:(UIView *)view center:(CGPoint *)center radius:(CGFloat *)radius;
/// A short message over the pages (a hint after an action).
- (void)toolHint:(NSString *)text;
@end

@protocol XSEditorTool <NSObject>
- (instancetype)initWithHost:(id<XSEditorHost>)host;
/// The Pencil touched `page` (the editor sends one touch at a time, then its moves and its end).
- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page;
- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event;
- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled;
/// Finishes what is open (another tool, undo, leaving the note, compact width): nothing stays half done.
- (void)finish;
/// The page the tool works on (its view must stay while scrolling), -1: none.
@property (nonatomic, readonly) NSInteger activePage;
@optional
/// The pages were scrolled or zoomed (chrome in the overlay view follows).
- (void)viewportChanged;
/// A finger tapped a page (the text tool places texts with fingers too).
- (void)fingerTapAt:(CGPoint)point onPage:(XSPageView *)page;
/// The palette changed the tool's color, size or options.
- (void)settingsChanged;
/// The touch was not meant to write (a finger that turned into a scroll or a gesture, a palm when the Pencil came):
/// whatever it did is taken back and nothing is recorded. Tools without it get -pencilEnded:...cancelled:YES.
- (void)abandon;
@end

/// The z position of a tool's layers in a page view: above its tiles, also those made later.
static const CGFloat XSToolLayerZ = 10;

NS_ASSUME_NONNULL_END
