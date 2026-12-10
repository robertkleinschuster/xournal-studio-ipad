#import "XSSceneDelegate.h"

#import "XSLibrary.h"
#import "XSDocument.h"
#import "XSEditorViewController.h"
#import "XSLibraryViewController.h"

@implementation XSSceneDelegate {
    XSLibraryViewController *_library;
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UIWindowScene *ws = (UIWindowScene *)scene;
    _library = [[XSLibraryViewController alloc] initWithFolder:XSLibrary.shared.root];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:_library];
    nav.navigationBar.prefersLargeTitles = YES;
    self.window = [[UIWindow alloc] initWithWindowScene:ws];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    if (options.URLContexts.count) [self open:options.URLContexts];
    if (options.shortcutItem) [self perform:options.shortcutItem];
    // a window of a note: asked for ("In neuem Fenster öffnen", a dragged note) or brought back after a relaunch
    NSUserActivity *activity = options.userActivities.anyObject ?: session.stateRestorationActivity;
    if ([activity.activityType isEqualToString:XSNoteActivityType]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self showNote:activity]; });
    }
}

- (void)showNote:(NSUserActivity *)activity {
    NSString *path = activity.userInfo[@"note"];
    if (![path isKindOfClass:NSString.class]) return;
    NSURL *url = [XSLibrary.shared urlOfStoredPath:path];
    if (![NSFileManager.defaultManager fileExistsAtPath:url.path]) return;
    [_library openURL:url page:[activity.userInfo[@"page"] integerValue]];
}

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)activity {
    if ([activity.activityType isEqualToString:XSNoteActivityType]) [self showNote:activity];
}

// The note this window shows, to bring the window back with it after a relaunch.
- (NSUserActivity *)stateRestorationActivityForScene:(UIScene *)scene {
    UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
    for (UIViewController *vc in nav.viewControllers.reverseObjectEnumerator) {
        if (![vc isKindOfClass:XSEditorViewController.class]) continue;
        XSEditorViewController *editor = (XSEditorViewController *)vc;
        return [XSLibraryViewController activityForNote:editor.document.url page:editor.currentPage];
    }
    return nil;
}

// The home screen's quick action (Info.plist UIApplicationShortcutItems): "Schnellnotiz" in the library's root.
- (void)windowScene:(UIWindowScene *)scene performActionForShortcutItem:(UIApplicationShortcutItem *)item
  completionHandler:(void (^)(BOOL))completion {
    completion([self perform:item]);
}

- (BOOL)perform:(UIApplicationShortcutItem *)item {
    if (![item.type isEqualToString:@"tools.robs.xournalstudio.quicknote"]) return NO;
    UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
    [nav popToRootViewControllerAnimated:NO];
    dispatch_async(dispatch_get_main_queue(), ^{ [self->_library quickNote]; });
    return YES;
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)contexts { [self open:contexts]; }

- (void)open:(NSSet<UIOpenURLContext *> *)contexts {
    NSMutableArray *urls = [NSMutableArray new];
    for (UIOpenURLContext *c in contexts) if (c.URL.isFileURL) [urls addObject:c.URL];
    if (!urls.count) return;
    UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
    [nav popToRootViewControllerAnimated:NO];
    dispatch_async(dispatch_get_main_queue(), ^{ [self->_library importFromOutside:urls]; });
}

@end
