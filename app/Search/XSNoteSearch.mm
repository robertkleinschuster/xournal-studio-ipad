#import "XSNoteSearch.h"

#import "XSDocument+Internal.h"
#import "XSPageRenderer.h"
#import "XSPdfBackground.h"

#include "xournal/base/Text.h"
#include "xournal/model/XoppText.h"

using namespace xournal;

@interface XSNoteHit ()
@property (nonatomic, readwrite) NSInteger page;
@property (nonatomic, readwrite) XSHitSource source;
@property (nonatomic, readwrite) NSString *context;
@property (nonatomic, readwrite) NSArray<NSValue *> *rects;
@end
@implementation XSNoteHit
@end

static XSNoteHit *Hit(NSInteger page, XSHitSource source, NSString *context, NSArray<NSValue *> *rects) {
    XSNoteHit *h = [XSNoteHit new];
    h.page = page;
    h.source = source;
    h.context = context;
    h.rects = rects;
    return h;
}

static NSString *SourceName(XSHitSource s) {
    switch (s) {
    case XSHitText: return @"Text";
    case XSHitPDF: return @"PDF";
    case XSHitHandwriting: return @"Handschrift";
    case XSHitPicture: return @"Bild";
    }
    return @"";
}

static dispatch_queue_t SearchQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("note-search", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return q;
}

@implementation XSNoteSearchViewController {
    XSDocument *_document;
    UISearchBar *_field;
    NSArray<XSNoteHit *> *_hits;
    NSUInteger _generation;   // the newest query's: older answers are dropped
    BOOL _searching;
}

+ (void)find:(NSString *)query in:(XSDocument *)document done:(void (^)(NSArray<XSNoteHit *> *))done {
    NSMutableArray<XSNoteHit *> *hits = [NSMutableArray new];
    // typed texts: on the main thread, where the document lives (quick: only texts)
    struct PdfPage { NSInteger page; int pdfPage; CGSize size; };
    std::vector<PdfPage> pdfPages;
    for (NSInteger i = 0; i < document.pageCount; i++) {
        XoppPage &page = [document xoppPage:i];
        for (auto const &e : page.Texts()) {
            XoppText text = XoppText::Read(*e);
            NSString *s = [NSString stringWithUTF8String:ToUtf8(text.content).c_str()];
            if (!s.length) continue;
            NSRange rest = NSMakeRange(0, s.length);
            while (rest.length) {
                NSRange r = [s rangeOfString:query options:XSSearchOptions range:rest];
                if (r.location == NSNotFound) break;
                xournal::Rect b = xs::MeasureText(text);
                [hits addObject:Hit(i, XSHitText, XSSearchContext(s, r), @[[NSValue valueWithCGRect:CGRectMake(b.x, b.y, b.width, b.height)]])];
                rest = NSMakeRange(NSMaxRange(r), s.length - NSMaxRange(r));
            }
        }
        if (page.IsPdf()) pdfPages.push_back({i, page.PdfPageIndex(), CGSizeMake(page.Width(), page.Height())});
    }
    NSURL *pdfURL = document.pdfURL, *note = document.url;
    // the PDF: its own PDFKit document on a queue (the editor's is the main thread's)
    dispatch_async(SearchQueue(), ^{
        NSMutableArray<XSNoteHit *> *pdfHits = [NSMutableArray new];
        XSPdfBackground *pdf = pdfURL && !pdfPages.empty() ? [XSPdfBackground backgroundWithURL:pdfURL] : nil;
        for (auto const &p : pdfPages) {
            if (!pdf) break;
            for (XSPdfText *t in [pdf find:query pdfPage:p.pdfPage pageSize:p.size]) {
                [pdfHits addObject:Hit(p.page, XSHitPDF, t.string, t.rects)];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [hits addObjectsFromArray:pdfHits];
            // handwriting and pictures: the library's index (what is recognised so far)
            void (^indexed)(NSArray<XSSearchHit *> *, NSInteger) = ^(NSArray<XSSearchHit *> *indexed, NSInteger pending) {
                for (XSSearchHit *h in indexed) {
                    if (h.source != XSHitHandwriting && h.source != XSHitPicture) continue;
                    [hits addObject:Hit(h.page, h.source, h.context, @[])];
                }
                [hits sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(XSNoteHit *a, XSNoteHit *b) {
                    return a.page < b.page ? NSOrderedAscending : a.page > b.page ? NSOrderedDescending : NSOrderedSame;
                }];
                done(hits);
            };
            if (note) [XSSearchIndexer.shared find:query inNote:note done:indexed];
            else indexed(@[], 0);   // not saved yet: nothing indexed
        });
    });
}

- (instancetype)initWithDocument:(XSDocument *)document {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _document = document;
        _hits = @[];
        self.title = @"In Notiz suchen";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _field = [UISearchBar new];
    _field.placeholder = @"Text, PDF, Handschrift";
    _field.delegate = (id<UISearchBarDelegate>)self;
    _field.searchBarStyle = UISearchBarStyleMinimal;
    [_field sizeToFit];
    self.tableView.tableHeaderView = _field;
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"hit"];
    self.preferredContentSize = CGSizeMake(380, 520);
    [XSSearchIndexer.shared refresh];   // handwriting not read yet is read now (the answer comes with the next search)
    // pages inserted, removed or moved: the hits' page numbers would name other pages - searched again
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pagesChanged)
                                               name:XSDocumentPagesDidChange object:_document];
}

- (void)pagesChanged {
    if (_field.text.length) [self searchBar:_field textDidChange:_field.text];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_field becomeFirstResponder];
}

- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text {
    NSUInteger generation = ++_generation;
    NSString *query = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!query.length) {
        _hits = @[];
        _searching = NO;
        [self.tableView reloadData];
        return;
    }
    // the old query's hits go at once (Search or a tap never opens one of them); a short pause after typing: not one
    // search per letter
    _hits = @[];
    _searching = YES;
    [self.tableView reloadData];
    __weak XSNoteSearchViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XSNoteSearchViewController *s = weakSelf;
        if (!s || s->_generation != generation) return;
        [XSNoteSearchViewController find:query in:s->_document done:^(NSArray<XSNoteHit *> *hits) {
            XSNoteSearchViewController *now = weakSelf;
            if (!now || now->_generation != generation) return;
            now->_hits = hits;
            now->_searching = NO;
            [now.tableView reloadData];
        }];
    });
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
    [bar resignFirstResponder];
    if (_hits.count) [self.delegate noteSearch:self chose:_hits.firstObject];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section { return (NSInteger)_hits.count; }

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    if (!_field.text.length) return nil;
    if (_searching) return @"Sucht …";
    return _hits.count ? [NSString stringWithFormat:@"%lu Treffer", (unsigned long)_hits.count] : @"Nichts gefunden";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"hit" forIndexPath:ip];
    XSNoteHit *hit = _hits[(NSUInteger)ip.row];
    UIListContentConfiguration *c = [UIListContentConfiguration subtitleCellConfiguration];
    c.text = hit.context;
    c.textProperties.numberOfLines = 2;
    c.secondaryText = [NSString stringWithFormat:@"Seite %ld · %@", (long)hit.page + 1, SourceName(hit.source)];
    c.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    cell.contentConfiguration = c;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    [_field resignFirstResponder];
    [self.delegate noteSearch:self chose:_hits[(NSUInteger)ip.row]];
}

@end
