// The editor's page navigator and full screen. Regular width: the navigator is a sidebar at the trailing edge (the pages
// make room for it); compact width: a sheet. Full screen hides the bars and the status bar; a button in the corner
// (always visible) brings them back.
#import "XSEditorViewController+Private.h"

#import "XSPageNavigator.h"

static const CGFloat kSidebarWidth = 210;

@interface XSEditorViewController (PagesNavigatorDelegate) <XSPageNavigatorDelegate>
@end

@implementation XSEditorViewController (Pages)

- (XSPageNavigator *)navigator {
    if (!_navigator) {
        _navigator = [[XSPageNavigator alloc] initWithDocument:self.document];
        _navigator.delegate = self;
    }
    _navigator.editable = [self fullEditor];
    _navigator.currentPage = self.currentPage;
    return _navigator;
}

- (CGFloat)sidebarWidth { return _sidebarShown && !_fullScreen && [self regular] ? kSidebarWidth : 0; }

- (void)showNavigator {
    if ([self regular]) {
        _sidebarShown = !_sidebarShown;
        [self layoutSidebar];
        [self.view setNeedsLayout];
        [UIView animateWithDuration:0.25 animations:^{ [self.view layoutIfNeeded]; }];
        return;
    }
    XSPageNavigator *nav = [self navigator];
    if (nav.parentViewController) [self removeSidebar];
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:nav];
    // the navigator has its own header; hidden on the sheet's own bar - never on the editor's (as the sidebar child its
    // navigationController is the editor's: hiding there left the editor without its bar, TestFlight feedback)
    sheet.navigationBarHidden = YES;
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent,
                                                  UISheetPresentationControllerDetent.largeDetent];
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)removeSidebar {
    if (!_navigator.parentViewController) return;
    [_navigator willMoveToParentViewController:nil];
    [_navigator.view removeFromSuperview];
    [_navigator removeFromParentViewController];
}

// The sidebar is a child at the trailing edge while it is shown in regular width.
- (void)layoutSidebar {
    BOOL want = [self sidebarWidth] > 0;
    if (!want) {
        if (_navigator.parentViewController == self) [self removeSidebar];
        return;
    }
    if (self.presentedViewController && _navigator.navigationController.presentingViewController == self)
        [self dismissViewControllerAnimated:NO completion:nil];
    XSPageNavigator *nav = [self navigator];
    if (nav.parentViewController != self) {
        if (nav.parentViewController) [nav.navigationController setViewControllers:@[] animated:NO];
        [self addChildViewController:nav];
        nav.view.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:nav.view];
        [NSLayoutConstraint activateConstraints:@[
            [nav.view.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
            [nav.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
            [nav.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [nav.view.widthAnchor constraintEqualToConstant:kSidebarWidth],
        ]];
        [nav didMoveToParentViewController:self];
    }
}

#pragma mark - Full screen

- (void)toggleFullScreen {
    _fullScreen = !_fullScreen;
    [self.navigationController setNavigationBarHidden:_fullScreen animated:YES];
    _pageLabel.hidden = _fullScreen;
    if (_fullScreen && !_exitFullScreen) {
        UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
        c.image = [UIImage systemImageNamed:@"arrow.down.right.and.arrow.up.left"];
        c.title = @"Vollbild beenden";
        c.imagePadding = 6;
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        c.baseBackgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:0.92];
        c.baseForegroundColor = UIColor.labelColor;
        _exitFullScreen = [UIButton buttonWithConfiguration:c primaryAction:nil];
        [_exitFullScreen addTarget:self action:@selector(toggleFullScreen) forControlEvents:UIControlEventTouchUpInside];
        _exitFullScreen.layer.shadowOpacity = 0.15;
        _exitFullScreen.layer.shadowRadius = 4;
        _exitFullScreen.layer.shadowOffset = CGSizeMake(0, 1);
        _exitFullScreen.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:_exitFullScreen];
        UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [_exitFullScreen.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
            [_exitFullScreen.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        ]];
    }
    _exitFullScreen.hidden = !_fullScreen;
    [self.view bringSubviewToFront:_exitFullScreen];
    [self setNeedsStatusBarAppearanceUpdate];
    [self layoutSidebar];
    [self.view setNeedsLayout];
}

- (BOOL)prefersStatusBarHidden { return _fullScreen; }
- (BOOL)prefersHomeIndicatorAutoHidden { return _fullScreen; }

@end

@implementation XSEditorViewController (PagesNavigatorDelegate)

- (void)navigator:(XSPageNavigator *)navigator goToPage:(NSInteger)index {
    [self jumpToPage:index];
    if (navigator.navigationController.presentingViewController == self && ![self regular]) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)navigatorDidClose:(XSPageNavigator *)navigator {
    if (_sidebarShown) [self showNavigator];
    else [self dismissViewControllerAnimated:YES completion:nil];
}

@end
