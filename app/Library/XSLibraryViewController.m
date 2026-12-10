#import "XSLibraryViewController+Private.h"

#import "XSDocument.h"
#import "XSEditorViewController.h"
#import "XSFolderPicker.h"
#import "XSSearchResultsViewController.h"
#import "XSSyncCenter.h"
#import "XSTaskList.h"
#import "XSTaskReminders.h"
#import "XSTasksViewController.h"
#import "XSToast.h"
#import "XSUpdateBanner.h"
#import "XSUpdateCheck.h"

static NSString *const kSortKey = @"sort";

@interface XSLibraryViewController () <XSSearchResultsDelegate>
@end

@implementation XSLibraryViewController {
    UISegmentedControl *_scopes;
    XSSearchResultsViewController *_results;
    UIBarButtonItem *_select, *_moveSelected, *_trashSelected;
    UIBarButtonItem *_tasks;   // "Aufgaben": the folder's todo.txt (badge: due today or overdue)
    XSUpdateBanner *_banner;
    UIButton *_quickNote;   // floating at the bottom corner: within the thumb's reach on the iPhone
    NSURL *_opening;        // the note being read (openURL:page:), nil: none
}

- (instancetype)initWithFolder:(NSURL *)folder {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _folder = folder;
        BOOL root = [folder.URLByStandardizingPath.path isEqualToString:XSLibrary.shared.root.path];
        self.title = root ? @"Bibliothek" : folder.lastPathComponent;
        self.sort = (XSSort)[NSUserDefaults.standardUserDefaults integerForKey:kSortKey];
    }
    return self;
}

- (BOOL)isRoot { return [_folder.URLByStandardizingPath isEqual:XSLibrary.shared.root]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;

    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:
        ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> env) {
        CGFloat width = env.container.effectiveContentSize.width;
        NSInteger columns = MAX(2, (NSInteger)floor(width / 180));    // adapts to the width, not to the device
        CGFloat cell = (width - 20 * 2 - 18 * (columns - 1)) / columns;
        NSCollectionLayoutSize *itemSize = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0 / columns]
                                                                          heightDimension:[NSCollectionLayoutDimension absoluteDimension:cell * 1.3 + 44]];
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:itemSize];
        item.contentInsets = NSDirectionalEdgeInsetsMake(0, 9, 0, 9);
        NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:
            [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                           heightDimension:itemSize.heightDimension] subitems:@[item]];
        NSCollectionLayoutSection *s = [NSCollectionLayoutSection sectionWithGroup:group];
        s.interGroupSpacing = 22;
        s.contentInsets = NSDirectionalEdgeInsetsMake(12, 11, 30, 11);
        return s;
    }];
    _grid = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:layout];
    _grid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _grid.delegate = self;
    _grid.allowsMultipleSelectionDuringEditing = YES;
    _grid.alwaysBounceVertical = YES;
    _grid.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:_grid];

    UICollectionViewCellRegistration *reg = [UICollectionViewCellRegistration registrationWithCellClass:XSItemCell.class
        configurationHandler:^(XSItemCell *cell, NSIndexPath *ip, NSURL *url) {
        XSItem *item = self.items[url];
        if (item) [cell showItem:item favorite:[XSLibrary.shared isFavorite:item]];
        [cell showSync:[XSSyncCenter.shared stateOf:url]];
    }];
    _source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:_grid
        cellProvider:^UICollectionViewCell *(UICollectionView *cv, NSIndexPath *ip, NSURL *url) {
        return [cv dequeueConfiguredReusableCellWithRegistration:reg forIndexPath:ip item:url];
    }];
    [self setupDragAndDrop];

    _results = [XSSearchResultsViewController new];
    _results.delegate = self;
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:_results];
    search.searchResultsUpdater = self;
    search.showsSearchResultsController = YES;
    search.searchBar.placeholder = @"Bibliothek durchsuchen: Titel, Text, Handschrift";
    self.definesPresentationContext = YES;
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;

    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] menu:[self addMenu]];
    add.title = @"Neu";   // the title names the item where the bar folds it into its overflow menu (iPhone)
    add.accessibilityLabel = @"Neu";
    UIBarButtonItem *sort = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"] menu:[self sortMenu]];
    sort.title = @"Sortieren";
    sort.accessibilityLabel = @"Sortieren";
    _select = [[UIBarButtonItem alloc] initWithTitle:@"Auswählen" style:UIBarButtonItemStylePlain target:self action:@selector(toggleSelecting)];
    self.syncButton = [self makeSyncButton];
    _tasks = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checklist"] style:UIBarButtonItemStylePlain
                                             target:self action:@selector(showTasks)];
    _tasks.title = @"Aufgaben";
    _tasks.accessibilityLabel = @"Aufgaben";
    self.navigationItem.rightBarButtonItems = @[add, self.syncButton, _tasks, sort, _select];
    _moveSelected = [[UIBarButtonItem alloc] initWithTitle:@"Verschieben nach…" style:UIBarButtonItemStylePlain target:self action:@selector(moveSelected)];
    _trashSelected = [[UIBarButtonItem alloc] initWithTitle:@"Löschen" style:UIBarButtonItemStylePlain target:self action:@selector(trashSelected)];
    _trashSelected.tintColor = UIColor.systemRedColor;
    self.toolbarItems = @[_moveSelected, [UIBarButtonItem flexibleSpaceItem], _trashSelected];

    if ([self isRoot]) {
        _scopes = [[UISegmentedControl alloc] initWithItems:@[@"Alle", @"Zuletzt", @"Favoriten"]];
        _scopes.selectedSegmentIndex = 0;
        [_scopes addTarget:self action:@selector(scopeChanged) forControlEvents:UIControlEventValueChanged];
        self.navigationItem.titleView = nil;
        UIBarButtonItem *scopes = [[UIBarButtonItem alloc] initWithCustomView:_scopes];
        self.navigationItem.leftBarButtonItem = scopes;
        _banner = [XSUpdateBanner new];
        [_banner attachTo:self.view below:self.view.safeAreaLayoutGuide.topAnchor scrollView:_grid];
    }
    [self installQuickNoteButton];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:XSLibraryDidChange object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(itemMoved:) name:XSLibraryItemMoved object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateTasksBadge) name:XSTaskListDidChange object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reminderOpened) name:XSTaskReminderOpened object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateTasksBadge)
                                                 name:UIApplicationSignificantTimeChangeNotification object:nil];
    [self observeSync];
    [self reload];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload];   // thumbnails and dates of a note just edited
}

// A round button at the bottom trailing corner, above the grid (and its last row: the grid gets room below).
- (void)installQuickNoteButton {
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.image = [UIImage systemImageNamed:@"square.and.pencil"
                      withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleTitle2]];
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.contentInsets = NSDirectionalEdgeInsetsMake(16, 16, 16, 16);
    _quickNote = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [_quickNote addTarget:self action:@selector(quickNote) forControlEvents:UIControlEventTouchUpInside];
    _quickNote.accessibilityLabel = @"Schnellnotiz";
    _quickNote.accessibilityHint = @"Legt eine neue Notiz an und öffnet sie zum Schreiben";
    _quickNote.showsLargeContentViewer = YES;
    _quickNote.largeContentTitle = @"Schnellnotiz";
    [_quickNote addInteraction:[UILargeContentViewerInteraction new]];
    _quickNote.pointerInteractionEnabled = YES;
    _quickNote.layer.shadowOpacity = 0.2;
    _quickNote.layer.shadowRadius = 8;
    _quickNote.layer.shadowOffset = CGSizeMake(0, 3);
    _quickNote.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_quickNote];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_quickNote.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [_quickNote.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-16],
    ]];
    UIEdgeInsets inset = _grid.contentInset;
    inset.bottom = 88;
    _grid.contentInset = inset;
}

- (void)quickNote {
    if (_grid.editing) [self toggleSelecting];
    NSError *error = nil;
    NSURL *url = [XSLibrary.shared newNoteIn:_folder error:&error];
    if (!url) { [self showError:error]; return; }
    XSDocument *doc = [XSDocument openURL:url error:&error];
    if (!doc) { [self showError:error]; return; }
    [XSLibrary.shared noteOpened:url];
    [self.navigationController pushViewController:[[XSEditorViewController alloc] initWithDocument:doc page:-1 editing:YES] animated:YES];
}

#pragma mark - Data

- (void)scopeChanged {
    self.scope = (XSScope)_scopes.selectedSegmentIndex;
    [self reload];
}

// The folder shown was renamed or moved (here or in a parent): it is shown under its new path. TestFlight feedback
// 2026-12-10 "Kann keine Unterordner erstellen": a folder opened while its new name was still being typed kept the old
// path, and everything created in it failed.
- (void)itemMoved:(NSNotification *)note {
    NSString *from = [note.userInfo[XSMovedFrom] URLByStandardizingPath].path, *to = [note.userInfo[XSMovedTo] URLByStandardizingPath].path;
    NSString *mine = _folder.URLByStandardizingPath.path;
    if (!from || !to || !mine) return;
    NSString *now = [mine isEqualToString:from] ? to
                  : [mine hasPrefix:[from stringByAppendingString:@"/"]] ? [to stringByAppendingString:[mine substringFromIndex:from.length]]
                  : nil;
    if (!now) return;
    _folder = [NSURL fileURLWithPath:now isDirectory:YES];
    if (![self isRoot]) self.title = _folder.lastPathComponent;
}

// The folder shown is gone (deleted or renamed elsewhere, the Files app, a git pull): back to the nearest folder that
// is still there.
- (BOOL)leaveIfGone {
    if ([self isRoot] || self.scope != XSScopeFolder) return NO;
    BOOL directory = NO;
    if ([NSFileManager.defaultManager fileExistsAtPath:_folder.path isDirectory:&directory] && directory) return NO;
    UINavigationController *nav = self.navigationController;
    if (nav.topViewController != self) return NO;   // only the folder in front moves; the ones under it on their turn
    for (UIViewController *vc in nav.viewControllers.reverseObjectEnumerator) {
        if (vc == self || ![vc isKindOfClass:XSLibraryViewController.class]) continue;
        [nav popToViewController:vc animated:YES];
        return YES;
    }
    return NO;
}

- (void)reload {
    if (!self.isViewLoaded) return;
    if ([self leaveIfGone]) return;
    NSArray<XSItem *> *list = self.query.length ? [XSLibrary.shared search:self.query]
        : self.scope == XSScopeRecents ? [XSLibrary.shared recents]
        : self.scope == XSScopeFavorites ? [XSLibrary.shared favorites]
        : [XSLibrary.shared itemsIn:_folder sort:self.sort];
    NSMutableDictionary *items = [NSMutableDictionary new];
    NSMutableArray *urls = [NSMutableArray new];
    for (XSItem *i in list) { items[i.url] = i; [urls addObject:i.url]; }
    self.items = items;
    NSDiffableDataSourceSnapshot *snap = [NSDiffableDataSourceSnapshot new];
    [snap appendSectionsWithIdentifiers:@[@"items"]];
    [snap appendItemsWithIdentifiers:urls];
    [snap reconfigureItemsWithIdentifiers:urls];   // dates and thumbnails may have changed under the same URL
    [_source applySnapshot:snap animatingDifferences:YES];
    [self showEmptyState:list.count == 0];
    [self updateTasksBadge];
}

#pragma mark - Tasks

// The number of tasks due today or overdue in the folder's list, on the button.
- (void)updateTasksBadge {
    if (!_tasks) return;
    XSTaskList *list = [[XSTaskList alloc] initWithFile:[XSTaskList fileForFolder:_folder]];
    NSUInteger due = [list reload] ? 0 : [list dueNowCount];
    _tasks.badge = due ? [UIBarButtonItemBadge badgeWithCount:due] : nil;
    _tasks.accessibilityValue = due ? [NSString stringWithFormat:@"%lu fällig", (unsigned long)due] : nil;
}

- (void)showTasks { [self showTasksOf:[XSTaskList fileForFolder:_folder]]; }

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self reminderOpened];
}

// A reminder was tapped (XSTaskReminders): its list, above the library's root (only the root library answers; also
// when the tap launched the app, from viewDidAppear).
- (void)reminderOpened {
    if (!self.navigationController || self.navigationController.viewControllers.firstObject != self) return;
    // with several windows: the one in front shows it
    UIWindowScene *scene = self.view.window.windowScene;
    if (scene && scene.activationState != UISceneActivationStateForegroundActive && UIApplication.sharedApplication.connectedScenes.count > 1) return;
    NSURL *file = [XSTaskReminders.shared takeOpenedFile];
    if (!file) return;
    [self dismissViewControllerAnimated:NO completion:nil];
    [self.navigationController popToRootViewControllerAnimated:NO];
    [self showTasksOf:file];
}

- (void)showTasksOf:(NSURL *)file {
    if (_grid.editing) [self toggleSelecting];
    __weak XSLibraryViewController *weakSelf = self;
    XSTasksViewController *tasks = [[XSTasksViewController alloc] initWithFile:file open:^(NSURL *note, NSInteger page) {
        [weakSelf openURL:note page:page];   // pushed above the list: back returns to it
    }];
    [self.navigationController pushViewController:tasks animated:YES];
}

- (void)showEmptyState:(BOOL)empty {
    if (!empty) { _grid.backgroundView = nil; return; }
    UIContentUnavailableConfiguration *c = [UIContentUnavailableConfiguration emptyConfiguration];
    c.image = [UIImage systemImageNamed:self.query.length ? @"magnifyingglass" : @"doc.text"];
    c.text = self.query.length ? @"Nichts gefunden" : self.scope == XSScopeFavorites ? @"Keine Favoriten"
           : self.scope == XSScopeRecents ? @"Noch nichts geöffnet" : @"Noch leer";
    c.secondaryText = self.query.length || self.scope != XSScopeFolder ? nil
        : @"Tippe auf den Stift unten für eine Schnellnotiz – oder lege mit + eine Notiz oder einen Ordner an oder hole eine PDF herein.";
    _grid.backgroundView = [[UIContentUnavailableView alloc] initWithConfiguration:c];
}

// The search shows its own results (titles and contents, XSSearchResultsViewController); the grid stays as it is.
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    _results.query = [searchController.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

- (void)openSearchResult:(NSURL *)url page:(NSInteger)page {
    XSItem *item = [XSLibrary.shared itemAt:url];
    if (!item) { [XSToast show:@"Diese Notiz gibt es nicht mehr." in:self.view action:nil handler:nil]; return; }
    if (item.kind == XSItemFolder) {
        [self.navigationController pushViewController:[[XSLibraryViewController alloc] initWithFolder:url] animated:YES];
        return;
    }
    [self openURL:url page:page];
}

- (NSArray<XSItem *> *)selectedItems {
    NSMutableArray *out = [NSMutableArray new];
    for (NSIndexPath *ip in _grid.indexPathsForSelectedItems) {
        XSItem *i = self.items[[_source itemIdentifierForIndexPath:ip]];
        if (i) [out addObject:i];
    }
    return out;
}

#pragma mark - Opening

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    if (cv.editing) { [self updateSelectionBar]; return; }
    for (XSItemCell *cell in cv.visibleCells) {
        if (![cell isKindOfClass:XSItemCell.class] || !cell.renaming) continue;
        [cv deselectItemAtIndexPath:ip animated:NO];
        [self.view endEditing:YES];   // a tap ends the naming first (the name is taken); the next tap opens
        return;
    }
    [cv deselectItemAtIndexPath:ip animated:YES];
    XSItem *item = self.items[[_source itemIdentifierForIndexPath:ip]];
    if (!item) return;
    if (item.kind == XSItemFolder) {
        [self.navigationController pushViewController:[[XSLibraryViewController alloc] initWithFolder:item.url] animated:YES];
    } else if ([item.url.lastPathComponent isEqualToString:@"todo.txt"]) {
        [self showTasksOf:item.url];   // as the Windows app opens todo.txt from its explorer: as the task list
    } else {
        [self openURL:item.url];
    }
}

- (void)collectionView:(UICollectionView *)cv didDeselectItemAtIndexPath:(NSIndexPath *)ip { [self updateSelectionBar]; }

- (void)openURL:(NSURL *)url { [self openURL:url page:-1]; }

+ (NSUserActivity *)activityForNote:(NSURL *)url page:(NSInteger)page {
    NSUserActivity *a = [[NSUserActivity alloc] initWithActivityType:XSNoteActivityType];
    a.title = url.URLByDeletingPathExtension.lastPathComponent;
    a.userInfo = @{@"note": [XSLibrary.shared storedPathOf:url], @"page": @(page)};
    return a;
}

// "In neuem Fenster öffnen": a second window with the note (Split View: the exercise next to the notes).
- (void)openInNewWindow:(NSURL *)url {
    XSEditorViewController *open = [XSEditorViewController editorShowing:url];
    UISceneSession *session = open.view.window.windowScene.session;
    UISceneSessionActivationRequest *request = session ? [UISceneSessionActivationRequest requestWithSession:session]
                                                       : [UISceneSessionActivationRequest request];
    if (!session) request.userActivity = [XSLibraryViewController activityForNote:url page:-1];
    [UIApplication.sharedApplication activateSceneSessionForRequest:request errorHandler:^(NSError *e) {
        NSLog(@"new window: %@", e.localizedDescription);
    }];
}

- (void)openURL:(NSURL *)url page:(NSInteger)page {
    NSError *error = nil;
    NSString *ext = url.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"pdf"]) {
        url = [XSLibrary.shared noteForPDF:url error:&error];   // a PDF opens as a new note named after it, next to it
        if (!url) { [self showError:error]; return; }
    } else if (![ext isEqualToString:@"xopp"]) {
        [XSToast show:@"Diese Datei kann Xournal Studio nicht öffnen." in:self.view action:nil handler:nil];
        return;
    }
    // open in another window already: that window comes forward (one note, one window: one autosave, one undo)
    XSEditorViewController *open = [XSEditorViewController editorShowing:url];
    if (open) {
        if (page >= 0) [open goToPage:page animated:NO];
        UISceneSession *session = open.view.window.windowScene.session;
        if (session && session != self.view.window.windowScene.session) {
            [UIApplication.sharedApplication activateSceneSessionForRequest:
                [UISceneSessionActivationRequest requestWithSession:session] errorHandler:nil];
            return;
        }
        if (open.navigationController == self.navigationController) {
            [self.navigationController popToViewController:open animated:YES];
            return;
        }
    }
    // read off the main thread (a large note, one still to come from iCloud): the library stays responsive; taps
    // meanwhile open nothing else, and a note that takes long says so
    if (_opening) return;
    _opening = url;
    __weak XSLibraryViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XSLibraryViewController *s = weakSelf;
        if (s && [s->_opening isEqual:url]) [XSToast show:@"Wird geöffnet …" in:s.view action:nil handler:nil];
    });
    [XSDocument openURL:url done:^(XSDocument *doc, NSError *openError) {
        XSLibraryViewController *s = weakSelf;
        if (!s) return;
        s->_opening = nil;
        if (!doc) { [s showError:openError]; return; }
        [XSLibrary.shared noteOpened:url];
        NSInteger at = page < 0 ? [XSLibrary.shared lastPageOf:url] : page;   // where it was left
        [s.navigationController pushViewController:[[XSEditorViewController alloc] initWithDocument:doc page:at] animated:YES];
    }];
}

- (void)showError:(NSError *)error {
    if (!error) return;
    [XSToast show:error.localizedDescription in:self.view action:nil handler:nil];
}

#pragma mark - Selecting several

- (void)toggleSelecting {
    BOOL on = !_grid.editing;
    _grid.editing = on;
    _select.title = on ? @"Fertig" : @"Auswählen";
    _select.style = on ? UIBarButtonItemStyleProminent : UIBarButtonItemStylePlain;
    _quickNote.hidden = on;   // the selection's toolbar takes the bottom
    [self.navigationController setToolbarHidden:!on animated:YES];
    for (XSItemCell *c in _grid.visibleCells) [c setSelected:c.selected];
    [self updateSelectionBar];
}

- (void)updateSelectionBar {
    BOOL any = _grid.indexPathsForSelectedItems.count > 0;
    _moveSelected.enabled = any;
    _trashSelected.enabled = any;
}

- (void)moveSelected { [self moveItems:[self selectedItems]]; }
- (void)trashSelected {
    [self trashItems:[self selectedItems]];
    if (_grid.editing) [self toggleSelecting];
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)cv contextMenuConfigurationForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)ips point:(CGPoint)point {
    if (ips.count != 1 || cv.editing) return nil;
    XSItem *item = self.items[[_source itemIdentifierForIndexPath:ips.firstObject]];
    return item ? [self menuFor:item] : nil;
}

#pragma mark - From outside

- (void)importFromOutside:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    __weak XSLibraryViewController *weakSelf = self;
    UIViewController *picker = [XSFolderPicker sheetWithTitle:@"Importieren nach" action:@"Importieren" chosen:^(NSURL *folder) {
        NSURL *open = nil;
        for (NSURL *u in urls) {
            NSError *error = nil;
            NSURL *copied = [XSLibrary.shared import:u into:folder error:&error];
            if (!copied) [weakSelf showError:error];
            else if (!open) open = copied;
        }
        if (open && urls.count == 1) [weakSelf openURL:open];
    }];
    [self presentViewController:picker animated:YES completion:nil];
}

@end
