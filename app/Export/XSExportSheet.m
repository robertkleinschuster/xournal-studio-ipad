#import "XSExportSheet.h"

#import "XSExporter.h"
#import "XSFolderPicker.h"
#import "XSLibrary.h"
#import "XSPageRangeText.h"
#import "XSToast.h"

typedef NS_ENUM(NSInteger, XSRange) { XSRangeAll, XSRangeCurrent, XSRangeCustom };
typedef NS_ENUM(NSInteger, XSTarget) { XSTargetShare, XSTargetFiles, XSTargetLibrary };

@interface XSExportSheet () <UITextFieldDelegate, UIDocumentPickerDelegate>
@end

@implementation XSExportSheet {
    NSURL *_note;
    NSInteger _currentPage, _pageCount;
    XSExportFormat _format;
    BOOL _omissionsConfirmed;   // the iPad export's question answered for this export
    XSRange _range;
    UITextField *_rangeField;
    BOOL _busy;
    XSTarget _busyTarget;
}

+ (UIViewController *)sheetForNote:(NSURL *)note currentPage:(NSInteger)currentPage pageCount:(NSInteger)pageCount {
    XSExportSheet *sheet = [[XSExportSheet alloc] initWithStyle:UITableViewStyleInsetGrouped];
    sheet->_note = note;
    sheet->_currentPage = currentPage;
    sheet->_pageCount = pageCount;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    nav.modalPresentationStyle = UIModalPresentationPopover;
    nav.preferredContentSize = CGSizeMake(380, 560);
    nav.popoverPresentationController.adaptiveSheetPresentationController.detents =
        @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    nav.popoverPresentationController.adaptiveSheetPresentationController.prefersGrabberVisible = YES;
    return nav;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Teilen und exportieren";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                          target:self action:@selector(close)];
    _rangeField = [UITextField new];
    _rangeField.placeholder = @"z. B. 1–3, 5";
    _rangeField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    _rangeField.textAlignment = NSTextAlignmentRight;
    _rangeField.delegate = self;
    _rangeField.clearButtonMode = UITextFieldViewModeWhileEditing;
    [_rangeField addTarget:self action:@selector(rangeEdited) forControlEvents:UIControlEventEditingChanged];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

#pragma mark - Choice

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 3; }

// sections: 0 format, 1 pages (PDF only; empty otherwise), 2 where to
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 3;
    if (section == 1) return _format == XSExportPDF ? (_currentPage >= 0 ? 3 : 2) : 0;
    return _format != XSExportNote ? 3 : 2;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"Format" : section == 1 && _format == XSExportPDF ? @"Seiten" : nil;
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    if (section == 0) return _format == XSExportPDF ? @"Zum Lesen und Drucken überall: Handschrift und Hintergründe als Vektoren, Texte durchsuchbar."
                           : _format == XSExportIpad ? @"Zum Weiterschreiben mit „Markierungen“ auf dem iPad (Dateien, Mail, Notizen): die Handschrift bleibt bearbeitbar, alle Seiten. Zurück mit „PDF mit iPad-Anmerkungen importieren“."
                                                    : @"Zum Weiterschreiben in Xournal++ oder Xournal Studio – mit der PDF-Datei der Notiz, falls sie eine hat.";
    if (section == 1 && _format == XSExportPDF)
        return [NSString stringWithFormat:@"Bereich: Seiten 1 bis %ld, zum Beispiel „1–3, 5“ oder „4-“.", (long)_pageCount];
    if (section == 2) return @"Exporte landen nicht in der Bibliothek und werden nicht synchronisiert – außer du sicherst sie dort.";
    return nil;
}

// The formats in the order shown: PDF, for the iPad, the note.
- (XSExportFormat)formatOfRow:(NSInteger)row { return row == 0 ? XSExportPDF : row == 1 ? XSExportIpad : XSExportNote; }

- (XSRange)rangeOfRow:(NSInteger)row {
    if (row == 0) return XSRangeAll;
    return _currentPage >= 0 && row == 1 ? XSRangeCurrent : XSRangeCustom;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    UIListContentConfiguration *c = [UIListContentConfiguration valueCellConfiguration];
    if (ip.section == 0) {
        XSExportFormat f = [self formatOfRow:ip.row];
        c.text = f == XSExportPDF ? @"PDF" : f == XSExportIpad ? @"Für iPad (bearbeitbares PDF)" : @"Notiz (.xopp)";
        c.image = [UIImage systemImageNamed:f == XSExportPDF ? @"doc.richtext" : f == XSExportIpad ? @"pencil.tip.crop.circle" : @"pencil.and.outline"];
        cell.accessoryType = f == _format ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else if (ip.section == 1) {
        XSRange r = [self rangeOfRow:ip.row];
        c.text = r == XSRangeAll ? @"Alle Seiten" : r == XSRangeCurrent ? @"Angezeigte Seite" : @"Bereich";
        c.secondaryText = r == XSRangeAll ? [NSString stringWithFormat:@"%ld", (long)_pageCount]
                        : r == XSRangeCurrent ? [NSString stringWithFormat:@"Seite %ld", (long)_currentPage + 1] : nil;
        cell.accessoryType = r == _range ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        if (r == XSRangeCustom) {
            _rangeField.frame = CGRectMake(0, 0, 150, 34);
            cell.accessoryView = _rangeField;
            if (_range == XSRangeCustom) c.textProperties.color = UIColor.tintColor;
        }
    } else {
        XSTarget t = (XSTarget)ip.row;
        c.text = t == XSTargetShare ? @"Teilen …" : t == XSTargetFiles ? @"In Dateien sichern …" : @"In der Bibliothek sichern …";
        c.image = [UIImage systemImageNamed:t == XSTargetShare ? @"square.and.arrow.up" : t == XSTargetFiles ? @"folder" : @"books.vertical"];
        c.textProperties.color = [self ready] ? UIColor.tintColor : UIColor.secondaryLabelColor;
        if (_busy && _busyTarget == t) {
            UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [spinner startAnimating];
            cell.accessoryView = spinner;
        }
    }
    cell.contentConfiguration = c;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (_busy) return;
    if (ip.section == 0) {
        _format = [self formatOfRow:ip.row];
        [_rangeField resignFirstResponder];
        [tv reloadData];
    } else if (ip.section == 1) {
        _range = [self rangeOfRow:ip.row];
        if (_range == XSRangeCustom) [_rangeField becomeFirstResponder]; else [_rangeField resignFirstResponder];
        [tv reloadData];
    } else if ([self ready]) {
        [self export:(XSTarget)ip.row from:[tv cellForRowAtIndexPath:ip]];
    }
}

- (void)textFieldDidBeginEditing:(UITextField *)field {
    if (_range == XSRangeCustom) return;
    _range = XSRangeCustom;
    [self refreshKeepingField];
}

- (void)rangeEdited { [self refreshKeepingField]; }

// Checkmarks, hints and the actions' state follow; the range field keeps its keyboard (it is not reloaded).
- (void)refreshKeepingField {
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        NSIndexPath *ip = [self.tableView indexPathForCell:cell];
        if (ip.section == 1 && cell.accessoryView != _rangeField) cell.accessoryType = [self rangeOfRow:ip.row] == _range ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        if (ip.section == 1 && cell.accessoryView == _rangeField) cell.accessoryType = UITableViewCellAccessoryNone;
    }
    _rangeField.textColor = _range == XSRangeCustom && _rangeField.text.length && ![self chosenPages] ? UIColor.systemRedColor : UIColor.labelColor;
    [UIView performWithoutAnimation:^{
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:UITableViewRowAnimationNone];
    }];
}

/// The pages to export (nil: all of them), or nil with an invalid range (see -ready).
- (NSIndexSet *)chosenPages {
    if (_range == XSRangeCurrent) return [NSIndexSet indexSetWithIndex:(NSUInteger)_currentPage];
    if (_range == XSRangeCustom) return XSParsePageRange(_rangeField.text ?: @"", _pageCount);
    return nil;
}

- (BOOL)ready { return _format != XSExportPDF || _range != XSRangeCustom || [self chosenPages] != nil; }

#pragma mark - Export

// One export at a time: taps while one runs (or while the iPad check reads the note) do nothing - each export
// replaces the folder of the one before, which a share sheet may still be showing.
- (void)export:(XSTarget)target from:(UITableViewCell *)cell {
    if (_busy) return;
    if (_format == XSExportIpad && !_omissionsConfirmed) {
        // As the Windows app: what the iPad has no counterpart for is left out, never drawn in - said before.
        __weak XSExportSheet *weakSelf = self;
        [self setBusy:YES target:target];
        [XSExporter ipadOmissionsOf:_note done:^(NSInteger omitted) {
            XSExportSheet *s = weakSelf;
            if (!s) return;
            [s setBusy:NO target:target];
            if (s->_format != XSExportIpad) return;   // another format was chosen meanwhile: nothing to ask
            if (!omitted) { s->_omissionsConfirmed = YES; [s export:target from:cell]; return; }
            UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Nicht alles hat ein iPad-Gegenstück"
                message:[NSString stringWithFormat:@"%ld Element%@ der Notiz kann das iPad nicht bearbeiten; %@ im PDF weggelassen.",
                         (long)omitted, omitted == 1 ? @"" : @"e", omitted == 1 ? @"es wird" : @"sie werden"]
                preferredStyle:UIAlertControllerStyleAlert];
            [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
            [ask addAction:[UIAlertAction actionWithTitle:@"Trotzdem exportieren" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                s->_omissionsConfirmed = YES;
                [s export:target from:cell];
            }]];
            [s presentViewController:ask animated:YES completion:nil];
        }];
        return;
    }
    _omissionsConfirmed = NO;
    [self setBusy:YES target:target];
    __weak XSExportSheet *weakSelf = self;
    [XSExporter exportNote:_note format:_format pages:_format == XSExportPDF ? [self chosenPages] : nil
                      done:^(NSArray<NSURL *> *files, NSError *error) {
        XSExportSheet *s = weakSelf;
        if (!s) return;
        [s setBusy:NO target:target];
        if (!files) { [XSToast show:error.localizedDescription in:s.view action:nil handler:nil]; return; }
        [s deliver:files to:target];
    }];
}

- (void)setBusy:(BOOL)busy target:(XSTarget)target {
    _busy = busy;
    _busyTarget = target;
    if (busy) [_rangeField resignFirstResponder];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:UITableViewRowAnimationNone];
}

- (UITableViewCell *)cellOf:(XSTarget)target {
    return [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:target inSection:2]];
}

- (void)deliver:(NSArray<NSURL *> *)files to:(XSTarget)target {
    __weak XSExportSheet *weakSelf = self;
    if (target == XSTargetShare) {
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:files applicationActivities:nil];
        share.popoverPresentationController.sourceView = [self cellOf:target] ?: self.view;
        share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
            if (completed) [weakSelf close];
        };
        [self presentViewController:share animated:YES completion:nil];
    } else if (target == XSTargetFiles) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:files asCopy:YES];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        NSURL *file = files.firstObject;
        [self presentViewController:[XSFolderPicker sheetWithTitle:@"In der Bibliothek sichern" action:@"Sichern" chosen:^(NSURL *folder) {
            NSError *error = nil;
            NSURL *saved = [XSLibrary.shared saveCopyOf:file into:folder error:&error];
            XSExportSheet *s = weakSelf;
            if (!saved) { [XSToast show:error.localizedDescription in:s.view action:nil handler:nil]; return; }
            UIView *host = s.presentingViewController.view;
            [s close];
            [XSToast show:[NSString stringWithFormat:@"„%@“ in „%@“ gesichert", saved.lastPathComponent, folder.lastPathComponent]
                       in:host action:nil handler:nil];
        }] animated:YES completion:nil];
    }
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    UIView *host = self.presentingViewController.view;
    [self close];
    [XSToast show:@"In Dateien gesichert" in:host action:nil handler:nil];
}

@end
