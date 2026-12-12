// The editor and the note's background PDF (docs/pdf.md): the outline ("Inhaltsverzeichnis" in the bar), links (a
// finger tap: a page of the PDF is scrolled to, a web address opens in the app's browser sheet) and its text (a finger
// held on a word selects it in every tool, moving extends the selection; "Kopieren", "Ganze Seite").
// The Pencil always writes.
#import "XSEditorViewController+Private.h"

#import "XSDocument.h"
#import "XSPageView.h"
#import "XSPdfBackground.h"
#import "XSPdfOutlineViewController.h"
#import "XSPdfSelectionView.h"

#import <SafariServices/SafariServices.h>

@implementation XSEditorViewController (Pdf)

- (XSPdfBackground *)pdfBackground {
    if (!_pdfLoaded) {
        _pdfLoaded = YES;
        NSURL *url = self.document.pdfURL;
        _pdfBackground = url ? [XSPdfBackground backgroundWithURL:url] : nil;
    }
    return _pdfBackground;
}

- (void)installPdfInput {
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(pdfHold:)];
    hold.allowedTouchTypes = @[@(UITouchTypeDirect)];
    hold.minimumPressDuration = 0.45;
    hold.delegate = self;
    _pdfHold = hold;
    [_content addGestureRecognizer:hold];
    UIEditMenuInteraction *menu = [[UIEditMenuInteraction alloc] initWithDelegate:self];
    _pdfMenu = menu;
    [_content addInteraction:menu];
}

/// The page view and PDF page under a point of the content; NO where no PDF page is.
- (BOOL)pdfPageAt:(CGPoint)contentPoint view:(XSPageView **)view pdfPage:(NSInteger *)pdfPage point:(CGPoint *)point {
    if (!self.document.pdfURL) return NO;
    XSPageView *page = [self pageAtContentPoint:contentPoint];
    if (!page) return NO;
    NSInteger n = [self.document pdfPageOfPage:page.currentIndex];
    if (n < 0 || ![self pdfBackground]) return NO;
    CGPoint p = [_content convertPoint:contentPoint toView:page];
    *view = page;
    *pdfPage = n;
    *point = CGPointMake(p.x / page.unit, p.y / page.unit);
    return YES;
}

- (CGSize)sizeOf:(XSPageView *)page { return [self.document sizeOfPage:page.currentIndex]; }

#pragma mark - Outline

- (UIBarButtonItem *)outlineItem {
    if (![self pdfBackground].outline.count) return nil;
    UIBarButtonItem *b = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"list.bullet.indent"]
                                                          style:UIBarButtonItemStylePlain target:self action:@selector(showOutline:)];
    b.title = @"Inhaltsverzeichnis";
    b.accessibilityLabel = @"Inhaltsverzeichnis";
    return b;
}

- (void)showOutline:(UIBarButtonItem *)sender {
    XSDocument *doc = self.document;
    __weak XSEditorViewController *weakSelf = self;
    XSPdfOutlineViewController *outline = [[XSPdfOutlineViewController alloc] initWithOutline:[self pdfBackground].outline
        pageOf:^NSInteger(NSInteger pdfPage) { return [doc pageShowingPdfPage:pdfPage]; }
        go:^(NSInteger page) { [weakSelf jumpToPage:page]; }];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:outline];
    nav.modalPresentationStyle = UIModalPresentationPopover;
    nav.popoverPresentationController.barButtonItem = sender;
    UISheetPresentationController *sheet = nav.popoverPresentationController.adaptiveSheetPresentationController;
    sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.prefersGrabberVisible = YES;
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - Links

- (XSPdfLink *)pdfLinkAt:(CGPoint)contentPoint {
    XSPageView *view;
    NSInteger pdfPage;
    CGPoint p;
    if (![self pdfPageAt:contentPoint view:&view pdfPage:&pdfPage point:&p]) return nil;
    return [[self pdfBackground] linkAt:p pdfPage:pdfPage pageSize:[self sizeOf:view]];
}

- (void)followPdfLink:(XSPdfLink *)link {
    if (link.url) {
        NSString *scheme = link.url.scheme.lowercaseString;
        if ([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]) {
            SFSafariViewController *web = [[SFSafariViewController alloc] initWithURL:link.url];
            [self presentViewController:web animated:YES completion:nil];
        } else {
            [UIApplication.sharedApplication openURL:link.url options:@{} completionHandler:^(BOOL ok) {
                if (!ok) [self showHUD:@"Der Link lässt sich nicht öffnen"];
            }];
        }
        return;
    }
    NSInteger page = [self.document pageShowingPdfPage:link.pdfPage];
    if (page == NSNotFound) [self showHUD:[NSString stringWithFormat:@"PDF-Seite %ld ist nicht in der Notiz", (long)link.pdfPage + 1]];
    else [self jumpToPage:page];
}

#pragma mark - Text

- (BOOL)pdfHoldShouldBeginAt:(CGPoint)contentPoint {
    // A resting hand while the Pencil writes must never start a selection. A writing finger, however,
    // can turn into a text selection: the recognizer cancels that tool's unfinished action.
    if (_settings.tool == XSToolLasso && !XSSelectionAllowsFinger(_settings.selectionInput)) return NO;
    if (_writingTouch && _writingTouch.type == UITouchTypePencil) return NO;
    XSPageView *view;
    NSInteger pdfPage;
    CGPoint p;
    if (![self pdfPageAt:contentPoint view:&view pdfPage:&pdfPage point:&p]) return NO;
    return [[self pdfBackground] wordAt:p pdfPage:pdfPage pageSize:[self sizeOf:view]] != nil;
}

- (void)showPdfText:(XSPdfText *)text onPage:(XSPageView *)view {
    if (_pdfSelection.superview != view) {
        [_pdfSelection removeFromSuperview];
        _pdfSelection = [[XSPdfSelectionView alloc] initWithUnit:view.unit];
        _pdfSelection.frame = view.bounds;
        _pdfSelection.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [view addSubview:_pdfSelection];
    }
    _pdfSelection.text = text;
}

- (void)clearPdfSelection {
    [_pdfMenu dismissMenu];
    [_pdfSelection removeFromSuperview];
    _pdfSelection = nil;
}

- (BOOL)hasPdfSelection { return _pdfSelection.superview && _pdfSelection.text; }

- (void)pdfHold:(UILongPressGestureRecognizer *)g {
    XSPageView *view;
    NSInteger pdfPage;
    CGPoint p;
    CGPoint at = [g locationInView:_content];
    switch (g.state) {
        case UIGestureRecognizerStateBegan: {
            if (![self pdfPageAt:at view:&view pdfPage:&pdfPage point:&p]) return;
            [self abandonWriting:nil];
            [_pdfMenu dismissMenu];
            _scroll.panGestureRecognizer.enabled = NO;   // the finger now selects; it scrolls again when lifted
            _pdfAnchor = p;
            _pdfAnchorPage = view.pageID;
            [self showPdfText:[[self pdfBackground] wordAt:p pdfPage:pdfPage pageSize:[self sizeOf:view]] onPage:view];
            [[UISelectionFeedbackGenerator new] selectionChanged];
            break;
        }
        case UIGestureRecognizerStateChanged: {
            view = (XSPageView *)_pdfSelection.superview;
            if (!view || view.pageID != _pdfAnchorPage) return;
            CGPoint q = [g locationInView:view];
            p = CGPointMake(q.x / view.unit, q.y / view.unit);
            pdfPage = [self.document pdfPageOfPage:view.currentIndex];
            XSPdfText *text = [[self pdfBackground] textFrom:_pdfAnchor to:p pdfPage:pdfPage pageSize:[self sizeOf:view]];
            if (text) _pdfSelection.text = text;
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            _scroll.panGestureRecognizer.enabled = YES;
            [self applyInputPolicy];
            if ([self hasPdfSelection]) [self showPdfMenu];
            break;
        default:
            break;
    }
}

- (void)showPdfMenu {
    CGRect r = [_pdfSelection convertRect:_pdfSelection.selectionBounds toView:_content];
    if (CGRectIsNull(r)) return;
    UIEditMenuConfiguration *config = [UIEditMenuConfiguration configurationWithIdentifier:nil
                                                                            sourcePoint:CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r))];
    config.preferredArrowDirection = UIEditMenuArrowDirectionAutomatic;
    [_pdfMenu presentEditMenuWithConfiguration:config];
}

- (UIMenu *)editMenuInteraction:(UIEditMenuInteraction *)interaction menuForConfiguration:(UIEditMenuConfiguration *)configuration
               suggestedActions:(NSArray<UIMenuElement *> *)suggested {
    __weak XSEditorViewController *weakSelf = self;
    UIAction *copy = [UIAction actionWithTitle:@"Kopieren" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil
                                       handler:^(UIAction *a) { [weakSelf copyPdfSelection]; }];
    UIAction *all = [UIAction actionWithTitle:@"Ganze Seite" image:[UIImage systemImageNamed:@"selection.pin.in.out"] identifier:nil
                                      handler:^(UIAction *a) { [weakSelf selectWholePdfPage]; }];
    return [UIMenu menuWithChildren:@[copy, all]];
}

- (void)copyPdfSelection {
    NSString *s = _pdfSelection.text.string;
    if (!s.length) return;
    UIPasteboard.generalPasteboard.string = s;
    [self clearPdfSelection];
    [self showHUD:@"Text kopiert"];
}

- (void)selectWholePdfPage {
    XSPageView *view = (XSPageView *)_pdfSelection.superview;
    if (!view) return;
    NSInteger pdfPage = [self.document pdfPageOfPage:view.currentIndex];
    XSPdfText *text = [[self pdfBackground] textOfPdfPage:pdfPage pageSize:[self sizeOf:view]];
    if (!text) return;
    _pdfSelection.text = text;
    dispatch_async(dispatch_get_main_queue(), ^{ [self showPdfMenu]; });
}

@end
