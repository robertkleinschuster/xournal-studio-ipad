#import "XSSearchResultsViewController.h"

#import "XSLibrary.h"
#import "XSSearchIndexer.h"

@implementation XSSearchResultsViewController {
    NSArray<XSItem *> *_names;
    NSArray<XSSearchHit *> *_hits;
    NSInteger _pending;
    NSUInteger _generation;    // the query's: answers to an older one are dropped
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(indexChanged) name:XSSearchIndexDidChange object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(search) name:XSLibraryDidChange object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [XSSearchIndexer.shared refresh];   // whatever changed since the last search is read now, in the background
}

- (void)setQuery:(NSString *)query {
    if ([query isEqualToString:_query]) return;
    _query = [query copy];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(search) object:nil];
    [self performSelector:@selector(search) withObject:nil afterDelay:0.15];   // after a pause in typing
}

// Results arrive often while handwriting is read: coalesced to one search per half second.
- (void)indexChanged {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(search) object:nil];
    [self performSelector:@selector(search) withObject:nil afterDelay:0.5];
}

- (void)search {
    NSString *q = _query ?: @"";
    NSUInteger generation = ++_generation;
    _names = q.length ? [XSLibrary.shared search:q] : @[];
    if (!q.length) {
        _hits = @[];
        [self.tableView reloadData];
        return;
    }
    __weak XSSearchResultsViewController *weakSelf = self;
    [XSSearchIndexer.shared find:q done:^(NSArray<XSSearchHit *> *hits, NSInteger pending) {
        XSSearchResultsViewController *s = weakSelf;
        if (!s || generation != s->_generation) return;
        s->_hits = hits;
        s->_pending = pending;
        [s.tableView reloadData];
    }];
    [self.tableView reloadData];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 2; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)_names.count : (NSInteger)_hits.count;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    if (!_query.length) return nil;
    return section == 0 ? (_names.count ? @"Titel" : nil) : @"Im Inhalt";
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    if (section == 0 || !_query.length) return nil;
    NSString *what = _hits.count ? @"" : @"Nichts im Inhalt gefunden. ";
    if (_pending > 0)
        return [NSString stringWithFormat:@"%@Handschrift und Bilder werden noch gelesen: %ld %@.", what, (long)_pending, _pending == 1 ? @"Seite" : @"Seiten"];
    return [what stringByAppendingString:@"Durchsucht werden getippte Texte, der Text der PDFs, die Handschrift und Text in Bildern."];
}

static NSString *SourceName(XSHitSource s) {
    switch (s) {
        case XSHitPDF: return @"PDF";
        case XSHitHandwriting: return @"Handschrift";
        case XSHitPicture: return @"Bild";
        case XSHitText: break;
    }
    return @"Text";
}

static NSString *SourceSymbol(XSHitSource s) {
    switch (s) {
        case XSHitPDF: return @"doc.richtext";
        case XSHitHandwriting: return @"pencil.and.scribble";
        case XSHitPicture: return @"photo";
        case XSHitText: break;
    }
    return @"textformat";
}

- (NSAttributedString *)marked:(NSString *)context {
    NSMutableAttributedString *a = [[NSMutableAttributedString alloc] initWithString:context
        attributes:@{NSForegroundColorAttributeName: UIColor.secondaryLabelColor, NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]}];
    NSRange r = [context rangeOfString:_query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch];
    if (r.location != NSNotFound) {
        [a addAttributes:@{NSForegroundColorAttributeName: UIColor.labelColor,
                           NSFontAttributeName: [UIFont systemFontOfSize:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline].pointSize weight:UIFontWeightSemibold]} range:r];
    }
    return a;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"hit"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"hit"];
    UIListContentConfiguration *c = [UIListContentConfiguration subtitleCellConfiguration];
    if (ip.section == 0) {
        XSItem *item = _names[(NSUInteger)ip.row];
        c.text = item.name;
        NSString *folder = item.relativePath.stringByDeletingLastPathComponent;
        c.secondaryText = folder.length ? folder : @"Bibliothek";
        c.image = [UIImage systemImageNamed:item.kind == XSItemFolder ? @"folder" : item.kind == XSItemPDF ? @"doc.richtext" : @"doc.text"];
    } else {
        XSSearchHit *hit = _hits[(NSUInteger)ip.row];
        c.text = [NSString stringWithFormat:@"%@ · Seite %ld · %@", hit.url.URLByDeletingPathExtension.lastPathComponent,
                  (long)hit.page + 1, SourceName(hit.source)];
        c.secondaryAttributedText = [self marked:hit.context];
        c.secondaryTextProperties.numberOfLines = 3;
        c.image = [UIImage systemImageNamed:SourceSymbol(hit.source)];
    }
    cell.contentConfiguration = c;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) [self.delegate openSearchResult:_names[(NSUInteger)ip.row].url page:-1];
    else [self.delegate openSearchResult:_hits[(NSUInteger)ip.row].url page:_hits[(NSUInteger)ip.row].page];
}

@end
