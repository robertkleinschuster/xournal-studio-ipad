#import "XSTasksViewController+Private.h"

#import "XSLibrary.h"
#import "XSToast.h"

static NSString *const kGroupingKey = @"tasks.grouping", *const kShowDoneKey = @"tasks.showDone";

@implementation XSTasksViewController {
    UICollectionViewDiffableDataSource<NSString *, NSString *> *_source;
    NSDictionary<NSString *, XSTask *> *_byId;
    NSDictionary<NSString *, XSTaskGroup *> *_groupsByName;
    UIBarButtonItem *_options;
}

- (instancetype)initWithFile:(NSURL *)file open:(XSOpenPage)open {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        self.list = [[XSTaskList alloc] initWithFile:file];
        self.open = open;
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        self.grouping = [d objectForKey:kGroupingKey] ? (XSTaskGrouping)[d integerForKey:kGroupingKey] : XSTaskGroupingProject;
        self.list.showDone = [d boolForKey:kShowDoneKey];
        self.title = @"Aufgaben";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;

    __weak XSTasksViewController *weakSelf = self;
    UICollectionLayoutListConfiguration *config = [[UICollectionLayoutListConfiguration alloc] initWithAppearance:UICollectionLayoutListAppearanceInsetGrouped];
    config.headerMode = UICollectionLayoutListHeaderModeSupplementary;
    config.leadingSwipeActionsConfigurationProvider = ^UISwipeActionsConfiguration *(NSIndexPath *ip) {
        XSTask *t = [weakSelf taskAt:ip];
        return t ? [weakSelf leadingSwipeFor:t] : nil;
    };
    config.trailingSwipeActionsConfigurationProvider = ^UISwipeActionsConfiguration *(NSIndexPath *ip) {
        XSTask *t = [weakSelf taskAt:ip];
        return t ? [weakSelf trailingSwipeFor:t] : nil;
    };
    UICollectionViewCompositionalLayout *layout = [UICollectionViewCompositionalLayout layoutWithListConfiguration:config];
    self.collection = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:layout];
    self.collection.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.collection.delegate = (id<UICollectionViewDelegate>)self;
    [self.view addSubview:self.collection];

    UICollectionViewCellRegistration *cells = [UICollectionViewCellRegistration registrationWithCellClass:UICollectionViewListCell.class
        configurationHandler:^(UICollectionViewListCell *cell, NSIndexPath *ip, NSString *identifier) {
        XSTasksViewController *s = weakSelf;
        XSTask *t = s ? s->_byId[identifier] : nil;
        if (t) [s configure:cell task:t];
    }];
    UICollectionViewSupplementaryRegistration *headers = [UICollectionViewSupplementaryRegistration
        registrationWithSupplementaryClass:UICollectionViewListCell.class elementKind:UICollectionElementKindSectionHeader
        configurationHandler:^(UICollectionViewListCell *header, NSString *kind, NSIndexPath *ip) {
        [weakSelf configureHeader:header section:ip.section];
    }];
    _source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:self.collection
        cellProvider:^UICollectionViewCell *(UICollectionView *cv, NSIndexPath *ip, NSString *identifier) {
        return [cv dequeueConfiguredReusableCellWithRegistration:cells forIndexPath:ip item:identifier];
    }];
    _source.supplementaryViewProvider = ^UICollectionReusableView *(UICollectionView *cv, NSString *kind, NSIndexPath *ip) {
        return [cv dequeueConfiguredReusableSupplementaryViewWithRegistration:headers forIndexPath:ip];
    };

    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] style:UIBarButtonItemStylePlain
                                                           target:self action:@selector(newTask)];
    add.title = @"Neue Aufgabe";
    add.accessibilityLabel = @"Neue Aufgabe";
    UIDeferredMenuElement *options = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        completion([weakSelf optionsMenu].children ?: @[]);
    }];
    _options = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"]
                                                 menu:[UIMenu menuWithChildren:@[options]]];
    _options.title = @"Darstellung";
    _options.accessibilityLabel = @"Gruppieren, filtern, Erledigte";
    self.navigationItem.rightBarButtonItems = @[add, _options];
    if (self.navigationController.viewControllers.firstObject == self && self.presentingViewController) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                               target:self action:@selector(close)];
    }

    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(reload) name:XSTaskListDidChange object:nil];
    [nc addObserver:self selector:@selector(reload) name:XSLibraryDidChange object:nil];             // a sync pulled it
    [nc addObserver:self selector:@selector(reload) name:UIApplicationSignificantTimeChangeNotification object:nil];   // "heute"
    [self reload];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.list rememberShown];
    [self reload];
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)switchToFile:(NSURL *)file {
    BOOL showDone = self.list.showDone;
    self.list = [[XSTaskList alloc] initWithFile:file];
    self.list.showDone = showDone;
    self.filter = nil;
    [self.list rememberShown];
    [self reload];
}

- (void)setGrouping:(XSTaskGrouping)grouping {
    _grouping = grouping;
    [NSUserDefaults.standardUserDefaults setInteger:grouping forKey:kGroupingKey];
}

- (void)setShowDone:(BOOL)showDone {
    self.list.showDone = showDone;
    [NSUserDefaults.standardUserDefaults setBool:showDone forKey:kShowDoneKey];
    [self reload];
}

#pragma mark - Data

- (void)reload {
    if (!self.isViewLoaded) return;
    NSError *error = [self.list reload];
    if (self.filter && ![self.list.filters containsObject:self.filter] && !self.list.showDone) self.filter = nil;   // emptied
    NSArray<XSTaskGroup *> *groups = [self.list groups:self.grouping filter:self.filter];
    NSMutableDictionary *byId = [NSMutableDictionary new], *byName = [NSMutableDictionary new];
    NSDiffableDataSourceSnapshot<NSString *, NSString *> *snap = [NSDiffableDataSourceSnapshot new];
    for (XSTaskGroup *g in groups) {
        byName[g.name] = g;
        [snap appendSectionsWithIdentifiers:@[g.name]];
        NSMutableArray *ids = [NSMutableArray new];
        for (XSTask *t in g.tasks) {
            if (byId[t.identifier]) continue;   // a diffable snapshot holds an item once
            byId[t.identifier] = t;
            [ids addObject:t.identifier];
        }
        [snap appendItemsWithIdentifiers:ids intoSectionWithIdentifier:g.name];
    }
    _byId = byId;
    _groupsByName = byName;
    [snap reconfigureItemsWithIdentifiers:snap.itemIdentifiers];   // due texts change with the day
    [_source applySnapshot:snap animatingDifferences:YES];
    // the headers' counts in place (reloading the sections would reload their cells and lose the animation)
    for (NSIndexPath *ip in [self.collection indexPathsForVisibleSupplementaryElementsOfKind:UICollectionElementKindSectionHeader]) {
        UICollectionReusableView *v = [self.collection supplementaryViewForElementKind:UICollectionElementKindSectionHeader atIndexPath:ip];
        if ([v isKindOfClass:UICollectionViewListCell.class]) [self configureHeader:(UICollectionViewListCell *)v section:ip.section];
    }
    [self updateTitle];
    [self showEmptyState:groups.count == 0 error:error];
}

- (XSTask *)taskAt:(NSIndexPath *)ip {
    NSString *identifier = [_source itemIdentifierForIndexPath:ip];
    return identifier ? _byId[identifier] : nil;
}

- (void)updateTitle {
    NSString *subtitle = self.list.name;
    if (self.filter) subtitle = [NSString stringWithFormat:@"%@ · nur %@", subtitle, self.filter.value];
    self.navigationItem.subtitle = subtitle;
    _options.image = [UIImage systemImageNamed:self.filter ? @"line.3.horizontal.decrease.circle.fill" : @"line.3.horizontal.decrease.circle"];
}

- (void)showEmptyState:(BOOL)empty error:(NSError *)error {
    if (!empty && !error) { self.collection.backgroundView = nil; return; }
    UIContentUnavailableConfiguration *c = [UIContentUnavailableConfiguration emptyConfiguration];
    if (error) {
        c.image = [UIImage systemImageNamed:@"exclamationmark.triangle"];
        c.text = @"Aufgaben nicht lesbar";
        c.secondaryText = error.localizedDescription;
    } else if (self.filter) {
        c.image = [UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"];
        c.text = @"Keine Aufgaben";
        c.secondaryText = [NSString stringWithFormat:@"Nichts offen für „%@“.", self.filter.value];
    } else {
        c.image = [UIImage systemImageNamed:@"checklist"];
        c.text = self.list.exists ? @"Alles erledigt" : @"Noch keine Aufgaben";
        c.secondaryText = self.list.exists
            ? @"Mit + kommt eine neue Aufgabe dazu – oder im Editor über „Aufgabe zu dieser Seite“."
            : [NSString stringWithFormat:@"Die Aufgaben stehen in der todo.txt in „%@“ – wie in Xournal Studio für Windows. "
                                         @"Die erste Aufgabe legt sie an.", self.list.name];
    }
    self.collection.backgroundView = [[UIContentUnavailableView alloc] initWithConfiguration:c];
}

- (void)showError:(NSError *)error {
    if (!error) return;
    [XSToast show:error.localizedDescription in:self.view action:nil handler:nil];
}

#pragma mark - Cells

static NSAttributedString *Part(NSString *symbol, NSString *text, UIColor *color) {
    NSMutableAttributedString *s = [NSMutableAttributedString new];
    if (symbol) {
        NSTextAttachment *a = [NSTextAttachment textAttachmentWithImage:[[UIImage systemImageNamed:symbol]
            imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal]];
        [s appendAttributedString:[NSAttributedString attributedStringWithAttachment:a]];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:@" "]];
    }
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{ NSForegroundColorAttributeName: color }]];
    return s;
}

// The line under the words: due date (red when overdue, orange today/tomorrow), priority, projects and contexts (the
// grouping's own is the section's name already), the linked page.
- (NSAttributedString *)detailsOf:(XSTask *)t {
    NSMutableArray<NSAttributedString *> *parts = [NSMutableArray new];
    UIColor *secondary = UIColor.secondaryLabelColor;
    if (t.dueText) {
        UIColor *c = t.done ? secondary : t.overdue ? UIColor.systemRedColor : t.dueSoon ? UIColor.systemOrangeColor : secondary;
        [parts addObject:Part(@"calendar", t.dueText, c)];
    }
    if (t.priority && self.grouping != XSTaskGroupingPriority) [parts addObject:Part(@"exclamationmark", [NSString stringWithFormat:@"Priorität %@", t.priority], secondary)];
    NSMutableArray *names = [NSMutableArray arrayWithArray:t.projects];
    if (self.grouping == XSTaskGroupingProject && names.count) [names removeObjectAtIndex:0];
    NSMutableArray *contexts = [NSMutableArray arrayWithArray:t.contexts];
    if (self.grouping == XSTaskGroupingContext && contexts.count) [contexts removeObjectAtIndex:0];
    [names addObjectsFromArray:contexts];
    if (names.count) [parts addObject:Part(@"tag", [names componentsJoinedByString:@", "], secondary)];
    if (t.linkText && self.grouping != XSTaskGroupingDocument) [parts addObject:Part(@"doc.text", t.linkText, secondary)];
    NSMutableAttributedString *s = [NSMutableAttributedString new];
    for (NSAttributedString *p in parts) {
        if (s.length) [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"   "]];
        [s appendAttributedString:p];
    }
    return s;
}

- (void)configure:(UICollectionViewListCell *)cell task:(XSTask *)t {
    UIListContentConfiguration *c = [UIListContentConfiguration subtitleCellConfiguration];
    c.text = t.words;
    c.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    c.textProperties.color = t.done ? UIColor.secondaryLabelColor : UIColor.labelColor;
    NSAttributedString *details = [self detailsOf:t];
    c.secondaryAttributedText = details.length ? details : nil;
    c.textToSecondaryTextVerticalPadding = 4;
    c.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, 0, 10, 0);
    cell.contentConfiguration = c;

    __weak XSTasksViewController *weakSelf = self;
    UIButtonConfiguration *bc = [UIButtonConfiguration plainButtonConfiguration];
    bc.image = [UIImage systemImageNamed:t.done ? @"checkmark.circle.fill" : @"circle"
                       withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleTitle2]];
    bc.baseForegroundColor = t.done ? UIColor.tintColor : t.overdue ? UIColor.systemRedColor : UIColor.tertiaryLabelColor;
    bc.contentInsets = NSDirectionalEdgeInsetsMake(8, 4, 8, 8);
    UIButton *check = [UIButton buttonWithConfiguration:bc primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
        [weakSelf toggleTask:t];
    }]];
    check.accessibilityLabel = t.done ? @"Wieder öffnen" : @"Erledigt";
    check.pointerInteractionEnabled = YES;
    UICellAccessoryCustomView *leading = [[UICellAccessoryCustomView alloc] initWithCustomView:check placement:UICellAccessoryPlacementLeading];
    leading.maintainsFixedSize = YES;
    NSMutableArray *accessories = [NSMutableArray arrayWithObject:leading];
    if (t.linkURL) {
        UIButtonConfiguration *lc = [UIButtonConfiguration plainButtonConfiguration];
        lc.image = [UIImage systemImageNamed:@"arrow.up.forward.square"
                           withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleTitle3]];
        UIButton *link = [UIButton buttonWithConfiguration:lc primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            [weakSelf openLink:t];
        }]];
        link.accessibilityLabel = [NSString stringWithFormat:@"%@ öffnen", t.linkText];
        link.pointerInteractionEnabled = YES;
        UICellAccessoryCustomView *trailing = [[UICellAccessoryCustomView alloc] initWithCustomView:link placement:UICellAccessoryPlacementTrailing];
        trailing.maintainsFixedSize = YES;
        [accessories addObject:trailing];
    }
    cell.accessories = accessories;
    cell.accessibilityLabel = [NSString stringWithFormat:@"%@%@", t.done ? @"Erledigt: " : @"", t.words];
    cell.accessibilityValue = [[self detailsOf:t].string stringByReplacingOccurrencesOfString:@"   " withString:@", "];
}

- (void)configureHeader:(UICollectionViewListCell *)header section:(NSInteger)section {
    NSArray *names = _source.snapshot.sectionIdentifiers;
    XSTaskGroup *g = section < (NSInteger)names.count ? _groupsByName[names[section]] : nil;
    UIListContentConfiguration *c = [UIListContentConfiguration prominentInsetGroupedHeaderConfiguration];
    c.text = g.name ?: @"";
    NSString *count = [NSString stringWithFormat:@"%lu", (unsigned long)g.tasks.count];
    c.secondaryText = g.overdue ? [NSString stringWithFormat:@"%@ · %lu überfällig", count, (unsigned long)g.overdue] : count;
    c.secondaryTextProperties.color = g.overdue ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
    c.prefersSideBySideTextAndSecondaryText = YES;
    header.contentConfiguration = c;
}

#pragma mark - Selection

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    [cv deselectItemAtIndexPath:ip animated:YES];
    XSTask *t = [self taskAt:ip];
    if (t) [self editTask:t];
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)cv contextMenuConfigurationForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)ips point:(CGPoint)point {
    XSTask *t = ips.count == 1 ? [self taskAt:ips.firstObject] : nil;
    if (!t) return nil;
    __weak XSTasksViewController *weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil
                                                    actionProvider:^UIMenu *(NSArray *suggested) { return [weakSelf menuFor:t]; }];
}

@end
