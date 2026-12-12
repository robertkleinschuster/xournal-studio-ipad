#import "XSEditorViewController+Private.h"
#import "XSViewHistory.h"

#import "XSDebugOverlay.h"
#import "XSDocument+Core.h"
#import "XSEditorViewController+Sync.h"
#import "XSEraserTool.h"
#import "XSInkTool.h"
#import "XSLaserTool.h"
#import "XSRuler.h"
#import "XSProtractor.h"
#import "XSLibrary.h"
#import "XSLassoTool.h"
#import "XSPageNavigator.h"
#import "XSPageView.h"
#import "XSSearchIndexer.h"
#import "XSShapeTool.h"
#import "XSSyncCenter.h"
#import "XSTextTool.h"
#import "XSToolPalette.h"

static const CGFloat kGap = 18;          // between pages, points at zoom 1

// Above the pages, not zoomed: tool chrome; touches pass through it except where its subviews take them.
@interface XSOverlayView : UIView
@property (nonatomic, weak) XSEditorViewController *editor;
@end
@implementation XSOverlayView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    // Also covers selection chrome that routes directly to the document view, bypassing the scroll view's hit test.
    XSEditorViewController *editor = self.editor;
    if (editor && (hit == self || hit == editor->_content)) [editor preparePanAtOverlayPoint:point event:event];
    return hit == self ? nil : hit;
}
@end

@interface XSEditorViewController () <UIScrollViewDelegate>
@end

@implementation XSDocumentView
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) [self.editor touchBegan:t event:event];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) [self.editor touchMoved:t event:event];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) [self.editor touchEnded:t event:event cancelled:NO];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) [self.editor touchEnded:t event:event cancelled:YES];
}
@end

@implementation XSEditorViewController

@synthesize settings = _settings;

- (instancetype)initWithDocument:(XSDocument *)document { return [self initWithDocument:document page:-1]; }

- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page {
    return [self initWithDocument:document page:page editing:NO];
}

static NSHashTable<XSEditorViewController *> *OpenEditors(void) {
    static NSHashTable *editors;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ editors = [NSHashTable weakObjectsHashTable]; });
    return editors;
}

+ (XSEditorViewController *)editorShowing:(NSURL *)note {
    NSString *path = note.URLByStandardizingPath.path;
    for (XSEditorViewController *e in OpenEditors()) {
        if (e.navigationController && [e.document.url.URLByStandardizingPath.path isEqualToString:path]) return e;
    }
    return nil;
}

- (instancetype)initWithDocument:(XSDocument *)document page:(NSInteger)page editing:(BOOL)editing {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        [OpenEditors() addObject:self];
        _compactEditing = editing;
        _document = document;
        _pendingPage = page >= 0 && page < document.pageCount ? page : -1;
        _pageViews = [NSMutableDictionary new];
        _tools = [NSMutableDictionary new];
        _settings = [XSToolSettings load];
        _settings.colorPalette = document.colorPalette;
        document.undoManager.groupsByEvent = NO;   // every change is one step, grouped where it is registered
        self.title = document.url.URLByDeletingPathExtension.lastPathComponent;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _history = [XSViewHistory new];
    self.view.backgroundColor = UIColor.secondarySystemBackgroundColor;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.delegate = self;
    _scroll.scrollsToTop = NO;   // an accidental status-bar tap must not lose the place in the note
    _scroll.minimumZoomScale = 0.4;   // below the width: several pages in sight, centred (+Navigation)
    _scroll.maximumZoomScale = 6;
    _scroll.delaysContentTouches = NO;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    // fingers pan and zoom; the Pencil never scrolls (it writes)
    _scroll.panGestureRecognizer.allowedTouchTypes = @[@(UITouchTypeDirect), @(UITouchTypeIndirectPointer)];
    _scroll.pinchGestureRecognizer.allowedTouchTypes = @[@(UITouchTypeDirect)];
    [self.view addSubview:_scroll];
    _content = [XSDocumentView new];
    _content.multipleTouchEnabled = YES;   // deliver the second finger so an unfinished selection drag is cancelled
    _content.editor = self;
    [_scroll addSubview:_content];
    _overlay = [[XSOverlayView alloc] initWithFrame:self.view.bounds];
    ((XSOverlayView *)_overlay).editor = self;
    _overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_overlay];

    _pageLabel = [UILabel new];
    _pageLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleFootnote]
                       scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold] maximumPointSize:22];
    _pageLabel.adjustsFontForContentSizeCategory = YES;
    _pageLabel.textColor = UIColor.secondaryLabelColor;
    _pageLabel.backgroundColor = [UIColor.systemBackgroundColor colorWithAlphaComponent:0.85];
    _pageLabel.textAlignment = NSTextAlignmentCenter;
    _pageLabel.layer.cornerRadius = 12;
    _pageLabel.clipsToBounds = YES;
    _pageLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_pageLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_pageLabel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_pageLabel.heightAnchor constraintGreaterThanOrEqualToConstant:24],
        [_pageLabel.widthAnchor constraintGreaterThanOrEqualToConstant:110],
    ]];
    [self installPalettes];
    _debugOverlay = [XSDebugOverlay new];
    _debugOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    _debugOverlay.hidden = !XSDebugOverlay.enabled;
    [self.view addSubview:_debugOverlay];
    [NSLayoutConstraint activateConstraints:@[
        [_debugOverlay.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-44],
        [_debugOverlay.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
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
    [nc addObserver:self selector:@selector(documentChangedOutside) name:XSDocumentChangedOutside object:_document];
    [_document watchFile];
    [nc addObserver:self selector:@selector(defaultsChanged) name:NSUserDefaultsDidChangeNotification object:nil];
    [XSSyncCenter.shared documentOpened:_document];
    [self registerForTraitChanges:@[UITraitHorizontalSizeClass.class] withAction:@selector(applySizeClass)];
    [self setupPictureDrop];
    [self installInput];
    [self applySizeClass];
    [self updateUndo];
}

- (void)dealloc {
    [_document stopWatchingFile];   // the coordinator holds a watching document
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateContentPop];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self becomeFirstResponder];   // Cmd-V pastes a picture (+Pictures)
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self finishTool];
    self.navigationController.interactiveContentPopGestureRecognizer.enabled = YES;   // the library swipes back as usual
    BOOL closing = self.isMovingFromParentViewController;
    XSDocument *doc = _document;
    [XSLibrary.shared setLastPage:_currentPage of:doc.url];   // it opens here again
    [self saveThen:^{
        if (!closing) return;
        [doc stopWatchingFile];
        [XSSyncCenter.shared documentClosed:doc];   // closed and saved: its workspace syncs
        [XSSearchIndexer.shared noteChanged:doc.url];   // and its new pages are read for the search
    }];
}

- (void)save {
    [self finishTool];   // a text being written is saved too
    [self saveThen:nil];
}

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

// The Settings app's switch (Messwerte anzeigen) changed while the app was away.
- (void)defaultsChanged {
    BOOL on = XSDebugOverlay.enabled;
    if (_debugOverlay.hidden == on) _debugOverlay.hidden = !on;
}

#pragma mark - Tools

- (id<XSEditorTool>)tool {
    if (![self editable]) return nil;
    XSTool kind = _settings.tool;
    id<XSEditorTool> tool = _tools[@(kind)];
    if (!tool) {
        Class cls = kind == XSToolEraser ? XSEraserTool.class : kind == XSToolLasso ? XSLassoTool.class
                  : kind == XSToolShape ? XSShapeTool.class : kind == XSToolText ? XSTextTool.class
                  : kind == XSToolLaser ? XSLaserTool.class : XSInkTool.class;
        // pen, pencil and highlighter share one (the settings differ)
        if (kind == XSToolPen || kind == XSToolHighlighter || kind == XSToolPencil) {
            tool = _tools[@(XSToolPen)] ?: _tools[@(XSToolHighlighter)] ?: _tools[@(XSToolPencil)];
        }
        if (!tool) tool = [(id<XSEditorTool>)[cls alloc] initWithHost:self];
        _tools[@(kind)] = tool;
    }
    return tool;
}

- (void)finishTool {
    for (id<XSEditorTool> t in _tools.allValues) [t finish];
    [self resetPencil];
    [self updateUndo];
}

- (void)selectTool:(XSTool)tool {
    if (tool != _settings.tool) [self finishTool];
    _settings.tool = tool;
    [self applyInputPolicy];
    [_palette refresh];
    [_compactPalette refresh];
}

#pragma mark - XSEditorHost

- (UIView *)overlayView { return _overlay; }
- (CGFloat)zoomScale { return _scroll.zoomScale; }
- (XSPageView *)pageViewOfPage:(NSInteger)page { return _pageViews[@(page)]; }
- (XSPageView *)pageViewAtOverlayPoint:(CGPoint)point { return [self pageAtContentPoint:[_overlay convertPoint:point toView:_content]]; }

- (BOOL)rulerEdgeNear:(CGPoint)point inView:(UIView *)view a:(CGPoint *)a b:(CGPoint *)b {
    return _ruler && [_ruler edgeNear:point inView:view a:a b:b];
}

- (void)toolHint:(NSString *)text { [self showHUD:text]; }

- (BOOL)protractorRimNear:(CGPoint)point inView:(UIView *)view center:(CGPoint *)center radius:(CGFloat *)radius {
    return _protractor && [_protractor rimNear:point inView:view center:center radius:radius];
}

#pragma mark - Ruler and protractor

- (BOOL)rulerShown { return _ruler != nil; }

- (void)toggleRuler {
    if (_ruler) {
        [_ruler removeFromSuperview];
        _ruler = nil;
    } else {
        [_protractor removeFromSuperview];
        _protractor = nil;
        _ruler = [[XSRuler alloc] initWithTarget:(id<XSRulerPencilTarget>)self];
        _ruler.center = CGPointMake(CGRectGetMidX(_scroll.frame), CGRectGetMidY(_scroll.frame));
        [self.view insertSubview:_ruler aboveSubview:_scroll];
        [self updateRulerScale];
    }
    [self configureBars];
}

- (BOOL)protractorShown { return _protractor != nil; }

- (void)toggleProtractor {
    if (_protractor) {
        [_protractor removeFromSuperview];
        _protractor = nil;
    } else {
        [_ruler removeFromSuperview];
        _ruler = nil;
        _protractor = [[XSProtractor alloc] initWithTarget:(id<XSRulerPencilTarget>)self];
        _protractor.center = CGPointMake(CGRectGetMidX(_scroll.frame), CGRectGetMidY(_scroll.frame));
        [self.view insertSubview:_protractor aboveSubview:_scroll];
        [self updateRulerScale];
    }
    [self configureBars];
}

- (void)updateRulerScale {
    _protractor.pointsPerMillimetre = 72 / 25.4 * _unit * _scroll.zoomScale;
    _ruler.pointsPerMillimetre = 72 / 25.4 * _unit * _scroll.zoomScale;
}

- (void)toolChangedDocument {
    [self updateUndo];
    if (!self.isFirstResponder && self.view.window) [self becomeFirstResponder];   // the keyboard's commands again (after a text)
}

- (XSPageView *)pageAtContentPoint:(CGPoint)p {
    for (XSPageView *v in _pageViews.allValues) if (CGRectContainsPoint(v.frame, p)) return v;
    return nil;
}

#pragma mark - Layout

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect frame = self.view.bounds;
    frame.size.width -= [self sidebarWidth];
    if (!CGRectEqualToRect(_scroll.frame, frame)) _scroll.frame = frame;
    CGFloat bottom = [self paletteInset];   // the last page scrolls above the compact palette
    if (_scroll.contentInset.bottom != bottom) {
        UIEdgeInsets inset = _scroll.contentInset;
        inset.bottom = bottom;
        _scroll.contentInset = inset;
        _scroll.verticalScrollIndicatorInsets = inset;
    }
    // the width the pages fit: the safe area's, never minus centerContent's insets (they depend on this width - the
    // pages shifted right, and every layout pass re-laid them out and jumped to a page top; TestFlight feedback
    // "Scrolling rastet beim Loslassen auf nächste Seite ein")
    CGFloat width = _scroll.bounds.size.width - [self safeSideInsets];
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
    [self updateRulerScale];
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
    [self finishTool];   // tools hold page views
    // Zoom and content-size setters call the scroll delegate synchronously. Until the new layout is complete,
    // no callback may use the old frames or views: a deleted page's index may no longer exist in the document.
    _frames = nil;
    for (XSPageView *v in _pageViews.allValues) [v removeFromSuperview];
    [_pageViews removeAllObjects];
    CGFloat maxWidth = 1;
    for (NSInteger i = 0; i < _document.pageCount; i++) maxWidth = MAX(maxWidth, [_document sizeOfPage:i].width);
    CGFloat side = [self regular] ? 82 : 8;   // room for the palette at the side (never changes with editing: no jumps)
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
    _content.frame = CGRectMake(0, 0, width, y + 40);
    _scroll.contentSize = _content.frame.size;
    _scroll.zoomScale = zoom;
    [self centerContent];
    _frames = frames;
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
    NSInteger active = [self editable] ? self.tool.activePage : -1;
    for (NSNumber *k in _pageViews.allKeys) {
        if ([wanted containsObject:k] || k.integerValue == active) continue;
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

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self updateVisiblePages];
    [self viewportChanged];
}

- (void)scrollViewDidZoom:(UIScrollView *)scrollView {
    [self centerContent];
    [self viewportChanged];
    [self updateRulerScale];
}

- (void)scrollViewDidEndZooming:(UIScrollView *)scrollView withView:(UIView *)view atScale:(CGFloat)scale {
    [self updateVisiblePages];
    for (id<XSEditorTool> t in _tools.allValues) {
        if ([(NSObject *)t isKindOfClass:XSLassoTool.class]) [(XSLassoTool *)t zoomEnded];
    }
}

- (void)viewportChanged {
    for (id<XSEditorTool> t in _tools.allValues) {
        if ([t respondsToSelector:@selector(viewportChanged)]) [t viewportChanged];
    }
}

#pragma mark - Commands

- (void)documentChanged:(NSNotification *)n { [self updateUndo]; }

- (void)updateUndo {
    BOOL canUndo = _document.undoManager.canUndo, canRedo = _document.undoManager.canRedo;
    _undo.enabled = canUndo;
    _redo.enabled = canRedo;
    [_compactPalette setCanUndo:canUndo canRedo:canRedo];
}

// Whatever a tool has open is finished first (it may add a step: a text being written is undone as a whole).
- (void)undo {
    [self finishTool];
    if (_document.undoManager.canUndo) [_document.undoManager undo];
    [self updateUndo];
}

- (void)redo {
    [self finishTool];
    if (_document.undoManager.canRedo) [_document.undoManager redo];
    [self updateUndo];
}

// Pages were inserted, removed or moved (navigator, undo): laid out again, the page concerned in sight.
- (void)pagesChanged:(NSNotification *)n {
    _frames = nil;   // the document's order already changed; callbacks must wait for relayout
    [self finishTool];
    if (_pdfLoaded && !_pdfSelection) {   // pages of another PDF may have been appended to the background PDF (+Pdf)
        _pdfLoaded = NO;
        _pdfBackground = nil;
        [self configureBars];
    }
    NSInteger show = [n.userInfo[XSPageKey] integerValue];
    [_history clear];          // Zurück would go to another page now
    [self updateBackButton];
    [self relayout];
    [self goToPage:show animated:NO];
    [self updateUndo];
}

@end
