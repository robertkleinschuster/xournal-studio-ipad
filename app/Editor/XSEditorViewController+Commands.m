// The editor's bars: undo/redo, "+" (append a page, pictures), the page navigator, export/share, full screen. Regular
// width: the full editor; compact width (iPhone): the navigator (to go to a page), export, full screen and "Bearbeiten" /
// "Fertig" for light editing (+Modes).
#import "XSEditorViewController+Private.h"

#import "XSEditorViewController+Sync.h"
#import "XSExportSheet.h"
#import "XSInsertPagesSheet.h"
#import "XSLassoTool.h"
#import "XSLibrary.h"
#import "XSScanner.h"
#import "XSToast.h"

@implementation XSEditorViewController (Commands)

- (UIBarButtonItem *)item:(NSString *)symbol title:(NSString *)title action:(SEL)action {
    UIBarButtonItem *b = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:symbol] style:UIBarButtonItemStylePlain
                                                         target:self action:action];
    b.title = title;               // names the item where the bar folds it into its overflow menu
    b.accessibilityLabel = title;
    return b;
}

- (void)configureBars {
    UIBarButtonItem *share = [self item:@"square.and.arrow.up" title:@"Teilen und exportieren" action:@selector(shareNote:)];
    UIBarButtonItem *pages = [self item:@"rectangle.portrait.on.rectangle.portrait" title:@"Seitenübersicht" action:@selector(showNavigator)];
    UIBarButtonItem *full = [self item:@"arrow.up.left.and.arrow.down.right" title:@"Vollbild" action:@selector(toggleFullScreen)];
    UIBarButtonItem *more = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                                              menu:[UIMenu menuWithChildren:[[@[[self viewMenu]] arrayByAddingObjectsFromArray:[self taskMenuElements]]
                                                                    arrayByAddingObject:[self discardMenuElement]]]];
    more.title = @"Mehr";
    more.accessibilityLabel = @"Mehr";
    UIBarButtonItem *outline = [self outlineItem];   // the background PDF's table of contents (+Pdf)
    UIBarButtonItem *search = [self item:@"magnifyingglass" title:@"In Notiz suchen" action:@selector(showNoteSearch:)];
    self.navigationItem.leftItemsSupplementBackButton = YES;
    self.navigationItem.leftBarButtonItems = outline ? @[full, search, outline] : @[full, search];
    if (![self fullEditor]) {
        // compact width: the viewer, or light editing (its palette has undo and redo)
        UIBarButtonItem *edit;
        if (_compactEditing) {
            edit = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self
                                                                 action:@selector(toggleCompactEditing)];
            edit.accessibilityLabel = @"Fertig";
            edit.accessibilityHint = @"Beendet das Bearbeiten";
        } else {
            edit = [self item:@"pencil.tip.crop.circle" title:@"Bearbeiten" action:@selector(toggleCompactEditing)];
            edit.accessibilityHint = @"Stift, Textmarker und Radierer mit dem Finger";
        }
        self.navigationItem.rightBarButtonItems = @[edit, share, pages, more];
        return;
    }
    __weak XSEditorViewController *weakSelf = self;
    UIAction *append = [UIAction actionWithTitle:@"Seite anfügen" image:[UIImage systemImageNamed:@"doc.badge.plus"] identifier:nil
                                         handler:^(UIAction *a) { [weakSelf appendPage]; }];
    UIAction *fromFile = [UIAction actionWithTitle:@"Seiten aus PDF oder Notiz …" image:[UIImage systemImageNamed:@"square.and.arrow.down.on.square"]
                                        identifier:nil handler:^(UIAction *a) { [weakSelf insertPagesFromFile]; }];
    UIAction *scan = [UIAction actionWithTitle:@"Seiten scannen" image:[UIImage systemImageNamed:@"doc.viewfinder"] identifier:nil
                                       handler:^(UIAction *a) { [weakSelf scanPages]; }];
    if (!XSScanner.available) scan.attributes = UIMenuElementAttributesDisabled;
    // what the lasso copied or cut (also Cmd+V, or a lasso tap on an empty place); enabled when the clipboard has it
    UIDeferredMenuElement *pasteCopied = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        UIAction *paste = [UIAction actionWithTitle:@"Kopiertes einfügen" image:[UIImage systemImageNamed:@"doc.on.clipboard"]
                                         identifier:nil handler:^(UIAction *a) { [weakSelf paste:nil]; }];
        if (![UIPasteboard.generalPasteboard containsPasteboardTypes:@[XSClipPasteboardType]])
            paste.attributes = UIMenuElementAttributesDisabled;
        completion(@[paste]);
    }];
    UIMenu *add = [UIMenu menuWithChildren:@[
        [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[pasteCopied]],
        append, fromFile, scan, [self pictureMenu]]];
    UIBarButtonItem *plus = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] menu:add];
    plus.title = @"Einfügen";
    plus.accessibilityLabel = @"Einfügen";
    UIAction *lineal = [UIAction actionWithTitle:@"Lineal" image:nil identifier:nil
                                       handler:^(UIAction *a) { [weakSelf toggleRuler]; }];
    lineal.state = self.rulerShown ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *protractor = [UIAction actionWithTitle:@"Winkelmesser" image:nil identifier:nil
                                           handler:^(UIAction *a) { [weakSelf toggleProtractor]; }];
    protractor.state = self.protractorShown ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIBarButtonItem *ruler = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ruler"]
                                                            menu:[UIMenu menuWithChildren:@[lineal, protractor]]];
    ruler.title = @"Lineal / Winkelmesser";
    ruler.accessibilityLabel = ruler.title;
    ruler.selected = self.rulerShown || self.protractorShown;
    ruler.accessibilityValue = self.rulerShown ? @"Lineal" : self.protractorShown ? @"Winkelmesser" : @"Aus";
    self.navigationItem.rightBarButtonItems = @[more, share, pages, plus, ruler, _redo, _undo];
}

- (void)appendPage {
    XSDocument *doc = self.document;
    [doc insertPage:XSNewPageBlank like:doc.pageCount - 1 at:doc.pageCount];
}

// Pages of another PDF or note after the page in sight (docs/pdf.md).
- (void)insertPagesFromFile {
    [self finishTool];
    UIView *host = self.view;
    UIViewController *sheet = [XSInsertPagesSheet sheetFor:self.document at:self.currentPage + 1 done:^(NSString *error) {
        if (error) [XSToast show:[@"Seiten nicht eingefügt: " stringByAppendingString:error] in:host action:nil handler:nil];
    }];
    [self presentViewController:sheet animated:YES completion:nil];
}

// Scanned pages after the page in sight: a note without PDF takes the scan as its PDF (kept next to it); otherwise the
// scan's pages are appended to the note's PDF and the scan itself is not kept (docs/pdf.md).
- (void)scanPages {
    [self finishTool];
    XSDocument *doc = self.document;
    BOOL keep = doc.pdfURL == nil;
    NSURL *pdf = keep ? [XSLibrary.shared freeURLIn:doc.url.URLByDeletingLastPathComponent
                                               name:[doc.url.URLByDeletingPathExtension.lastPathComponent stringByAppendingString:@" Scan"]
                                          extension:@"pdf"]
                      : [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:
                            [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"pdf"]];
    UIView *host = self.view;
    NSInteger at = self.currentPage + 1;
    [XSScanner scanFrom:self into:pdf done:^(NSInteger pages, NSError *error) {
        if (!pages) {
            [XSToast show:error.localizedDescription ?: @"Der Scan konnte nicht gesichert werden." in:host action:nil handler:nil];
            return;
        }
        NSMutableArray *all = [NSMutableArray array];
        for (NSInteger i = 0; i < pages; i++) [all addObject:@(i)];
        [doc insertPagesOf:pdf pages:all at:at done:^(NSString *failed) {
            if (!keep || failed) [NSFileManager.defaultManager removeItemAtURL:pdf error:nil];
            if (failed) [XSToast show:[@"Seiten nicht eingefügt: " stringByAppendingString:failed] in:host action:nil handler:nil];
        }];
    }];
}

- (void)shareNote:(UIBarButtonItem *)sender {
    XSDocument *doc = self.document;
    __weak XSEditorViewController *weakSelf = self;
    // the note is exported from its file: saved first, so the export has everything written so far
    [doc saveWithCompletion:^(BOOL ok) {
        XSEditorViewController *s = weakSelf;
        if (!s || s.presentedViewController) return;
        UIViewController *sheet = [XSExportSheet sheetForNote:doc.url currentPage:s.currentPage pageCount:doc.pageCount];
        sheet.popoverPresentationController.barButtonItem = sender;
        [s presentViewController:sheet animated:YES completion:nil];
    }];
}

@end
