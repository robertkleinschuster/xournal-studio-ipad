#import "XSPdfOutlineViewController.h"

#import "XSPdfBackground.h"

@interface XSPdfOutlineViewController () <UICollectionViewDelegate>
@end

@implementation XSPdfOutlineViewController {
    NSArray<XSPdfOutlineItem *> *_outline;
    NSInteger (^_pageOf)(NSInteger);
    void (^_go)(NSInteger);
    UICollectionView *_list;
    UICollectionViewDiffableDataSource<NSNumber *, NSValue *> *_source;
}

- (instancetype)initWithOutline:(NSArray<XSPdfOutlineItem *> *)outline pageOf:(NSInteger (^)(NSInteger))pageOf go:(void (^)(NSInteger))go {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _outline = outline;
        _pageOf = [pageOf copy];
        _go = [go copy];
        self.title = @"Inhaltsverzeichnis";
        self.preferredContentSize = CGSizeMake(380, 560);
    }
    return self;
}

// Items are identified by their object (two entries may have the same title).
static NSValue *Key(XSPdfOutlineItem *item) { return [NSValue valueWithNonretainedObject:item]; }
static XSPdfOutlineItem *Item(NSValue *key) { return key.nonretainedObjectValue; }

- (void)viewDidLoad {
    [super viewDidLoad];
    UICollectionLayoutListConfiguration *config =
        [[UICollectionLayoutListConfiguration alloc] initWithAppearance:UICollectionLayoutListAppearanceSidebarPlain];
    _list = [[UICollectionView alloc] initWithFrame:self.view.bounds
                                collectionViewLayout:[UICollectionViewCompositionalLayout layoutWithListConfiguration:config]];
    _list.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _list.delegate = self;
    [self.view addSubview:_list];

    __weak XSPdfOutlineViewController *weakSelf = self;
    UICollectionViewCellRegistration *reg = [UICollectionViewCellRegistration registrationWithCellClass:UICollectionViewListCell.class
        configurationHandler:^(UICollectionViewListCell *cell, NSIndexPath *ip, NSValue *key) {
        XSPdfOutlineItem *item = Item(key);
        UIListContentConfiguration *c = [UIListContentConfiguration cellConfiguration];
        c.text = item.title;
        c.textProperties.numberOfLines = 3;
        NSInteger page = [weakSelf pageOfItem:item];
        c.secondaryText = nil;
        NSMutableArray *accessories = [NSMutableArray array];
        if (page != NSNotFound) {
            UILabel *label = [UILabel new];
            label.text = [NSString stringWithFormat:@"%ld", (long)page + 1];
            label.font = [UIFont monospacedDigitSystemFontOfSize:UIFont.smallSystemFontSize weight:UIFontWeightRegular];
            label.textColor = UIColor.secondaryLabelColor;
            [label sizeToFit];
            [accessories addObject:[[UICellAccessoryCustomView alloc] initWithCustomView:label placement:UICellAccessoryPlacementTrailing]];
            cell.accessibilityValue = [NSString stringWithFormat:@"Seite %ld", (long)page + 1];
        } else {
            c.textProperties.color = item.children.count ? UIColor.labelColor : UIColor.secondaryLabelColor;
            cell.accessibilityValue = nil;
        }
        if (item.children.count) [accessories addObject:[UICellAccessoryOutlineDisclosure new]];
        cell.contentConfiguration = c;
        cell.accessories = accessories;
    }];
    _source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:_list
        cellProvider:^UICollectionViewCell *(UICollectionView *cv, NSIndexPath *ip, NSValue *key) {
        return [cv dequeueConfiguredReusableCellWithRegistration:reg forIndexPath:ip item:key];
    }];
    NSDiffableDataSourceSectionSnapshot<NSValue *> *snap = [NSDiffableDataSourceSectionSnapshot new];
    [self add:_outline to:snap parent:nil];
    // the top level's entries open when there are only a few
    if (_outline.count <= 6) for (XSPdfOutlineItem *item in _outline) if (item.children.count) [snap expandItems:@[Key(item)]];
    [_source applySnapshot:snap toSection:@0 animatingDifferences:NO];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                           target:self action:@selector(close)];
}

- (void)add:(NSArray<XSPdfOutlineItem *> *)items to:(NSDiffableDataSourceSectionSnapshot<NSValue *> *)snap parent:(NSValue *)parent {
    NSMutableArray *keys = [NSMutableArray array];
    for (XSPdfOutlineItem *item in items) [keys addObject:Key(item)];
    [snap appendItems:keys intoParentItem:parent];
    for (XSPdfOutlineItem *item in items) if (item.children.count) [self add:item.children to:snap parent:Key(item)];
}

- (NSInteger)pageOfItem:(XSPdfOutlineItem *)item {
    return item.pdfPage >= 0 ? _pageOf(item.pdfPage) : NSNotFound;
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    [cv deselectItemAtIndexPath:ip animated:YES];
    XSPdfOutlineItem *item = Item([_source itemIdentifierForIndexPath:ip]);
    NSInteger page = [self pageOfItem:item];
    if (page == NSNotFound) {
        // a heading without a page of its own opens and closes
        NSDiffableDataSourceSectionSnapshot *snap = [_source snapshotForSection:@0];
        NSValue *key = Key(item);
        if (!item.children.count) return;
        if ([snap isExpanded:key]) [snap collapseItems:@[key]]; else [snap expandItems:@[key]];
        [_source applySnapshot:snap toSection:@0 animatingDifferences:YES];
        return;
    }
    void (^go)(NSInteger) = _go;
    [self dismissViewControllerAnimated:YES completion:^{ go(page); }];
}

@end
