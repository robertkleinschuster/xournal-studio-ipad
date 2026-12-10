// "In Notiz suchen" (XSNoteSearch): the hits in a popover beside the note (a sheet on the iPhone); a chosen hit's page
// comes into view and the hit is marked there for a few seconds. The popover stays open on the iPad, so one hit after
// the other can be looked at. docs/documents.md
#import "XSEditorViewController+Private.h"

#import "XSNoteSearch.h"
#import "XSPageView.h"
#import "XSPdfBackground.h"
#import "XSPdfSelectionView.h"

@interface XSEditorViewController (SearchDelegate) <XSNoteSearchDelegate>
@end

@implementation XSEditorViewController (Search)

- (void)showNoteSearch:(id)sender {
    if (self.presentedViewController) return;
    [self finishTool];
    XSNoteSearchViewController *search = [[XSNoteSearchViewController alloc] initWithDocument:self.document];
    search.delegate = self;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:search];
    nav.modalPresentationStyle = UIModalPresentationPopover;
    UIPopoverPresentationController *pop = nav.popoverPresentationController;
    if ([sender isKindOfClass:UIBarButtonItem.class]) pop.barButtonItem = sender;
    else {   // Cmd+F: from the bar's magnifier
        pop.sourceView = self.view;
        pop.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), self.view.safeAreaInsets.top, 1, 1);
    }
    pop.passthroughViews = @[self.view];   // the note stays usable (scrolling) beside the hits
    nav.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent,
                                                UISheetPresentationControllerDetent.largeDetent];
    [self presentViewController:nav animated:YES completion:nil];
}

@end

@implementation XSEditorViewController (SearchDelegate)

- (void)noteSearch:(XSNoteSearchViewController *)search chose:(XSNoteHit *)hit {
    if (self.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassCompact) {
        [self dismissViewControllerAnimated:YES completion:nil];   // a sheet would cover the hit
    }
    if (hit.page != self.currentPage) [self jumpToPage:hit.page];
    [self goToPage:hit.page animated:NO];
    [self.view layoutIfNeeded];
    XSPageView *view = [self pageViewOfPage:hit.page];
    [_searchMark removeFromSuperview];
    _searchMark = nil;
    if (!view || !hit.rects.count) return;
    _searchMark = [[XSPdfSelectionView alloc] initWithUnit:view.unit];
    _searchMark.tintColor = UIColor.systemYellowColor;
    _searchMark.frame = view.bounds;
    _searchMark.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _searchMark.text = [XSPdfText textWithString:hit.context rects:hit.rects];
    [view addSubview:_searchMark];
    // the hit itself in sight, not only its page's top
    CGRect r = [_searchMark convertRect:CGRectInset(_searchMark.selectionBounds, -40, -80) toView:_scroll];
    [_scroll scrollRectToVisible:r animated:YES];
    XSPdfSelectionView *mark = _searchMark;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.4 animations:^{ mark.alpha = 0; } completion:^(BOOL finished) { [mark removeFromSuperview]; }];
    });
}

@end
