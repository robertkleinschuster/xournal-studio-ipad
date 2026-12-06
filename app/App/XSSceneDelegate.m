#import "XSSceneDelegate.h"

#import "XSLibrary.h"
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
