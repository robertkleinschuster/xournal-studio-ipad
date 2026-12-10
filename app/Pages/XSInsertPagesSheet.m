#import "XSInsertPagesSheet.h"

#import "XSDocument.h"
#import "XSLibrary.h"
#import "XSPageCell.h"
#import "XSPageThumbnails.h"

#import <PDFKit/PDFKit.h>

typedef void (^XSInsertDone)(NSString *_Nullable);

#pragma mark - The pages of the chosen file

@interface XSInsertPagesGrid : UIViewController <UICollectionViewDataSource, UICollectionViewDelegate>
- (instancetype)initWithFile:(NSURL *)file document:(XSDocument *)document at:(NSInteger)index done:(XSInsertDone)done;
@end

@implementation XSInsertPagesGrid {
    NSURL *_file;
    XSDocument *_document;
    NSInteger _index;
    XSInsertDone _done;
    PDFDocument *_pdf;              // a PDF source
    XSDocument *_note;              // a note source (only read: never saved)
    XSPageThumbnails *_thumbnails;  // of the note
    NSCache<NSNumber *, UIImage *> *_pdfThumbnails;
    dispatch_queue_t _render;
    UICollectionView *_grid;
    UIBarButtonItem *_insert, *_all;
}

- (instancetype)initWithFile:(NSURL *)file document:(XSDocument *)document at:(NSInteger)index done:(XSInsertDone)done {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _file = file;
        _document = document;
        _index = index;
        _done = [done copy];
        self.title = file.URLByDeletingPathExtension.lastPathComponent;
        if ([file.pathExtension.lowercaseString isEqualToString:@"pdf"]) {
            _pdf = [[PDFDocument alloc] initWithURL:file];
            _pdfThumbnails = [NSCache new];
            _render = dispatch_queue_create("insert thumbnails", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        } else {
            _note = [XSDocument openURL:file error:nil];
            if (_note) _thumbnails = [[XSPageThumbnails alloc] initWithDocument:_note width:240];
        }
    }
    return self;
}

- (NSInteger)count { return _pdf ? (_pdf.isLocked ? 0 : (NSInteger)_pdf.pageCount) : _note.pageCount; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:
        ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> env) {
        CGFloat width = env.container.effectiveContentSize.width;
        NSInteger columns = MAX(2, (NSInteger)floor(width / 150));
        CGFloat cell = width / columns;
        NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0 / columns]
                                                                      heightDimension:[NSCollectionLayoutDimension absoluteDimension:(cell - 16) * 1.414 + 34]];
        NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:
            [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                           heightDimension:size.heightDimension] subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
        NSCollectionLayoutSection *s = [NSCollectionLayoutSection sectionWithGroup:group];
        s.contentInsets = NSDirectionalEdgeInsetsMake(8, 8, 24, 8);
        return s;
    }];
    _grid = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:layout];
    _grid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _grid.backgroundColor = UIColor.clearColor;
    _grid.allowsMultipleSelection = YES;
    _grid.dataSource = self;
    _grid.delegate = self;
    [_grid registerClass:XSPageCell.class forCellWithReuseIdentifier:@"p"];
    [self.view addSubview:_grid];

    _insert = [[UIBarButtonItem alloc] initWithTitle:@"Einfügen" style:UIBarButtonItemStyleProminent target:self action:@selector(insert)];
    _all = [[UIBarButtonItem alloc] initWithTitle:@"Alle auswählen" style:UIBarButtonItemStylePlain target:self action:@selector(toggleAll)];
    self.navigationItem.rightBarButtonItem = _insert;
    self.toolbarItems = @[_all];
    [self update];

    if (![self count]) {
        UILabel *empty = [UILabel new];
        empty.text = @"Die Datei lässt sich nicht lesen.";
        empty.textColor = UIColor.secondaryLabelColor;
        empty.textAlignment = NSTextAlignmentCenter;
        _grid.backgroundView = empty;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:NO animated:animated];
}

- (void)update {
    NSUInteger n = _grid.indexPathsForSelectedItems.count;
    _insert.enabled = n > 0;
    _insert.title = n ? [NSString stringWithFormat:@"%lu einfügen", (unsigned long)n] : @"Einfügen";
    _all.title = n == (NSUInteger)[self count] && n ? @"Keine auswählen" : @"Alle auswählen";
    self.navigationItem.prompt = nil;
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section { return [self count]; }

- (CGFloat)aspectOf:(NSInteger)page {
    if (_pdf) {
        CGRect r = [[_pdf pageAtIndex:(NSUInteger)page] boundsForBox:kPDFDisplayBoxCropBox];
        NSInteger rot = [_pdf pageAtIndex:(NSUInteger)page].rotation % 180;
        return r.size.width > 0 ? (rot ? r.size.width / r.size.height : r.size.height / r.size.width) : 1.414;
    }
    CGSize s = [_note sizeOfPage:page];
    return s.width > 0 ? s.height / s.width : 1.414;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    XSPageCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"p" forIndexPath:ip];
    NSInteger page = ip.item;
    cell.page = page;
    CGFloat aspect = [self aspectOf:page];
    [self mark:cell number:page + 1];
    __weak XSPageCell *weakCell = cell;
    if (_note) {
        UIImage *image = [_thumbnails thumbnailOfPage:page ready:^(UIImage *img) {
            if (weakCell.page == page) [weakCell showImage:img aspect:aspect];
        }];
        [cell showImage:image aspect:aspect];
    } else {
        UIImage *image = [_pdfThumbnails objectForKey:@(page)];
        [cell showImage:image aspect:aspect];
        if (!image) {
            PDFPage *p = [_pdf pageAtIndex:(NSUInteger)page];
            NSCache *cache = _pdfThumbnails;
            dispatch_async(_render, ^{
                if (weakCell.page != page) return;   // scrolled away meanwhile
                UIImage *img = [p thumbnailOfSize:CGSizeMake(240, 240 * aspect) forBox:kPDFDisplayBoxCropBox];
                if (img) [cache setObject:img forKey:@(page)];
                dispatch_async(dispatch_get_main_queue(), ^{ if (weakCell.page == page) [weakCell showImage:img aspect:aspect]; });
            });
        }
    }
    return cell;
}

// A ticked page is framed as the navigator frames the page in sight.
- (void)mark:(XSPageCell *)cell number:(NSInteger)number {
    [cell showNumber:number current:cell.selected];
    cell.accessibilityLabel = [NSString stringWithFormat:@"Seite %ld", (long)number];
    cell.accessibilityTraits = UIAccessibilityTraitButton | (cell.selected ? UIAccessibilityTraitSelected : 0);
}

- (void)refresh:(NSIndexPath *)ip {
    XSPageCell *cell = (XSPageCell *)[_grid cellForItemAtIndexPath:ip];
    if (cell) [self mark:cell number:ip.item + 1];
    [self update];
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip { [self refresh:ip]; }
- (void)collectionView:(UICollectionView *)cv didDeselectItemAtIndexPath:(NSIndexPath *)ip { [self refresh:ip]; }

- (void)toggleAll {
    BOOL none = _grid.indexPathsForSelectedItems.count == (NSUInteger)[self count];
    for (NSInteger i = 0; i < [self count]; i++) {
        NSIndexPath *ip = [NSIndexPath indexPathForItem:i inSection:0];
        if (none) [_grid deselectItemAtIndexPath:ip animated:NO];
        else [_grid selectItemAtIndexPath:ip animated:NO scrollPosition:UICollectionViewScrollPositionNone];
    }
    for (NSIndexPath *ip in _grid.indexPathsForVisibleItems) [self refresh:ip];
    [self update];
}

- (void)insert {
    NSMutableArray<NSNumber *> *pages = [NSMutableArray array];
    for (NSIndexPath *ip in [_grid.indexPathsForSelectedItems sortedArrayUsingSelector:@selector(compare:)]) [pages addObject:@(ip.item)];
    if (!pages.count) return;
    _insert.enabled = NO;
    XSDocument *doc = _document;
    NSURL *file = _file;
    NSInteger index = _index;
    XSInsertDone done = _done;
    [self.navigationController dismissViewControllerAnimated:YES completion:^{
        [doc insertPagesOf:file pages:pages at:index done:done];
    }];
}

@end

#pragma mark - The library's PDFs and notes

@interface XSInsertSourceList : UITableViewController <UISearchResultsUpdating>
- (instancetype)initWithDocument:(XSDocument *)document at:(NSInteger)index done:(XSInsertDone)done;
@end

@implementation XSInsertSourceList {
    XSDocument *_document;
    NSInteger _index;
    XSInsertDone _done;
    NSArray<NSURL *> *_files, *_shown;
}

- (instancetype)initWithDocument:(XSDocument *)document at:(NSInteger)index done:(XSInsertDone)done {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _document = document;
        _index = index;
        _done = [done copy];
        self.title = @"Seiten einfügen aus …";
        _files = _shown = [self filesExcept:document.url];
    }
    return self;
}

// Every PDF and note of the library but the open note, by their place (folders first in the order Finder sorts).
- (NSArray<NSURL *> *)filesExcept:(NSURL *)note {
    NSURL *root = XSLibrary.shared.root;
    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    NSMutableArray<NSURL *> *all = [NSMutableArray array];   // the library's and the opened folders'
    for (NSURL *r in XSLibrary.shared.roots) {
        NSDirectoryEnumerator *e = [NSFileManager.defaultManager enumeratorAtURL:r includingPropertiesForKeys:nil
                                                                         options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
        for (NSURL *u in e) [all addObject:u];
    }
    for (NSURL *u in all) {
        NSString *ext = u.pathExtension.lowercaseString;
        if (!([ext isEqualToString:@"pdf"] || [ext isEqualToString:@"xopp"])) continue;
        if ([u.URLByStandardizingPath.path isEqualToString:note.URLByStandardizingPath.path]) continue;
        [files addObject:u];
    }
    NSString *base = root.URLByStandardizingPath.path;
    [files sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [[a.URLByStandardizingPath.path substringFromIndex:MIN(base.length, a.URLByStandardizingPath.path.length)]
                localizedStandardCompare:[b.URLByStandardizingPath.path substringFromIndex:MIN(base.length, b.URLByStandardizingPath.path.length)]];
    }];
    return files;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                          target:self action:@selector(cancel)];
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = @"PDFs und Notizen durchsuchen";
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    if (!_files.count) {
        UILabel *empty = [UILabel new];
        empty.text = @"Keine PDFs oder Notizen in der Bibliothek.";
        empty.textColor = UIColor.secondaryLabelColor;
        empty.textAlignment = NSTextAlignmentCenter;
        self.tableView.backgroundView = empty;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:YES animated:animated];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    NSString *q = [search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _shown = q.length ? [_files filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSURL *u, id b) {
        return [u.lastPathComponent rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
    }]] : _files;
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section { return (NSInteger)_shown.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"f"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"f"];
    NSURL *u = _shown[(NSUInteger)ip.row];
    BOOL pdf = [u.pathExtension.lowercaseString isEqualToString:@"pdf"];
    NSURL *place = [XSLibrary.shared rootOf:u] ?: XSLibrary.shared.root;
    NSString *root = place.URLByStandardizingPath.path;
    NSString *folder = u.URLByDeletingLastPathComponent.URLByStandardizingPath.path;
    NSString *top = [place.path isEqualToString:XSLibrary.shared.root.path] ? @"Bibliothek" : place.lastPathComponent;
    UIListContentConfiguration *c = [UIListContentConfiguration subtitleCellConfiguration];
    c.text = u.URLByDeletingPathExtension.lastPathComponent;
    c.secondaryText = [NSString stringWithFormat:@"%@ · %@", pdf ? @"PDF" : @"Notiz",
                       folder.length > root.length ? [top stringByAppendingPathComponent:[folder substringFromIndex:root.length + 1]] : top];
    c.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    c.image = [UIImage systemImageNamed:pdf ? @"doc.richtext" : @"doc.text"];
    cell.contentConfiguration = c;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    [self.navigationController pushViewController:[[XSInsertPagesGrid alloc] initWithFile:_shown[(NSUInteger)ip.row]
                                                                                  document:_document at:_index done:_done]
                                         animated:YES];
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

@end

@implementation XSInsertPagesSheet

+ (UIViewController *)sheetFor:(XSDocument *)document at:(NSInteger)index done:(void (^)(NSString *))done {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:
        [[XSInsertSourceList alloc] initWithDocument:document at:index done:done]];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    return nav;
}

@end
