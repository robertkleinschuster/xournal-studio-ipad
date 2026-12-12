#import "XSLassoTool.h"

#import "XSDocument+Core.h"
#import "XSPageView.h"
#import "XSToolSettings.h"
#include "XSPageRenderer.h"

#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include "xournal/model/ToolGeometry.h"

NSString *const XSClipPasteboardType = @"tools.robs.xournalstudio.clip";

static const CGFloat kTapDistance = 4;          // screen points: a lasso shorter than this is a tap
static const CGFloat kMaxLiftedPixels = 4096;   // the lifted picture's longest side
// After copy and cut: where pasting is (TestFlight feedback "Es ist nicht offensichtlich, wie man kopierte Dinge wieder
// einfügen kann").
static NSString *const kPasteHint = @"Kopiert – einfügen mit + › Kopiertes einfügen, oder mit dem Lasso auf eine freie Stelle tippen";

using xournal::Matrix;

@interface XSLassoTool () <UIEditMenuInteractionDelegate>
@end

@implementation XSLassoTool {
    __weak id<XSEditorHost> _host;
    UITouch *_touch;
    XSPageView *_page;                    // the lasso's or the selection's page
    // the lasso being drawn
    std::vector<xournal::Point> _lasso;
    CAShapeLayer *_lassoLayer;
    // the selection
    xournal::Selection _selection;
    std::optional<xournal::LineFrame> _line;
    xournal::Rect _bounds;                // page units
    CALayer *_lifted;
    CGFloat _liftedZoom;
    XSSelectionChrome *_chrome;
    // a drag of the selection
    xournal::Handle _handle;
    xournal::Point _from;
    Matrix _preview;
    // "Einfügen" at a tap
    UIEditMenuInteraction *_menu;
    XSPageView *_pastePage;
    xournal::Point _pastePoint;
    CAShapeLayer *_areaLayer;
    CGRect _pdfArea;                      // a rectangle that selected nothing on a PDF page: "PDF-Bereich als Bild kopieren"
    BOOL _deselecting;                    // the lasso started on a selection's outside: a tap only deselects
}

- (instancetype)initWithHost:(id<XSEditorHost>)host {
    if ((self = [super init])) {
        _host = host;
        _pdfArea = CGRectNull;
    }
    return self;
}

- (NSInteger)activePage { return _page ? _page.page : -1; }

/// The selection's page now (pages may have moved meanwhile: the navigator); NSNotFound: removed.
- (NSInteger)index { return _page ? _page.currentIndex : NSNotFound; }
- (BOOL)hasSelection { return !_selection.Empty(); }

- (xournal::Point)unitsOf:(UITouch *)t inPage:(XSPageView *)page {
    CGPoint p = [t preciseLocationInView:page];
    return {p.x / page.unit, p.y / page.unit};
}

/// Page units per screen point on this page now.
- (double)unitsPerScreenPoint:(XSPageView *)page { return 1 / (page.unit * MAX(0.01, _host.zoomScale)); }

- (xournal::SelectionFrame)frame {
    double k = [self unitsPerScreenPoint:_page];
    return {_bounds, XSSelectionChrome.margin * k, XSSelectionChrome.handleSize * k};
}

- (xournal::Handle)handleAt:(xournal::Point)p {
    if (_line) {
        auto line = *_line;
        line.radius = XSSelectionChrome.handleSize * [self unitsPerScreenPoint:_page];
        return line.At(p);
    }
    return [self frame].At(p);
}

// The selection's page takes precedence even when its frame overlaps a gap or another page.
- (XSPageView *)selectionPageAtOverlayPoint:(CGPoint)point {
    if (!self.hasSelection || [self index] == NSNotFound) return nil;
    CGPoint p = [_host.overlayView convertPoint:point toView:_page];
    return [self handleAt:{p.x / _page.unit, p.y / _page.unit}] != xournal::Handle::None ? _page : nil;
}

#pragma mark - Pencil

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page {
    _touch = touch;
    if (self.hasSelection && page == _page) {
        xournal::Point p = [self unitsOf:touch inPage:page];
        _handle = [self handleAt:p];
        if (_handle != xournal::Handle::None) {   // a drag of the selection
            _from = p;
            _preview = {};
            [self showChromeWithBar:NO];
            return;
        }
    }
    // A finger can grab a picture directly, even when finger drawing is off. Respect the ordinary hit test:
    // writing and text above a picture still win. An existing selection keeps its frame/handle behaviour.
    if (touch.type == UITouchTypeDirect) {
        auto p = [self unitsOf:touch inPage:page];
        auto hit = [_host.document selectAt:p radius:6 * [self unitsPerScreenPoint:page] onPage:page.currentIndex];
        if (hit.strokes.empty() && hit.items.size() == 1 && hit.items[0]->Name() == L"image") {
            [self dropSelection];
            _page = page;
            [self lift:hit];
            _handle = xournal::Handle::Move;
            _from = p;
            _preview = {};
            [self showChromeWithBar:NO];
            return;
        }
    }
    _deselecting = self.hasSelection;
    [self dropSelection];
    _handle = xournal::Handle::None;
    _page = page;
    _lasso = {[self unitsOf:touch inPage:page]};
    _lassoLayer = [CAShapeLayer layer];
    _lassoLayer.fillColor = [UIColor.tintColor colorWithAlphaComponent:0.06].CGColor;
    _lassoLayer.strokeColor = UIColor.tintColor.CGColor;
    _lassoLayer.lineWidth = 1.5 / MAX(0.01, _host.zoomScale);
    _lassoLayer.lineDashPattern = @[@(5 / MAX(0.01, _host.zoomScale)), @(4 / MAX(0.01, _host.zoomScale))];
    _lassoLayer.contentsScale = page.traitCollection.displayScale * _host.zoomScale;
    _lassoLayer.actions = @{@"path": [NSNull null]};
    _lassoLayer.zPosition = XSToolLayerZ + 1;
    [page.layer addSublayer:_lassoLayer];
}

- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event {
    if (touch != _touch) return;
    if (_handle != xournal::Handle::None) {
        auto frame = [self frame];
        auto to = [self unitsOf:touch inPage:_page];
        BOOL picture = _selection.strokes.empty() && _selection.items.size() == 1 && _selection.items[0]->Name() == L"image";
        if (_line) {
            _preview = _line->Drag(_handle, _from, to);
        } else if (picture) {
            CGSize size = [_host.document sizeOfPage:[self index]];
            _preview = frame.DragOnPage(_handle, _from, to, {size.width, size.height}, 8 * [self unitsPerScreenPoint:_page]);
        } else {
            _preview = frame.Drag(_handle, _from, to);
        }
        [self showPreview];
        return;
    }
    if (!_lassoLayer) return;
    if (_host.settings.rectangleSelection) {
        // corner to corner: the lasso is the rectangle's outline (the same rule selects: wholly inside)
        xournal::Point a = _lasso[0], b = [self unitsOf:touch inPage:_page];
        _lasso = {a, {b.x, a.y}, b, {a.x, b.y}};
    } else {
        for (UITouch *t in [event coalescedTouchesForTouch:touch] ?: @[touch]) _lasso.push_back([self unitsOf:t inPage:_page]);
    }
    UIBezierPath *path = [UIBezierPath bezierPath];
    CGFloat unit = _page.unit;
    for (size_t i = 0; i < _lasso.size(); i++) {
        CGPoint p = CGPointMake(_lasso[i].x * unit, _lasso[i].y * unit);
        if (i == 0) [path moveToPoint:p]; else [path addLineToPoint:p];
    }
    [path closePath];
    _lassoLayer.path = path.CGPath;
}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    _touch = nil;
    if (_handle != xournal::Handle::None) {
        [self commitPreview:cancelled ? Matrix{} : _preview];
        return;
    }
    if (!_lassoLayer) return;
    [_lassoLayer removeFromSuperlayer];
    _lassoLayer = nil;
    if (cancelled) {
        _page = nil;
        return;
    }
    id<XSEditorHost> host = _host;
    double extent = 0;
    for (auto const &p : _lasso) extent = std::max(extent, std::abs(p.x - _lasso[0].x) + std::abs(p.y - _lasso[0].y));
    xournal::Selection selection;
    double k = [self unitsPerScreenPoint:_page];
    if (extent < kTapDistance * k) {   // a tap: the thing under it, or "Einfügen" on an empty place
        selection = [host.document selectAt:_lasso[0] radius:6 * k onPage:[self index]];
        if (selection.Empty() && !_deselecting) [self offerPasteAt:_lasso[0]];
    } else {
        selection = [host.document selectInLasso:_lasso onPage:[self index]];
        if (selection.Empty() && host.settings.rectangleSelection && [host.document pdfPageOfPage:[self index]] >= 0) {
            CGRect area = CGRectStandardize(CGRectMake(_lasso[0].x, _lasso[0].y, _lasso[2].x - _lasso[0].x, _lasso[2].y - _lasso[0].y));
            [self offerPdfArea:area];
        }
    }
    _lasso.clear();
    if (selection.Empty()) {
        _page = nil;
        return;
    }
    [self lift:selection];
}

#pragma mark - The lifted selection

- (void)lift:(xournal::Selection const &)selection {
    id<XSEditorHost> host = _host;
    _selection = selection;
    // The preview may cross onto either neighbour, regardless of page-view insertion order.
    _page.layer.zPosition = XSToolLayerZ;
    _line = [host.document lineOfSelection:_selection onPage:[self index]];
    _bounds = [host.document boundsOfSelection:selection onPage:[self index]];
    [self renderLifted];
    // The tiles render without it; until they show that, they still show it - the layer waits (translucent ink would
    // be drawn twice), unless a drag starts first.
    CALayer *lifted = _lifted;
    lifted.hidden = YES;
    [host.document hide:selection onPage:[self index]];
    [_page whenTilesCurrent:^{ lifted.hidden = NO; }];
    [self showChromeWithBar:YES];
}

// The selection's picture at the current zoom, in a layer above its page (anchor at its top left).
- (void)renderLifted {
    XSPageView *page = _page;
    CGFloat unit = page.unit, zoom = _host.zoomScale;
    CGFloat ppu = unit * zoom * page.traitCollection.displayScale;   // pixels per page unit
    ppu = MIN(ppu, kMaxLiftedPixels / MAX(1.0, MAX(_bounds.width, _bounds.height)));
    size_t w = (size_t)MAX(1.0, ceil(_bounds.width * ppu)), h = (size_t)MAX(1.0, ceil(_bounds.height * ppu));
    static CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, w, h, 8, 0, rgb,
                                             (uint32_t)kCGImageAlphaPremultipliedFirst | (uint32_t)kCGBitmapByteOrder32Little);
    if (!ctx) return;
    CGContextTranslateCTM(ctx, 0, h);
    CGContextScaleCTM(ctx, ppu, -ppu);
    CGContextTranslateCTM(ctx, -_bounds.x, -_bounds.y);
    xs::PageRenderPtr render = [_host.document renderOfSelection:_selection onPage:page.page];   // a fresh page view
    xs::DrawContent(ctx, *render, CGRectMake(_bounds.x, _bounds.y, _bounds.width, _bounds.height));
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!_lifted) {
        _lifted = [CALayer layer];
        _lifted.anchorPoint = CGPointZero;
        _lifted.zPosition = XSToolLayerZ;
        [page.layer addSublayer:_lifted];
    }
    _lifted.transform = CATransform3DIdentity;
    _lifted.bounds = CGRectMake(0, 0, _bounds.width * unit, _bounds.height * unit);
    _lifted.position = CGPointMake(_bounds.x * unit, _bounds.y * unit);
    _lifted.contents = (__bridge id)image;
    [CATransaction commit];
    CGImageRelease(image);
    _liftedZoom = zoom;
}

- (void)showPreview {
    CGFloat unit = _page.unit;
    Matrix const &m = _preview;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _lifted.hidden = NO;
    // the layer's top left goes where m puts the selection's; its content is scaled by m's linear part
    xournal::Point corner = m.Apply({_bounds.x, _bounds.y});
    _lifted.transform = CATransform3DMakeAffineTransform(CGAffineTransformMake(m.m11, m.m12, m.m21, m.m22, 0, 0));
    _lifted.position = CGPointMake(corner.x * unit, corner.y * unit);
    [CATransaction commit];
    [self showChromeWithBar:NO];
}

- (void)commitPreview:(Matrix const &)m {
    id<XSEditorHost> host = _host;
    BOOL moving = _handle == xournal::Handle::Move;
    _handle = xournal::Handle::None;
    if (m == Matrix{} || [self index] == NSNotFound) {
        [self showPreviewReset];
        return;
    }
    if (moving) {
        // Use the selection's center, not the touch (which can grab its padded frame outside the paper).
        auto center = m.Apply({_bounds.x + _bounds.width / 2, _bounds.y + _bounds.height / 2});
        CGPoint overlay = [_page convertPoint:CGPointMake(center.x * _page.unit, center.y * _page.unit)
                                       toView:host.overlayView];
        XSPageView *target = [host pageViewAtOverlayPoint:overlay];
        if (!target) {   // a gap or margin: keep it reachable on its original page
            [self showPreviewReset];
            return;
        }
        if (target != _page) {
            CGPoint origin = [_page convertPoint:CGPointZero toView:target];
            double scale = _page.unit / target.unit;
            Matrix toTarget = Matrix::Scale(scale, scale) * Matrix::Translation(origin.x / target.unit, origin.y / target.unit);
            auto moved = [host.document transferSelection:_selection fromPage:[self index]
                                                  toPage:target.currentIndex by:m * toTarget];
            if (moved.Empty()) {
                [self showPreviewReset];
                return;
            }
            [self discardSelection];
            _preview = {};
            _page = target;
            [self lift:moved];
            [host toolChangedDocument];
            return;
        }
    }
    [host.document transformSelection:_selection by:m onPage:[self index]];
    [host toolChangedDocument];
    _line = [host.document lineOfSelection:_selection onPage:[self index]];
    _bounds = [host.document boundsOfSelection:_selection onPage:[self index]];
    _preview = {};
    [self renderLifted];
    [self showChromeWithBar:YES];
}

- (void)showPreviewReset {
    _preview = {};
    [self showPreview];
    [self showChromeWithBar:YES];
}

- (void)showChromeWithBar:(BOOL)bar {
    id<XSEditorHost> host = _host;
    if (!_chrome) {
        _chrome = [[XSSelectionChrome alloc] initWithFrame:host.overlayView.bounds];
        _chrome.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        __weak XSLassoTool *weakSelf = self;
        _chrome.touchTarget = ^UIView *(CGPoint point) {
            XSLassoTool *s = weakSelf;
            if (!s) return nil;
            // Chrome and the overlay have the same bounds; convert explicitly to keep the hit test in one place.
            CGPoint overlayPoint = [s->_chrome convertPoint:point toView:s->_host.overlayView];
            return [s selectionPageAtOverlayPoint:overlayPoint].superview;
        };
        _chrome.command = ^(XSSelectionCommand c) { [weakSelf perform:c]; };
        _chrome.colors = [host.settings colorsFor:XSToolPen];
        _chrome.colorNames = [host.settings colorNamesFor:XSToolPen];
        _chrome.recolor = ^(UIColor *color) { [weakSelf recolor:color]; };
        [host.overlayView addSubview:_chrome];
    }
    xournal::Point a = _preview.Apply({_bounds.x, _bounds.y}), b = _preview.Apply({_bounds.Right(), _bounds.Bottom()});
    xournal::Rect r = xournal::Rect::FromCorners(a, b);
    CGFloat unit = _page.unit;
    CGRect inPage = CGRectMake(r.x * unit, r.y * unit, r.width * unit, r.height * unit);
    if (_line) {
        auto start = _preview.Apply(_line->start), end = _preview.Apply(_line->end);
        [_chrome showLineFrom:[_page convertPoint:CGPointMake(start.x * unit, start.y * unit) toView:_chrome]
                          to:[_page convertPoint:CGPointMake(end.x * unit, end.y * unit) toView:_chrome] barVisible:bar];
        return;
    }
    [_chrome showAround:[_page convertRect:inPage toView:_chrome] barVisible:bar];
}

// A palette can change while the selection stays lifted.
- (void)settingsChanged {
    _chrome.colors = [_host.settings colorsFor:XSToolPen];
    _chrome.colorNames = [_host.settings colorNamesFor:XSToolPen];
}

// The selection goes back into the page; its layer stays until the tiles show it (no flicker).
- (void)dropSelection {
    if (!self.hasSelection) return;
    id<XSEditorHost> host = _host;
    XSPageView *page = _page;
    page.layer.zPosition = 0;
    CALayer *lifted = _lifted;
    _selection = {};
    _lifted = nil;
    [_chrome removeFromSuperview];
    _chrome = nil;
    _page = nil;
    NSInteger index = page.currentIndex;
    if (index != NSNotFound) [host.document unhidePage:index];
    [page whenTilesCurrent:^{ [lifted removeFromSuperlayer]; }];
}

// After cut or delete: nothing to show again.
- (void)discardSelection {
    _page.layer.zPosition = 0;
    [_lifted removeFromSuperlayer];
    _lifted = nil;
    [_chrome removeFromSuperview];
    _chrome = nil;
    _selection = {};
    if ([self index] != NSNotFound) [_host.document unhidePage:[self index]];
    _page = nil;
}

#pragma mark - Commands

- (void)perform:(XSSelectionCommand)command {
    if (!self.hasSelection) return;
    id<XSEditorHost> host = _host;
    XSDocument *doc = host.document;
    NSInteger index = [self index];
    if (index == NSNotFound) return;
    switch (command) {
        case XSSelectionCopy:
            [UIPasteboard.generalPasteboard setData:[doc clipOfSelection:_selection onPage:index] forPasteboardType:XSClipPasteboardType];
            [host toolHint:kPasteHint];
            break;
        case XSSelectionCut:
            [UIPasteboard.generalPasteboard setData:[doc clipOfSelection:_selection onPage:index] forPasteboardType:XSClipPasteboardType];
            [doc removeSelection:_selection onPage:index name:@"Ausschneiden"];
            [host toolHint:kPasteHint];
            [self discardSelection];
            break;
        case XSSelectionDelete:
            [doc removeSelection:_selection onPage:index name:@"Löschen"];
            [self discardSelection];
            break;
        case XSSelectionDuplicate: {
            NSData *clip = [doc clipOfSelection:_selection onPage:index];
            double offset = 12 * [self unitsPerScreenPoint:_page];   // beside the original, visibly
            xournal::Point center{_bounds.x + _bounds.width / 2 + offset, _bounds.y + _bounds.height / 2 + offset};
            XSPageView *page = _page;
            [self dropSelection];
            _page = page;
            xournal::Selection copy = [doc pasteClip:clip centeredAt:center onPage:index];
            if (copy.Empty()) _page = nil;
            else [self lift:copy];
            break;
        }
    }
    [host toolChangedDocument];
}

// The selection's strokes in another color (one undo step); the selection stays (the same strokes), its layer redrawn.
- (void)recolor:(UIColor *)color {
    if (!self.hasSelection) return;
    NSInteger index = [self index];
    if (index == NSNotFound) return;
    CGFloat r, g, b, a;
    [color getRed:&r green:&g blue:&b alpha:&a];
    if (![_host.document recolorSelection:_selection
            to:{0xFF, (uint8_t)lround(r * 255), (uint8_t)lround(g * 255), (uint8_t)lround(b * 255)} onPage:index]) return;
    xournal::Selection now = _selection;
    XSPageView *page = _page;
    [self dropSelection];
    _page = page;
    [self lift:now];
    [_host toolChangedDocument];
}

- (void)pasteAt:(CGPoint)point onPage:(XSPageView *)page {
    NSData *clip = [UIPasteboard.generalPasteboard dataForPasteboardType:XSClipPasteboardType];
    if (!clip) return;
    [self dropSelection];
    _page = page;
    xournal::Selection pasted = [_host.document pasteClip:clip centeredAt:{point.x, point.y} onPage:page.currentIndex];
    if (pasted.Empty()) {
        _page = nil;
        return;
    }
    [self lift:pasted];
    [_host toolChangedDocument];
}

// The rectangle over the PDF stays shown while the menu offers to copy it.
- (void)offerPdfArea:(CGRect)area {
    _pdfArea = area;
    _pastePage = _page;
    id<XSEditorHost> host = _host;
    if (!_menu) {
        _menu = [[UIEditMenuInteraction alloc] initWithDelegate:self];
        [host.overlayView addInteraction:_menu];
    }
    CGFloat u = _page.unit;
    CGRect onPage = CGRectMake(area.origin.x * u, area.origin.y * u, area.size.width * u, area.size.height * u);
    CAShapeLayer *mark = [CAShapeLayer layer];
    mark.path = [UIBezierPath bezierPathWithRect:onPage].CGPath;
    mark.fillColor = [UIColor.tintColor colorWithAlphaComponent:0.08].CGColor;
    mark.strokeColor = UIColor.tintColor.CGColor;
    mark.lineWidth = 1.5 / MAX(0.01, host.zoomScale);
    mark.zPosition = XSToolLayerZ + 1;
    [_page.layer addSublayer:mark];
    _areaLayer = mark;
    CGRect r = [_page convertRect:onPage toView:host.overlayView];
    [_menu presentEditMenuWithConfiguration:[UIEditMenuConfiguration configurationWithIdentifier:nil
                                                                                    sourcePoint:CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r))]];
}

- (void)copyPdfArea {
    XSPageView *page = _pastePage;
    if (!page) return;
    NSData *png = nil;
    NSData *clip = [_host.document clipOfPdfArea:_pdfArea onPage:page.currentIndex png:&png];
    if (!clip) return;
    UIPasteboard.generalPasteboard.items = @[@{XSClipPasteboardType: clip, UTTypePNG.identifier: png}];
}

- (void)editMenuInteraction:(UIEditMenuInteraction *)interaction willDismissMenuForConfiguration:(UIEditMenuConfiguration *)configuration
                   animator:(id<UIEditMenuInteractionAnimating>)animator {
    [_areaLayer removeFromSuperlayer];
    _areaLayer = nil;
    _pdfArea = CGRectNull;
}

- (void)offerPasteAt:(xournal::Point)p {
    _pdfArea = CGRectNull;
    if (![UIPasteboard.generalPasteboard containsPasteboardTypes:@[XSClipPasteboardType]]) return;
    id<XSEditorHost> host = _host;
    if (!_menu) {
        _menu = [[UIEditMenuInteraction alloc] initWithDelegate:self];
        [host.overlayView addInteraction:_menu];
    }
    _pastePage = _page;
    _pastePoint = p;
    CGPoint at = [_page convertPoint:CGPointMake(p.x * _page.unit, p.y * _page.unit) toView:host.overlayView];
    [_menu presentEditMenuWithConfiguration:[UIEditMenuConfiguration configurationWithIdentifier:nil sourcePoint:at]];
}

- (UIMenu *)editMenuInteraction:(UIEditMenuInteraction *)interaction menuForConfiguration:(UIEditMenuConfiguration *)configuration
               suggestedActions:(NSArray<UIMenuElement *> *)suggestedActions {
    __weak XSLassoTool *weakSelf = self;
    if (!CGRectIsNull(_pdfArea)) {
        return [UIMenu menuWithChildren:@[[UIAction actionWithTitle:@"PDF-Bereich als Bild kopieren"
                                                              image:[UIImage systemImageNamed:@"doc.on.doc"]
                                                         identifier:nil handler:^(UIAction *a) { [weakSelf copyPdfArea]; }]]];
    }
    XSPageView *page = _pastePage;
    xournal::Point p = _pastePoint;
    return [UIMenu menuWithChildren:@[[UIAction actionWithTitle:@"Einfügen" image:[UIImage systemImageNamed:@"doc.on.clipboard"]
                                                     identifier:nil handler:^(UIAction *a) {
        if (page.window) [weakSelf pasteAt:CGPointMake(p.x, p.y) onPage:page];
    }]]];
}

#pragma mark - Editor

- (void)viewportChanged {
    if (self.hasSelection) [self showChromeWithBar:_handle == xournal::Handle::None];
}

- (void)zoomEnded {
    if (self.hasSelection && _handle == xournal::Handle::None && _host.zoomScale != _liftedZoom) [self renderLifted];
}

- (void)finish {
    [_lassoLayer removeFromSuperlayer];
    _lassoLayer = nil;
    _lasso.clear();
    _touch = nil;
    if (_handle != xournal::Handle::None) {
        [self commitPreview:_preview];   // a drag in progress is kept
    }
    [_menu dismissMenu];
    [self dropSelection];
    _page = nil;
}

@end
