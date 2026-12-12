#import "XSToolSettings.h"
#import "XSColorPalettes.h"

const NSInteger XSToolSizeSteps = 3;
static NSString *const kDefaultsKey = @"XSToolSettings";
enum { kTools = XSToolLaser + 1 };

// Xournal++'s pen widths (fine, medium, thick) and highlighter widths; eraser radii around the Windows app's default
// (4); text sizes around Xournal++'s default (12).
static const double kSizes[kTools][3] = {
    {0.85, 1.41, 2.26},   // pen
    {5.67, 8.5, 12.0},    // highlighter
    {2, 4, 8},            // eraser
    {0, 0, 0},            // lasso
    {0.85, 1.41, 2.26},   // shapes
    {12, 16, 24},         // text
    {0.85, 1.41, 2.26},   // pencil: the lead upright at full pressure (tilted it shades up to four times as wide)
    {0, 0, 0},            // laser pointer
};

static UIColor *RGB(int v) {
    return [UIColor colorWithRed:((v >> 16) & 0xff) / 255.0 green:((v >> 8) & 0xff) / 255.0 blue:(v & 0xff) / 255.0 alpha:1];
}

@implementation XSToolSettings {
    NSInteger _colors[kTools], _sizes[kTools];
    NSArray<UIColor *> *_penColors, *_highlighterColors, *_pencilColors;
}

+ (instancetype)load {
    XSToolSettings *s = [self new];
    NSDictionary *d = [NSUserDefaults.standardUserDefaults dictionaryForKey:kDefaultsKey];
    if (!d) return s;
    NSArray *colors = d[@"colors"], *sizes = d[@"sizes"];
    for (NSInteger t = 0; t < kTools; t++) {
        if ((NSInteger)colors.count > t) s->_colors[t] = MAX(0, [colors[(NSUInteger)t] integerValue]);
        if ((NSInteger)sizes.count > t) s->_sizes[t] = MAX(0, MIN(XSToolSizeSteps - 1, [sizes[(NSUInteger)t] integerValue]));
    }
    s->_tool = (XSTool)MAX(0, MIN(kTools - 1, [d[@"tool"] integerValue]));
    s->_previousTool = (XSTool)MAX(0, MIN(kTools - 1, [d[@"previous"] integerValue]));
    s->_wholeStrokeEraser = [d[@"wholeStrokes"] boolValue];
    s->_squareEraser = [d[@"squareEraser"] boolValue];
    s->_preciseEraser = [d[@"preciseEraser"] boolValue];
    s->_shape = (XSShape)MAX(0, MIN(XSShapeFill, [d[@"shape"] integerValue]));
    s->_textFont = (XSTextFont)MAX(0, MIN(XSTextFontMono, [d[@"font"] integerValue]));
    s->_holdToStraighten = d[@"straighten"] ? [d[@"straighten"] boolValue] : YES;
    s->_pressure = d[@"pressure"] ? (XSPressure)MAX(0, MIN(XSPressureStrong, [d[@"pressure"] integerValue])) : XSPressureLight;
    s->_recognizeShapes = [d[@"recognizeShapes"] boolValue];
    s->_snapEnds = d[@"snapEnds"] ? [d[@"snapEnds"] boolValue] : YES;
    s->_snapAxes = d[@"snapAxes"] ? [d[@"snapAxes"] boolValue] : YES;
    s->_selectionInput = (XSSelectionInput)MAX(XSSelectionInputBoth, MIN(XSSelectionInputFingerOnly, [d[@"selectionInput"] integerValue]));
    s->_rectangleSelection = [d[@"rectangleSelection"] boolValue];
    NSInteger laser = [d[@"laserSeconds"] integerValue];
    s->_laserSeconds = laser == 1 || laser == 2 || laser == 4 ? laser : 2;
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _penColors = @[RGB(0x000000), RGB(0x3333cc), RGB(0xff0000), RGB(0x008000), RGB(0xff8000), RGB(0x808080)];
        _pencilColors = @[RGB(0x2b2b2b), RGB(0x5a5a5a), RGB(0x8c8c8c), RGB(0x2f4fa8), RGB(0xb83232), RGB(0x2e7d32)];
        _highlighterColors = @[RGB(0xffff00), RGB(0x00ff00), RGB(0x00c0ff), RGB(0xff55ff), RGB(0xff8000), RGB(0xff0000)];
        for (NSInteger t = 0; t < kTools; t++) _sizes[t] = 1;
        _sizes[XSToolText] = 0;
        _previousTool = XSToolPen;
        _holdToStraighten = YES;
        _pressure = XSPressureLight;
        _snapEnds = YES;
        _snapAxes = YES;
        _laserSeconds = 2;
        _colorPalette = [XSColorPalettes.shared paletteWithID:XSColorPalettes.shared.defaultID];
    }
    return self;
}

- (void)save {
    NSMutableArray *colors = [NSMutableArray new], *sizes = [NSMutableArray new];
    for (NSInteger t = 0; t < kTools; t++) {
        [colors addObject:@(_colors[t])];
        [sizes addObject:@(_sizes[t])];
    }
    [NSUserDefaults.standardUserDefaults setObject:@{
        @"colors": colors, @"sizes": sizes, @"tool": @(_tool), @"previous": @(_previousTool),
        @"preciseEraser": @(_preciseEraser), @"wholeStrokes": @(_wholeStrokeEraser), @"squareEraser": @(_squareEraser), @"shape": @(_shape), @"font": @(_textFont), @"straighten": @(_holdToStraighten),
        @"recognizeShapes": @(_recognizeShapes), @"rectangleSelection": @(_rectangleSelection), @"selectionInput": @(_selectionInput), @"laserSeconds": @(_laserSeconds),
        @"snapEnds": @(_snapEnds), @"snapAxes": @(_snapAxes), @"pressure": @(_pressure),
    } forKey:kDefaultsKey];
}

- (void)setTool:(XSTool)tool {
    if (tool == _tool) return;
    _previousTool = _tool;
    _tool = tool;
    [self save];
}

- (void)setWholeStrokeEraser:(BOOL)v { _wholeStrokeEraser = v; [self save]; }
- (void)setPreciseEraser:(BOOL)v { _preciseEraser = v; [self save]; }
- (void)setSquareEraser:(BOOL)v { _squareEraser = v; [self save]; }
- (void)setShape:(XSShape)v { _shape = v; [self save]; }
- (void)setTextFont:(XSTextFont)v { _textFont = v; [self save]; }
- (void)setHoldToStraighten:(BOOL)v { _holdToStraighten = v; [self save]; }
- (void)setPressure:(XSPressure)v { _pressure = v; [self save]; }
- (double)pressureSensitivity { return _pressure == XSPressureStrong ? 1 : _pressure == XSPressureLight ? 0.4 : 0; }
- (void)setRecognizeShapes:(BOOL)v { _recognizeShapes = v; [self save]; }
- (void)setSnapEnds:(BOOL)v { _snapEnds = v; [self save]; }
- (void)setSnapAxes:(BOOL)v { _snapAxes = v; [self save]; }
- (void)setSelectionInput:(XSSelectionInput)v { _selectionInput = v; [self save]; }
- (void)setRectangleSelection:(BOOL)v { _rectangleSelection = v; [self save]; }
- (void)setLaserSeconds:(NSInteger)v { _laserSeconds = v; [self save]; }

- (void)setColorPalette:(XSColorPalette *)palette {
    _colorPalette = palette;
    for (NSInteger t = 0; t < kTools; t++) _colors[t] = [self colorIndexFor:(XSTool)t];
}

- (NSArray<UIColor *> *)colorsFor:(XSTool)tool {
    if (_colorPalette && tool != XSToolEraser && tool != XSToolLaser) return _colorPalette.colors;
    switch (tool) {
        case XSToolHighlighter: return _highlighterColors;
        case XSToolPen: case XSToolShape: case XSToolText: case XSToolLasso: return _penColors;   // the lasso: recolors
        case XSToolPencil: return _pencilColors;
        default: return @[];
    }
}

- (NSArray<NSString *> *)colorNamesFor:(XSTool)tool {
    if (_colorPalette && tool != XSToolEraser && tool != XSToolLaser) return _colorPalette.colorNames;
    switch (tool) {
        case XSToolHighlighter: return @[@"Gelb", @"Grün", @"Hellblau", @"Pink", @"Orange", @"Rot"];
        case XSToolPen: case XSToolShape: case XSToolText: case XSToolLasso: return @[@"Schwarz", @"Blau", @"Rot", @"Grün", @"Orange", @"Grau"];
        case XSToolPencil: return @[@"Graphit dunkel", @"Graphit", @"Graphit hell", @"Blau", @"Rot", @"Grün"];
        default: return @[];
    }
}

- (NSInteger)colorIndexFor:(XSTool)tool { return MAX(0, MIN(_colors[tool], (NSInteger)[self colorsFor:tool].count - 1)); }
- (void)setColorIndex:(NSInteger)index for:(XSTool)tool { _colors[tool] = MAX(0, MIN((NSInteger)[self colorsFor:tool].count - 1, index)); [self save]; }
- (NSInteger)sizeIndexFor:(XSTool)tool { return _sizes[tool]; }
- (void)setSizeIndex:(NSInteger)index for:(XSTool)tool { if (tool == XSToolEraser) _preciseEraser = NO; _sizes[tool] = MAX(0, MIN(XSToolSizeSteps - 1, index)); [self save]; }
- (double)sizeOf:(XSTool)tool step:(NSInteger)step { return kSizes[tool][MAX(0, MIN(XSToolSizeSteps - 1, step))]; }

- (UIColor *)colorFor:(XSTool)tool {
    NSArray *colors = [self colorsFor:tool];
    return colors.count ? colors[(NSUInteger)[self colorIndexFor:tool]] : UIColor.labelColor;
}

- (double)sizeFor:(XSTool)tool { return kSizes[tool][_sizes[tool]]; }

@end
