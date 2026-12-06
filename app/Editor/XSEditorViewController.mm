#import "XSEditorViewController+Private.h"

#import "XSDocument+Core.h"
#import "XSEditorViewController+Sync.h"
#import "XSInkCanvas.h"
#import "XSPageNavigator.h"
#import "XSPageView.h"
#import "XSSearchIndexer.h"
#import "XSSyncCenter.h"
#import "XSToolPalette.h"

static const CGFloat kGap = 18;          // between pages, points at zoom 1
static const double kEraserRadius = 4;   // page units, as the Windows app's default

@class XSEditorViewController;

// The scroll view's content: routes Apple Pencil touches to the editor (fingers belong to the scroll view).
@interface XSDocumentView : UIView
@property (nonatomic, weak) XSEditorViewController *editor;
@end

@interface XSEditorViewController () <UIScrollViewDelegate, XSToolPaletteDelegate>
- (void)pencilBegan:(UITouch *)t event:(UIEvent *)e;
- (void)pencilMoved:(UITouch *)t event:(UIEvent *)e;
- (void)pencilEnded:(UITouch *)t event:(UIEvent *)e cancelled:(BOOL)cancelled;
@end

@implementation XSDocumentView
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [self.editor pencilBegan:t event:event];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [self.editor pencilMoved:t event:event];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [self.editor pencilEnded:t event:event cancelled:NO];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if (t.type == UITouchTypePencil) [self.editor pencilEnded:t event:event cancelled:YES];
}
@end

@implementation XSEditorViewController {
    // the stroke being written
    XSInkCanvas *_canvas;
    XSPageView *_strokePage;
    UITouch *_strokeTouch;
    BOOL _erasing;
}

- (instancetype)initWithDocument:(XSDocument *)document { return [self initWithDocument:document page:-1]; }

- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _document = document;
        _pendingPage = page >= 0 && page < document.pageCount ? page : -1;
        _pageViews = [NSMutableDictionary new];
        document.undoManager.groupsByEvent = NO;   // a stroke or an eraser drag is one step (grouped here)
        self.title = document.url.URLByDeletingPathExtension.lastPathComponent;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.secondarySystemBackgroundColor;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.delegate = self;
    _scroll.minimumZoomScale = 1;
    _scroll.maximumZoomScale = 6;
    _scroll.delaysContentTouches = NO;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    // fingers pan and zoom; the Pencil never scrolls (it writes)
    _scroll.panGestureRecognizer.allowedTouchTypes = @[@(UITouchTypeDirect), @(UITouchTypeIndirectPointer)];
    _scroll.pinchGestureRecognizer.allowedTouchTypes = @[@(UITouchTypeDirect)];
    [self.view addSubview:_scroll];
    _content = [XSDocumentView new];
    _content.editor = self;
    [_scroll addSubview:_content];

    _pageLabel = [UILabel new];
    _pageLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    _pageLabel.textColor = UIColor.secondaryLabelColor;
    _pageLabel.backgroundColor = [UIColor.systemBackgroundColor colorWithAlphaComponent:0.85];
    _pageLabel.textAlignment = NSTextAlignmentCenter;
    _pageLabel.layer.cornerRadius = 12;
    _pageLabel.clipsToBounds = YES;
    _pageLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_pageLabel];

    _palette = [XSToolPalette new];
    _palette.delegate = self;
    _palette.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_palette];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_pageLabel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
        [_pageLabel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_pageLabel.heightAnchor constraintEqualToConstant:24],
        [_pageLabel.widthAnchor constraintGreaterThanOrEqualToConstant:110],
        [_palette.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [_palette.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [_palette.widthAnchor constraintEqualToConstant:58],
    ]];

    _undo = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.uturn.backward"] style:UIBarButtonItemStylePlain
                                            target:self action:@selector(undo)];
    _undo.accessibilityLabel = @"Rückgängig";
    _redo = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.uturn.forward"] style:UIBarButtonItemStylePlain
                                            target:self action:@selector(redo)];
    _redo.accessibilityLabel = @"Wiederholen";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(documentChanged:) name:XSDocumentPageDidChange object:_document];
    [nc addObserver:self selector:@selector(pagesChanged:) name:XSDocumentPagesDidChange object:_document];
    [nc addObserver:self selector:@selector(save) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(memoryWarning) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    [nc addObserver:self selector:@selector(documentPulled:) name:XSSyncDidPullOpenDocument object:_document];
    [XSSyncCenter.shared documentOpened:_document];
    [self registerForTraitChanges:@[UITraitHorizontalSizeClass.class] withAction:@selector(applySizeClass)];
    [self setupPictureDrop];
    [self applySizeClass];
    [self updateUndo];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self becomeFirstResponder];   // Cmd-V pastes a picture (+Pictures)
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    BOOL closing = self.isMovingFromParentViewController;
    XSDocument *doc = _document;
    [self saveThen:^{
        if (!closing) return;
        [XSSyncCenter.shared documentClosed:doc];   // closed and saved: its workspace syncs
        [XSSearchIndexer.shared noteChanged:doc.url];   // and its new pages are read for the search
    }];
}

- (void)save { [self saveThen:nil]; }

- (void)saveThen:(void (^)(void))then {
    // leaving or backgrounding: written now, with time from the system to finish
    __block UIBackgroundTaskIdentifier task = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"save" expirationHandler:^{
        [UIApplication.sharedApplication endBackgroundTask:task];
    }];
    [_document saveWithCompletion:^(BOOL ok) {
        if (then) then();
        [UIApplication.sharedApplication endBackgroundTask:task];
    }];
}

- (void)memoryWarning {
    for (XSPageView *v in _pageViews.allValues) [v dropTiles];
    [self updateVisiblePages];
}

#pragma mark - Size classes

/// Writing is offered in regular width; compact width is the viewer.
- (BOOL)editable { return self.traitCollection.horizontalSizeClass != UIUserInterfaceSizeClassCompact; }

- (void)applySizeClass {
    BOOL edit = [self editable];
    _palette.hidden = !edit;
    if (!edit) [self cancelStroke];
    [self configureBars];
    [self layoutSidebar];
    [self.view setNeedsLayout];
}

#pragma mark - Layout

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect frame = self.view.bounds;
    frame.size.width -= [self sidebarWidth];
    if (!CGRectEqualToRect(_scroll.frame, frame)) _scroll.frame = frame;
    CGFloat width = _scroll.bounds.size.width - _scroll.adjustedContentInset.left - _scroll.adjustedContentInset.right;
    if (width <= 0 || width == _laidOutWidth) return;
    NSInteger keep = _pendingPage >= 0 ? _pendingPage : _currentPage;
    _laidOutWidth = width;
    [self layoutPages:width];
    if (_frames.count) {
        [self goToPage:keep animated:NO];   // the page in sight stays in sight (or the one asked for)
        _pendingPage = -1;
    }
}

- (void)relayout {
    _laidOutWidth = 0;
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
}

- (CGRect)frameOfPage:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_frames.count) return CGRectNull;
    CGRect f = _frames[(NSUInteger)index].CGRectValue;
    CGFloat z = _scroll.zoomScale;
    return CGRectMake(f.origin.x * z, f.origin.y * z, f.size.width * z, f.size.height * z);
}

- (void)goToPage:(NSInteger)index animated:(BOOL)animated {
    CGRect f = [self frameOfPage:MAX(0, MIN(index, (NSInteger)_frames.count - 1))];
    if (CGRectIsNull(f)) return;
    CGFloat top = -_scroll.adjustedContentInset.top;
    CGFloat maxY = MAX(top, _scroll.contentSize.height - _scroll.bounds.size.height + _scroll.adjustedContentInset.bottom);
    CGFloat y = MIN(MAX(top, f.origin.y - kGap * _scroll.zoomScale + top), maxY);
    [_scroll setContentOffset:CGPointMake(_scroll.contentOffset.x, y) animated:animated];
    _currentPage = index;
    [self updateVisiblePages];
}

// Pages fit the width (the widest page; a margin for the palette in regular width), stacked with gaps.
- (void)layoutPages:(CGFloat)width {
    CGFloat maxWidth = 1;
    for (NSInteger i = 0; i < _document.pageCount; i++) maxWidth = MAX(maxWidth, [_document sizeOfPage:i].width);
    CGFloat side = [self editable] ? 82 : 8;
    _unit = MAX(0.1, (width - 2 * side) / maxWidth);
    CGFloat zoom = _scroll.zoomScale;
    _scroll.zoomScale = 1;
    NSMutableArray *frames = [NSMutableArray new];
    CGFloat y = kGap;
    for (NSInteger i = 0; i < _document.pageCount; i++) {
        CGSize s = [_document sizeOfPage:i];
        CGRect f = CGRectMake((width - s.width * _unit) / 2, y, s.width * _unit, s.height * _unit);
        [frames addObject:[NSValue valueWithCGRect:f]];
        y += f.size.height + kGap;
    }
    _frames = frames;
    for (XSPageView *v in _pageViews.allValues) [v removeFromSuperview];
    [_pageViews removeAllObjects];
    _content.frame = CGRectMake(0, 0, width, y + 40);
    _scroll.contentSize = _content.frame.size;
    _scroll.zoomScale = zoom;
    [self updateVisiblePages];
}

// Page views exist for the pages in sight and one beyond each end; each shows the tiles of its visible part.
- (void)updateVisiblePages {
    if (!_frames.count) return;
    CGFloat zoom = _scroll.zoomScale;
    CGRect visible = [_scroll convertRect:_scroll.bounds toView:_content];
    CGRect near = CGRectInset(visible, 0, -visible.size.height);
    NSMutableSet *wanted = [NSMutableSet new];
    NSInteger current = -1;
    CGFloat bestOverlap = 0;
    for (NSUInteger i = 0; i < _frames.count; i++) {
        CGRect f = _frames[i].CGRectValue;
        if (!CGRectIntersectsRect(f, near)) continue;
        [wanted addObject:@(i)];
        XSPageView *v = _pageViews[@(i)];
        if (!v) {
            v = [[XSPageView alloc] initWithDocument:_document page:(NSInteger)i unit:_unit];
            v.frame = f;
            [_content insertSubview:v atIndex:0];
            _pageViews[@(i)] = v;
        }
        CGRect inPage = CGRectOffset(CGRectIntersection(f, visible), -f.origin.x, -f.origin.y);
        [v showRect:CGRectIsNull(inPage) ? CGRectZero : inPage zoom:zoom];
        CGFloat overlap = CGRectIsNull(CGRectIntersection(f, visible)) ? 0 : CGRectIntersection(f, visible).size.height;
        if (overlap > bestOverlap) bestOverlap = overlap, current = (NSInteger)i;
    }
    for (NSNumber *k in _pageViews.allKeys) {
        if ([wanted containsObject:k] || _pageViews[k] == _strokePage) continue;
        [_pageViews[k] removeFromSuperview];
        [_pageViews removeObjectForKey:k];
    }
    if (current >= 0) {
        _currentPage = current;
        if (_navigator && _navigator.currentPage != current) _navigator.currentPage = current;
        _pageLabel.text = [NSString stringWithFormat:@"Seite %ld / %ld", (long)current + 1, (long)_document.pageCount];
    }
}

- (NSInteger)currentPage { return _currentPage; }

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView { return _content; }
- (void)scrollViewDidScroll:(UIScrollView *)scrollView { [self updateVisiblePages]; }
- (void)scrollViewDidEndZooming:(UIScrollView *)scrollView withView:(UIView *)view atScale:(CGFloat)scale {
    [self updateVisiblePages];
}

#pragma mark - Writing

- (void)paletteChanged:(XSToolPalette *)palette {}

- (XSPageView *)pageAt:(CGPoint)p {
    for (XSPageView *v in _pageViews.allValues) if (CGRectContainsPoint(v.frame, p)) return v;
    return nil;
}

- (void)pencilBegan:(UITouch *)t event:(UIEvent *)e {
    if (_strokeTouch || ![self editable]) return;
    XSPageView *page = [self pageAt:[t locationInView:_content]];
    if (!page) return;
    _strokeTouch = t;
    _strokePage = page;
    _erasing = _palette.tool == XSToolEraser;
    [_document.undoManager beginUndoGrouping];
    if (_erasing) {
        [self eraseAt:t];
        return;
    }
    _canvas = [[XSInkCanvas alloc] initWithFrame:page.bounds];
    _canvas.unitsPerPoint = 1 / page.unit;
    _canvas.contentScaleFactor = page.traitCollection.displayScale * _scroll.zoomScale;
    CGFloat r, g, b, a;
    [_palette.color getRed:&r green:&g blue:&b alpha:&a];
    xournal::InkLook look;
    look.color = {0xFF, (uint8_t)lround(r * 255), (uint8_t)lround(g * 255), (uint8_t)lround(b * 255)};
    look.size = _palette.width;
    look.highlighter = _palette.tool == XSToolHighlighter;
    look.ignorePressure = false;
    _canvas.look = look;
    [page addSubview:_canvas];
    [_canvas begin:t event:e];
}

- (void)pencilMoved:(UITouch *)t event:(UIEvent *)e {
    if (t != _strokeTouch) return;
    if (_erasing) {
        for (UITouch *c in [e coalescedTouchesForTouch:t] ?: @[t]) [self eraseAt:c];
        return;
    }
    [_canvas move:t event:e];
}

- (void)pencilEnded:(UITouch *)t event:(UIEvent *)e cancelled:(BOOL)cancelled {
    if (t != _strokeTouch) return;
    if (!_erasing && _canvas) {
        if (!cancelled) {
            xournal::StrokeInk ink = [_canvas finish:t event:e];
            [_document addStroke:ink toPage:_strokePage.page];   // the tiles draw it before the canvas goes
        }
        [_canvas removeFromSuperview];
        _canvas = nil;
    }
    [_document.undoManager endUndoGrouping];
    _strokeTouch = nil;
    _strokePage = nil;
    [self updateUndo];
}

- (void)cancelStroke {
    if (!_strokeTouch) return;
    [_canvas removeFromSuperview];
    _canvas = nil;
    [_document.undoManager endUndoGrouping];
    _strokeTouch = nil;
    _strokePage = nil;
}

- (void)eraseAt:(UITouch *)t {
    CGPoint p = [t preciseLocationInView:_strokePage];
    xournal::Point at{p.x / _strokePage.unit, p.y / _strokePage.unit};
    auto hits = [_document strokesNear:at radius:kEraserRadius onPage:_strokePage.page];
    if (!hits.empty()) [_document eraseStrokes:hits onPage:_strokePage.page];
}

#pragma mark - Commands

- (void)documentChanged:(NSNotification *)n { [self updateUndo]; }

- (void)updateUndo {
    _undo.enabled = _document.undoManager.canUndo;
    _redo.enabled = _document.undoManager.canRedo;
}

- (void)undo { if (_document.undoManager.canUndo) [_document.undoManager undo]; [self updateUndo]; }
- (void)redo { if (_document.undoManager.canRedo) [_document.undoManager redo]; [self updateUndo]; }

// Pages were inserted, removed or moved (navigator, undo): laid out again, the page concerned in sight.
- (void)pagesChanged:(NSNotification *)n {
    [self cancelStroke];
    NSInteger show = [n.userInfo[XSPageKey] integerValue];
    [self relayout];
    [self goToPage:show animated:NO];
    [self updateUndo];
}

@end
