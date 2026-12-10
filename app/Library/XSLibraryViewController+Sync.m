// The library's part in the git sync (docs/git-sync.md "In the library"): the sync button (its symbol is the state
// of the workspace shown, or of all at the top), its menu, the folders' sync actions, the badges, and the notice when
// a sync ran into a conflict.
#import "XSLibraryViewController+Private.h"

#import "XSDiscardFlow.h"
#import "XSSyncCenter.h"
#import "XSSyncSetupViewController.h"
#import "XSSyncSheetViewController.h"
#import "XSToast.h"

static NSString *PathOf(NSURL *url) { return url.URLByStandardizingPath.path; }

@implementation XSLibraryViewController (Sync)

#pragma mark - State

// The workspaces the folder shown is about: the one it is in, else every one below it.
- (NSArray<NSString *> *)shownWorkspaces {
    XSSyncCenter *center = XSSyncCenter.shared;
    NSString *own = [center workspaceOf:self.folder];
    if (own) return @[own];
    NSString *folder = PathOf(self.folder);
    NSMutableArray *below = [NSMutableArray new];
    for (NSString *root in center.workspaces) if ([root hasPrefix:[folder stringByAppendingString:@"/"]]) [below addObject:root];
    return below;
}

- (XSSyncItemState)shownState {
    XSSyncItemState worst = XSSyncItemNone;
    for (NSString *root in [self shownWorkspaces]) worst = MAX(worst, [XSSyncCenter.shared stateOf:[NSURL fileURLWithPath:root]]);
    return worst;
}

- (BOOL)syncingShown {
    for (NSString *root in [self shownWorkspaces]) if ([XSSyncCenter.shared isSyncing:root]) return YES;
    return NO;
}

- (BOOL)refuseWhileSyncing:(NSArray<NSURL *> *)places {
    XSSyncCenter *center = XSSyncCenter.shared;
    for (NSURL *place in places) {
        NSString *path = PathOf(place);
        for (NSString *root in center.workspaces) {
            if (![center isSyncing:root]) continue;
            BOOL inside = [path isEqualToString:root] || [path hasPrefix:[root stringByAppendingString:@"/"]];
            BOOL holds = [root hasPrefix:[path stringByAppendingString:@"/"]];
            if (!inside && !holds) continue;
            [XSToast show:[NSString stringWithFormat:@"„%@“ wird gerade synchronisiert – bitte gleich noch einmal versuchen.",
                                                     root.lastPathComponent]
                       in:self.view action:nil handler:nil];
            return YES;
        }
    }
    return NO;
}

#pragma mark - The button

- (UIBarButtonItem *)makeSyncButton {
    __weak XSLibraryViewController *weakSelf = self;
    UIDeferredMenuElement *items = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        completion([weakSelf syncMenu] ?: @[]);
    }];
    UIBarButtonItem *button = [[UIBarButtonItem alloc] initWithImage:nil menu:[UIMenu menuWithChildren:@[items]]];
    button.title = @"Synchronisierung";   // named in the bar's overflow menu (iPhone)
    return button;
}

- (void)updateSyncButton {
    XSSyncItemState state = [self shownState];
    BOOL syncing = [self syncingShown];
    NSString *symbol = syncing ? @"arrow.triangle.2.circlepath.icloud"
        : state == XSSyncItemConflict ? @"exclamationmark.icloud.fill"
        : state == XSSyncItemPending ? @"arrow.triangle.2.circlepath.icloud"
        : state == XSSyncItemSynced ? @"checkmark.icloud" : @"icloud";
    self.syncButton.image = [UIImage systemImageNamed:symbol];
    self.syncButton.tintColor = state == XSSyncItemConflict ? UIColor.systemRedColor : nil;
    self.syncButton.accessibilityLabel = [NSString stringWithFormat:@"Synchronisierung, %@", syncing ? @"läuft"
        : state == XSSyncItemConflict ? @"Konflikt" : state == XSSyncItemPending ? @"ausstehend"
        : state == XSSyncItemSynced ? @"synchronisiert" : @"nicht eingerichtet"];
}

- (NSArray<UIMenuElement *> *)syncMenu {
    __weak XSLibraryViewController *weakSelf = self;
    XSSyncCenter *center = XSSyncCenter.shared;
    NSMutableArray<UIMenuElement *> *out = [NSMutableArray new];
    for (NSString *root in [self shownWorkspaces]) {
        XSWorkspaceState *state = [center stateOfWorkspace:root];
        NSString *title = [root isEqualToString:PathOf(XSLibrary.shared.root)] ? @"Bibliothek" : root.lastPathComponent;
        NSString *counts = state.countsText.length ? [NSString stringWithFormat:@" (%@)", state.countsText] : @"";
        NSMutableArray *children = [[XSSyncSheetViewController gitActionsFor:root from:self] mutableCopy];
        if (state.conflicts.count) {
            UIAction *resolve = [UIAction actionWithTitle:@"Konflikt lösen …" image:[UIImage systemImageNamed:@"exclamationmark.triangle"]
                identifier:nil handler:^(UIAction *a) {
                [XSSyncSheetViewController askResolutionFor:root from:weakSelf source:weakSelf.syncButton];
            }];
            resolve.attributes = UIMenuElementAttributesDestructive;
            [children addObject:resolve];
        }
        [children addObject:[UIAction actionWithTitle:@"Details …" image:[UIImage systemImageNamed:@"info.circle"] identifier:nil
            handler:^(UIAction *a) { [weakSelf presentViewController:[XSSyncSheetViewController sheetFor:root] animated:YES completion:nil]; }]];
        if (state.changedFiles) [children addObject:[self discardActionFor:[NSURL fileURLWithPath:root] name:title all:YES]];
        [out addObject:[UIMenu menuWithTitle:[title stringByAppendingString:counts] image:nil identifier:nil
                                     options:UIMenuOptionsDisplayInline children:children]];
    }
    if (![center workspaceOf:self.folder]) {
        NSMutableArray *setup = [NSMutableArray arrayWithObject:
            [UIAction actionWithTitle:@"Aus Git klonen …" image:[UIImage systemImageNamed:@"square.and.arrow.down.on.square"] identifier:nil
                handler:^(UIAction *a) { [weakSelf setUpSync:XSSyncSetupClone folder:weakSelf.folder]; }]];
        if (![self shownWorkspaces].count) {
            [setup addObject:[UIAction actionWithTitle:@"Diesen Ordner mit Git verbinden …" image:[UIImage systemImageNamed:@"link.icloud"]
                identifier:nil handler:^(UIAction *a) { [weakSelf setUpSync:XSSyncSetupConnect folder:weakSelf.folder]; }]];
        }
        [out addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:setup]];
    }
    return out;
}

#pragma mark - Actions

- (void)syncNow:(NSString *)root {
    __weak XSLibraryViewController *weakSelf = self;
    [XSSyncCenter.shared syncNow:root completion:^(NSError *error) {
        XSLibraryViewController *s = weakSelf;
        if (!s) return;
        if (error.code == XSSyncFailureConflict && error) { [s noticeConflict:root error:error]; return; }
        [XSToast show:error ? error.localizedDescription : @"Synchronisiert." in:s.view action:nil handler:nil];
    }];
}

- (void)setUpSync:(XSSyncSetupMode)mode folder:(NSURL *)folder {
    __weak XSLibraryViewController *weakSelf = self;
    UIViewController *form = [XSSyncSetupViewController sheetWithMode:mode folder:folder done:^(NSURL *workspace) {
        XSLibraryViewController *s = weakSelf;
        [s reload];
        [XSToast show:[NSString stringWithFormat:@"„%@“ wird jetzt synchronisiert.", workspace.lastPathComponent]
                   in:s.view action:nil handler:nil];
    }];
    [self presentViewController:form animated:YES completion:nil];
}

// "Änderungen verwerfen …" (XSDiscardFlow): the Windows explorer's command, for a file, a folder or a whole workspace.
- (UIAction *)discardActionFor:(NSURL *)url name:(NSString *)name all:(BOOL)all {
    __weak XSLibraryViewController *weakSelf = self;
    UIAction *a = [UIAction actionWithTitle:all ? @"Alle Änderungen verwerfen …" : @"Änderungen verwerfen …"
                                      image:[UIImage systemImageNamed:@"arrow.uturn.backward.circle"] identifier:nil
                                    handler:^(UIAction *x) {
        XSLibraryViewController *s = weakSelf;
        if (s) [XSDiscardFlow discard:url name:name from:s];
    }];
    a.attributes = UIMenuElementAttributesDestructive;
    return a;
}

- (NSArray<UIMenuElement *> *)syncMenuElementsFor:(XSItem *)item {
    __weak XSLibraryViewController *weakSelf = self;
    XSSyncCenter *center = XSSyncCenter.shared;
    NSString *path = PathOf(item.url);
    // anything in a workspace that is not synchronised yet: its changes since the last sync can be discarded
    BOOL pending = [center workspaceOf:item.url] && [center stateOf:item.url] != XSSyncItemSynced;
    UIAction *discard = pending ? [self discardActionFor:item.url name:item.name all:NO] : nil;
    if (item.kind != XSItemFolder) return discard ? @[discard] : @[];
    if ([center.workspaces containsObject:path]) {
        NSMutableArray *actions = [NSMutableArray arrayWithObject:[UIMenu menuWithTitle:@"Git" image:[UIImage systemImageNamed:@"arrow.triangle.branch"]
            identifier:nil options:0 children:[XSSyncSheetViewController gitActionsFor:path from:self]]];
        [actions addObject:[UIAction actionWithTitle:@"Synchronisierung …" image:[UIImage systemImageNamed:@"icloud"] identifier:nil
            handler:^(UIAction *a) { [weakSelf presentViewController:[XSSyncSheetViewController sheetFor:path] animated:YES completion:nil]; }]];
        if (discard) [actions addObject:discard];
        return actions;
    }
    if ([center workspaceOf:item.url]) return discard ? @[discard] : @[];   // inside a workspace: it syncs with it
    for (NSString *root in center.workspaces) if ([root hasPrefix:[path stringByAppendingString:@"/"]]) return @[];
    return @[[UIAction actionWithTitle:@"Mit Git verbinden …" image:[UIImage systemImageNamed:@"link.icloud"] identifier:nil
        handler:^(UIAction *a) { [weakSelf setUpSync:XSSyncSetupConnect folder:item.url]; }]];
}

#pragma mark - Following the sync

- (void)observeSync {
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(syncChanged) name:XSSyncDidChange object:nil];
    [self updateSyncButton];
}

- (void)syncChanged {
    [self updateSyncButton];
    NSDiffableDataSourceSnapshot *snap = [self.source snapshot];
    if (snap.numberOfItems) {
        [snap reconfigureItemsWithIdentifiers:snap.itemIdentifiers];   // the badges
        [self.source applySnapshot:snap animatingDifferences:NO];
    }
    for (NSString *root in [self shownWorkspaces]) {
        NSError *error = [XSSyncCenter.shared lastErrorOf:root];
        if (error.code == XSSyncFailureConflict || error.code == XSSyncFailureSignIn) [self noticeConflict:root error:error];
    }
}

// A conflict or a refused sign-in needs the user: said once per occurrence, by the library on screen.
- (void)noticeConflict:(NSString *)root error:(NSError *)error {
    static NSMapTable<NSString *, NSError *> *noticed;
    if (!noticed) noticed = [NSMapTable strongToWeakObjectsMapTable];
    if ([noticed objectForKey:root] == error || !self.view.window || self.presentedViewController) return;
    [noticed setObject:error forKey:root];
    __weak XSLibraryViewController *weakSelf = self;
    BOOL conflict = error.code == XSSyncFailureConflict;
    [XSToast show:error.localizedDescription in:self.view action:conflict ? @"Lösen" : @"Anmelden" handler:^{
        XSLibraryViewController *s = weakSelf;
        if (!s) return;
        if (conflict) [XSSyncSheetViewController askResolutionFor:root from:s source:s.syncButton];
        else [XSSyncSheetViewController askSignInFor:root from:s];
    }];
}

@end
