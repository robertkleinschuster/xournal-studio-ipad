#import "XSPageNavigator.h"

#import "XSDocument.h"
#import "XSInsertPagesSheet.h"
#import "XSPageCell.h"
#import "XSPageThumbnails.h"
#import "XSToast.h"

@interface XSPageNavigator () <UICollectionViewDelegate, UICollectionViewDragDelegate, UICollectionViewDropDelegate>
@end

@implementation XSPageNavigator {
    XSDocument *_document;
    XSPageThumbnails *_thumbnails;
    UICollectionView *_grid;
    UICollectionViewDiffableDataSource<NSString *, NSNumber *> *_source; // items: page ids
    UIButton *_add;
    NSMutableSet<NSNumber *> *_changed;                                  // page ids drawn on since the last refresh
}

- (instancetype)initWithDocument:(XSDocument *)document {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _document = document;
        _thumbnails = [[XSPageThumbnails alloc] initWithDocument:document width:240];
        _changed = [NSMutableSet new];
        _currentPage = 0;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.secondarySystemBackgroundColor;
    [self.navigationController setNavigationBarHidden:YES animated:NO];

    UILabel *title = [UILabel new];
    title.text = @"Seiten";
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    UIButton *close = [UIButton systemButtonWithImage:[UIImage systemImageNamed:@"xmark"] target:self action:@selector(close)];
    close.accessibilityLabel = @"Seitenübersicht schließen";
    _add = [UIButton systemButtonWithImage:[UIImage systemImageNamed:@"plus"] target:nil action:nil];
    _add.accessibilityLabel = @"Seite einfügen";
    _add.showsMenuAsPrimaryAction = YES;
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[title, [UIView new], _add, close]];
    header.spacing = 14;
    header.alignment = UIStackViewAlignmentCenter;
    header.layoutMargins = UIEdgeInsetsMake(0, 14, 0, 14);
    header.layoutMarginsRelativeArrangement = YES;
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:header];

    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:
        ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> env) {
        CGFloat width = env.container.effectiveContentSize.width;
        NSInteger columns = MAX(1, (NSInteger)floor(width / 170));
        CGFloat cell = width / columns;
        NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0 / columns]
                                                                      heightDimension:[NSCollectionLayoutDimension absoluteDimension:(cell - 16) * 1.414 + 34]];
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:size];
        NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:
            [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                           heightDimension:size.heightDimension] subitems:@[item]];
        NSCollectionLayoutSection *s = [NSCollectionLayoutSection sectionWithGroup:group];
        s.contentInsets = NSDirectionalEdgeInsetsMake(4, 4, 24, 4);
        return s;
    }];
    _grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _grid.backgroundColor = UIColor.clearColor;
    _grid.delegate = self;
    _grid.dragDelegate = self;
    _grid.dropDelegate = self;
    _grid.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_grid];
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:48],
        [_grid.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [_grid.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_grid.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_grid.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    __weak XSPageNavigator *weakSelf = self;
    UICollectionViewCellRegistration *reg = [UICollectionViewCellRegistration registrationWithCellClass:XSPageCell.class
        configurationHandler:^(XSPageCell *cell, NSIndexPath *ip, NSNumber *pageID) { [weakSelf configure:cell id:pageID]; }];
    _source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:_grid
        cellProvider:^UICollectionViewCell *(UICollectionView *cv, NSIndexPath *ip, NSNumber *pageID) {
        return [cv dequeueConfiguredReusableCellWithRegistration:reg forIndexPath:ip item:pageID];
    }];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(pagesChanged) name:XSDocumentPagesDidChange object:_document];
    [nc addObserver:self selector:@selector(pageChanged:) name:XSDocumentPageDidChange object:_document];
    [self reload:NO];
    [self setEditable:_editable];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self scrollToCurrent:NO];
}

#pragma mark - Data

- (void)reload:(BOOL)animated {
    NSDiffableDataSourceSnapshot *snap = [NSDiffableDataSourceSnapshot new];
    [snap appendSectionsWithIdentifiers:@[@"pages"]];
    NSMutableArray *ids = [NSMutableArray new];
    for (NSInteger i = 0; i < _document.pageCount; i++) [ids addObject:@([_document idOfPage:i])];
    [snap appendItemsWithIdentifiers:ids];
    [snap reconfigureItemsWithIdentifiers:ids];   // numbers change when pages move
    [_source applySnapshot:snap animatingDifferences:animated];
}

- (void)configure:(XSPageCell *)cell id:(NSNumber *)pageID {
    NSInteger index = [_document indexOfPageID:pageID.unsignedLongLongValue];
    if (index == NSNotFound) return;
    CGSize size = [_document sizeOfPage:index];
    cell.page = index;
    [cell showNumber:index + 1 current:index == _currentPage];
    __weak XSPageCell *weakCell = cell;
    __weak XSDocument *doc = _document;
    UIImage *image = [_thumbnails thumbnailOfPage:index ready:^(UIImage *ready) {
        XSPageCell *c = weakCell;
        if (c && [doc indexOfPageID:pageID.unsignedLongLongValue] == c.page) [c showImage:ready aspect:size.height / MAX(1, size.width)];
    }];
    [cell showImage:image aspect:size.height / MAX(1, size.width)];
}

- (void)pagesChanged {
    if (self.isViewLoaded) [self reload:YES];
}

// A page drawn on: its thumbnail is renewed once the writing pauses (not for every stroke).
- (void)pageChanged:(NSNotification *)n {
    NSInteger index = [n.userInfo[XSPageKey] integerValue];
    if (index < 0 || index >= _document.pageCount) return;
    [_changed addObject:@([_document idOfPage:index])];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refreshChanged) object:nil];
    [self performSelector:@selector(refreshChanged) withObject:nil afterDelay:1.0];
}

- (void)refreshChanged {
    if (!self.isViewLoaded || !self.view.window) return;   // the next appearance configures the cells anyway
    NSDiffableDataSourceSnapshot *snap = _source.snapshot;
    NSMutableArray *ids = [NSMutableArray new];
    for (NSNumber *n in _changed) if ([snap indexOfItemIdentifier:n] != NSNotFound) [ids addObject:n];
    [_changed removeAllObjects];
    if (!ids.count) return;
    [snap reconfigureItemsWithIdentifiers:ids];
    [_source applySnapshot:snap animatingDifferences:NO];
}

- (void)setCurrentPage:(NSInteger)currentPage {
    NSInteger old = _currentPage;
    _currentPage = currentPage;
    if (!self.isViewLoaded || old == currentPage) return;
    for (XSPageCell *c in _grid.visibleCells) [c showNumber:c.page + 1 current:c.page == currentPage];
    if (!_grid.isTracking && !_grid.isDecelerating && !_grid.hasActiveDrag) [self scrollToCurrent:YES];
}

- (void)scrollToCurrent:(BOOL)animated {
    if (_currentPage < 0 || _currentPage >= [_grid numberOfItemsInSection:0]) return;
    NSIndexPath *ip = [NSIndexPath indexPathForItem:_currentPage inSection:0];
    UICollectionViewLayoutAttributes *a = [_grid layoutAttributesForItemAtIndexPath:ip];
    if (a && CGRectContainsRect(_grid.bounds, a.frame)) return;
    [_grid scrollToItemAtIndexPath:ip atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:animated];
}

- (void)setEditable:(BOOL)editable {
    _editable = editable;
    if (!self.isViewLoaded) return;
    _add.hidden = !editable;
    _grid.dragInteractionEnabled = editable;
    __weak XSPageNavigator *weakSelf = self;
    _add.menu = [UIMenu menuWithTitle:@"Nach der angezeigten Seite einfügen" children:@[[UIDeferredMenuElement elementWithUncachedProvider:
        ^(void (^completion)(NSArray<UIMenuElement *> *)) {
        XSPageNavigator *s = weakSelf;
        completion(s ? [s insertActionsAt:s->_currentPage + 1 like:s->_currentPage] : @[]);
    }]]];
}

#pragma mark - Actions

- (void)close { [self.delegate navigatorDidClose:self]; }

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    [cv deselectItemAtIndexPath:ip animated:NO];
    [self.delegate navigator:self goToPage:ip.item];
}

- (void)collectionView:(UICollectionView *)cv didEndDisplayingCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)ip {
    [_thumbnails forgetRequestForPage:((XSPageCell *)cell).page];
}

/// "Leere Seite", "Linierung von Seite n", "PDF-Seite …" inserting at `at`, made like page `model`.
- (NSArray<UIMenuElement *> *)insertActionsAt:(NSInteger)at like:(NSInteger)model {
    __weak XSPageNavigator *weakSelf = self;
    XSDocument *doc = _document;
    NSMutableArray *actions = [NSMutableArray arrayWithObjects:
        [UIAction actionWithTitle:@"Leere Seite" image:[UIImage systemImageNamed:@"doc"] identifier:nil handler:^(UIAction *a) {
            [doc insertPage:XSNewPageBlank like:model at:at];
        }],
        [UIAction actionWithTitle:[NSString stringWithFormat:@"Wie Seite %ld (Hintergrund)", (long)model + 1]
                            image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil handler:^(UIAction *a) {
            [doc insertPage:XSNewPageSameRuling like:model at:at];
        }], nil];
    if (doc.pdfPageCount > 0) {
        [actions addObject:[UIAction actionWithTitle:@"PDF-Seite …" image:[UIImage systemImageNamed:@"doc.richtext"] identifier:nil
                                             handler:^(UIAction *a) { [weakSelf askPDFPageAt:at]; }]];
    }
    [actions addObject:[UIAction actionWithTitle:@"Aus PDF oder Notiz …" image:[UIImage systemImageNamed:@"square.and.arrow.down.on.square"] identifier:nil
                                         handler:^(UIAction *a) { [weakSelf insertFromFileAt:at]; }]];
    return actions;
}

- (void)insertFromFileAt:(NSInteger)at {
    UIView *host = self.view.window ?: self.view;
    UIViewController *sheet = [XSInsertPagesSheet sheetFor:_document at:at done:^(NSString *error) {
        if (error) [XSToast show:[@"Seiten nicht eingefügt: " stringByAppendingString:error] in:host action:nil handler:nil];
    }];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)askPDFPageAt:(NSInteger)at {
    NSInteger count = _document.pdfPageCount;
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"PDF-Seite einfügen"
        message:[NSString stringWithFormat:@"Welche Seite der PDF (1 bis %ld)?", (long)count] preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.keyboardType = UIKeyboardTypeNumberPad;
        f.placeholder = @"Seite";
    }];
    __weak UIAlertController *weakAsk = ask;
    XSDocument *doc = _document;
    UIAlertAction *insert = [UIAlertAction actionWithTitle:@"Einfügen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSInteger page = weakAsk.textFields.firstObject.text.integerValue;
        if (page >= 1 && page <= count) [doc insertPDFPage:page - 1 at:at];
    }];
    [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:insert];
    ask.preferredAction = insert;
    [self presentViewController:ask animated:YES completion:nil];
}

- (void)deletePage:(NSInteger)index {
    if (![_document deletePage:index]) return;
    NSUndoManager *undo = _document.undoManager;
    [XSToast show:[NSString stringWithFormat:@"Seite %ld gelöscht", (long)index + 1] in:self.view.window ?: self.view
           action:@"Widerrufen" handler:^{ if (undo.canUndo) [undo undo]; }];
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)cv contextMenuConfigurationForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)ips point:(CGPoint)point {
    if (!_editable || ips.count != 1) return nil;
    NSInteger index = ips.firstObject.item;
    __weak XSPageNavigator *weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested) {
        XSPageNavigator *s = weakSelf;
        if (!s) return nil;
        UIMenu *before = [UIMenu menuWithTitle:@"Davor einfügen" image:[UIImage systemImageNamed:@"arrow.up.doc"] identifier:nil
                                       options:0 children:[s insertActionsAt:index like:index]];
        UIMenu *after = [UIMenu menuWithTitle:@"Danach einfügen" image:[UIImage systemImageNamed:@"arrow.down.doc"] identifier:nil
                                      options:0 children:[s insertActionsAt:index + 1 like:index]];
        UIAction *del = [UIAction actionWithTitle:@"Seite löschen" image:[UIImage systemImageNamed:@"trash"] identifier:nil
                                          handler:^(UIAction *a) { [weakSelf deletePage:index]; }];
        del.attributes = UIMenuElementAttributesDestructive | (s->_document.pageCount <= 1 ? UIMenuElementAttributesDisabled : 0);
        UIMenu *paper = [s paperMenuOf:index];
        return [UIMenu menuWithChildren:paper ? @[before, after, paper, del] : @[before, after, del]];
    }];
}

/// "Hintergrund": the page's paper (Leer, Kariert, Liniert, Gepunktet), as the Windows app's Seite -> Hintergrund;
/// nil for a PDF or picture page.
- (UIMenu *)paperMenuOf:(NSInteger)index {
    XSDocument *doc = _document;
    NSString *now = [doc paperOfPage:index];
    if (!now) return nil;
    NSMutableArray *options = [NSMutableArray new];
    for (NSArray *p in @[@[@"Leer", @"plain"], @[@"Kariert", @"graph"], @[@"Liniert", @"ruled"], @[@"Gepunktet", @"dotted"]]) {
        NSString *style = p[1];
        UIAction *a = [UIAction actionWithTitle:p[0] image:nil identifier:nil handler:^(UIAction *x) {
            [doc setPaper:style ofPage:index];
        }];
        a.state = [now isEqualToString:style] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [options addObject:a];
    }
    return [UIMenu menuWithTitle:@"Hintergrund" image:[UIImage systemImageNamed:@"squareshape.split.3x3"] identifier:nil
                         options:0 children:options];
}

#pragma mark - Moving pages by dragging

- (NSArray<UIDragItem *> *)collectionView:(UICollectionView *)cv itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)ip {
    if (!_editable) return @[];
    UIDragItem *item = [[UIDragItem alloc] initWithItemProvider:[NSItemProvider new]];
    item.localObject = @(ip.item);
    return @[item];
}

- (BOOL)collectionView:(UICollectionView *)cv dragSessionIsRestrictedToDraggingApplication:(id<UIDragSession>)session { return YES; }

- (UICollectionViewDropProposal *)collectionView:(UICollectionView *)cv dropSessionDidUpdate:(id<UIDropSession>)session
                                withDestinationIndexPath:(NSIndexPath *)ip {
    if (!session.localDragSession || !_editable) return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationForbidden];
    return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UICollectionViewDropIntentInsertAtDestinationIndexPath];
}

- (void)collectionView:(UICollectionView *)cv performDropWithCoordinator:(id<UICollectionViewDropCoordinator>)coordinator {
    id<UICollectionViewDropItem> drop = coordinator.items.firstObject;
    NSNumber *from = drop.dragItem.localObject;
    if (![from isKindOfClass:NSNumber.class] || !coordinator.destinationIndexPath) return;
    NSInteger to = MIN(coordinator.destinationIndexPath.item, _document.pageCount - 1);
    [coordinator dropItem:drop.dragItem toItemAtIndexPath:[NSIndexPath indexPathForItem:to inSection:0]];
    [_document movePageFrom:from.integerValue to:to];
}

@end
