#import "XSSyncSheetViewController.h"

#import "XSLibrary.h"
#import "XSSyncCenter.h"
#import "XSToast.h"

typedef NS_ENUM(NSInteger, XSSheetSection) { XSSheetStatus, XSSheetMode, XSSheetActions, XSSheetServer, XSSheetCount };

// The manual steps, in the order of the menu and the sheet: title, what it does, symbol.
static const XSGitAction kStepOrder[] = { XSGitActionSync, XSGitActionCommit, XSGitActionPull, XSGitActionPush, XSGitActionFetch };
static NSString *StepTitle(XSGitAction a) {
    switch (a) {
    case XSGitActionSync: return @"Synchronisieren";
    case XSGitActionCommit: return @"Commit …";
    case XSGitActionPull: return @"Pull";
    case XSGitActionPush: return @"Push";
    case XSGitActionFetch: return @"Fetch";
    }
    return @"";
}
static NSString *StepSubtitle(XSGitAction a) {
    switch (a) {
    case XSGitActionSync: return @"Commit, Pull und Push in einem";
    case XSGitActionCommit: return @"Alle Änderungen mit einer Nachricht sichern";
    case XSGitActionPull: return @"Neues vom Server holen";
    case XSGitActionPush: return @"Eigene Commits hochladen";
    case XSGitActionFetch: return @"Nur nachsehen, was der Server hat";
    }
    return @"";
}
static NSString *StepSymbol(XSGitAction a) {
    switch (a) {
    case XSGitActionSync: return @"arrow.triangle.2.circlepath";
    case XSGitActionCommit: return @"checkmark.circle";
    case XSGitActionPull: return @"arrow.down.circle";
    case XSGitActionPush: return @"arrow.up.circle";
    case XSGitActionFetch: return @"arrow.clockwise.circle";
    }
    return @"";
}
static const NSInteger kStepCount = sizeof kStepOrder / sizeof kStepOrder[0];

static NSString *Relative(NSString *path) {
    NSString *root = XSLibrary.shared.root.path;
    return [path hasPrefix:root] && path.length > root.length ? [path substringFromIndex:root.length + 1] : path.lastPathComponent;
}

@implementation XSSyncSheetViewController {
    NSString *_root;
    NSArray<NSString *> *_statusLines;
    NSArray<NSString *> *_actions;   // after the steps: "Konflikt lösen …"
}

+ (UIViewController *)sheetFor:(NSString *)root {
    XSSyncSheetViewController *sheet = [[XSSyncSheetViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    sheet->_root = root;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    return nav;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [_root isEqualToString:XSLibrary.shared.root.path] ? @"Bibliothek" : _root.lastPathComponent;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self action:@selector(close)];
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"cell"];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:XSSyncDidChange object:nil];
    [self update];
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)update {
    XSSyncCenter *center = XSSyncCenter.shared;
    XSWorkspaceState *state = [center stateOfWorkspace:_root];
    NSError *error = [center lastErrorOf:_root];
    NSMutableArray *lines = [NSMutableArray new];
    XSSyncItemState overall = state ? [state stateOf:_root] : XSSyncItemPending;
    [lines addObject:[center isSyncing:_root] ? @"Synchronisiert gerade …"
                     : overall == XSSyncItemConflict ? @"Konflikt"
                     : overall == XSSyncItemPending ? @"Ausstehend" : @"Synchronisiert"];
    if (state) [lines addObjectsFromArray:[state.details componentsSeparatedByString:@"\n"]];
    for (NSString *c in state.conflicts) [lines addObject:[NSString stringWithFormat:@"Konflikt in „%@“", Relative(c)]];
    if (error && error.code != XSSyncFailureConflict) [lines addObject:error.localizedDescription];
    BOOL automatic = [center autoSyncOf:_root];
    if (!center.online) [lines addObject:automatic ? @"Kein Netzwerk: synchronisiert wird, sobald wieder eine Verbindung besteht."
                                                   : @"Kein Netzwerk."];
    NSDate *last = [center lastSyncOf:_root];
    if (last) [lines addObject:[NSString stringWithFormat:@"Zuletzt synchronisiert: %@",
        [NSDateFormatter localizedStringFromDate:last dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle]]];
    _statusLines = lines;
    NSMutableArray *actions = [NSMutableArray new];
    if (state.conflicts.count) [actions addObject:@"Konflikt lösen …"];
    _actions = actions;
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return XSSheetCount; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == XSSheetStatus ? (NSInteger)_statusLines.count : section == XSSheetMode ? 1
         : section == XSSheetActions ? kStepCount + (NSInteger)_actions.count : 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == XSSheetStatus ? @"Status" : section == XSSheetActions ? @"Git" : section == XSSheetServer ? @"Server" : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section != XSSheetMode) return nil;
    return [XSSyncCenter.shared autoSyncOf:_root]
        ? @"Beim Start, beim Schließen einer Notiz und im Hintergrund wird alles committet, geholt und hochgeladen."
        : @"Nichts wird ohne dich committet oder hochgeladen. Beim Start wird nur nachgesehen, was der Server Neues hat.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell" forIndexPath:ip];
    UIListContentConfiguration *c = [UIListContentConfiguration cellConfiguration];
    c.textProperties.numberOfLines = 0;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (ip.section == XSSheetStatus) {
        c.text = _statusLines[(NSUInteger)ip.row];
        if (ip.row == 0) c.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    } else if (ip.section == XSSheetMode) {
        c.text = @"Automatisch synchronisieren";
        UISwitch *toggle = [UISwitch new];
        toggle.on = [XSSyncCenter.shared autoSyncOf:_root];
        [toggle addTarget:self action:@selector(autoSyncToggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else if (ip.section == XSSheetActions) {
        if (ip.row < kStepCount) {
            XSGitAction a = kStepOrder[ip.row];
            c.text = StepTitle(a);
            c.secondaryText = StepSubtitle(a);
            c.image = [UIImage systemImageNamed:StepSymbol(a)];
        } else {
            c.text = _actions[(NSUInteger)(ip.row - kStepCount)];
        }
        c.textProperties.color = UIColor.tintColor;
        BOOL busy = [XSSyncCenter.shared isSyncing:_root];
        if (busy) c.textProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = busy ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    } else if (ip.row == 0) {
        c.text = [XSGitBridge remoteURLOf:_root] ?: @"–";
        c.textProperties.color = UIColor.secondaryLabelColor;
    } else {
        c.text = @"Anmeldung ändern …";
        c.textProperties.color = UIColor.tintColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    if (ip.section != XSSheetMode) cell.accessoryView = nil;
    cell.contentConfiguration = c;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tableView deselectRowAtIndexPath:ip animated:YES];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:ip];
    if (ip.section == XSSheetServer && ip.row == 1) { [XSSyncSheetViewController askSignInFor:_root from:self]; return; }
    if (ip.section != XSSheetActions || [XSSyncCenter.shared isSyncing:_root]) return;
    if (ip.row < kStepCount) {
        [XSSyncSheetViewController perform:kStepOrder[ip.row] on:_root from:self];
    } else {
        [XSSyncSheetViewController askResolutionFor:_root from:self source:cell];
    }
}

- (void)autoSyncToggled:(UISwitch *)toggle {
    __weak XSSyncSheetViewController *weakSelf = self;
    [XSSyncCenter.shared setAutoSync:toggle.on of:_root completion:^(NSError *error) {
        XSSyncSheetViewController *s = weakSelf;
        if (!s) return;
        if (error) [XSToast show:error.localizedDescription in:s.view action:nil handler:nil];
        [s update];
    }];
}

#pragma mark - Manual git

+ (NSArray<UIMenuElement *> *)gitActionsFor:(NSString *)root from:(UIViewController *)host {
    XSSyncCenter *center = XSSyncCenter.shared;
    BOOL busy = [center isSyncing:root];
    __weak UIViewController *weakHost = host;
    NSMutableArray<UIMenuElement *> *steps = [NSMutableArray new];
    for (NSInteger i = 0; i < kStepCount; i++) {
        XSGitAction a = kStepOrder[i];
        UIAction *step = [UIAction actionWithTitle:StepTitle(a) image:[UIImage systemImageNamed:StepSymbol(a)] identifier:nil
                                           handler:^(UIAction *x) {
            UIViewController *h = weakHost;
            if (h) [XSSyncSheetViewController perform:a on:root from:h];
        }];
        step.subtitle = StepSubtitle(a);
        if (busy) step.attributes = UIMenuElementAttributesDisabled;
        [steps addObject:step];
    }
    BOOL automatic = [center autoSyncOf:root];
    UIAction *toggle = [UIAction actionWithTitle:@"Automatisch synchronisieren" image:nil identifier:nil handler:^(UIAction *x) {
        [center setAutoSync:!automatic of:root completion:^(NSError *error) {
            UIViewController *h = weakHost;
            if (h) [XSToast show:error ? error.localizedDescription
                                       : !automatic ? @"Wird jetzt automatisch synchronisiert."
                                                    : @"Automatik aus: nichts wird ohne dich committet oder hochgeladen."
                              in:h.view action:nil handler:nil];
        }];
    }];
    toggle.state = automatic ? UIMenuElementStateOn : UIMenuElementStateOff;
    return @[[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:steps], toggle];
}

static NSString *DoneText(XSGitAction action, XSSyncOutcome *outcome) {
    NSUInteger pulled = outcome.pulledFiles.count;
    NSString *got = pulled == 1 ? @"1 Datei geholt" : [NSString stringWithFormat:@"%lu Dateien geholt", (unsigned long)pulled];
    switch (action) {
    case XSGitActionSync: return @"Synchronisiert.";
    case XSGitActionCommit: return outcome.committed ? @"Committet (noch nicht hochgeladen)." : @"Nichts zu committen.";
    case XSGitActionPull: return pulled ? [got stringByAppendingString:@"."] : @"Auf dem Server gibt es nichts Neues.";
    case XSGitActionPush: return outcome.pushed ? @"Hochgeladen." : @"Nichts hochzuladen.";
    case XSGitActionFetch: return @"Stand des Servers abgerufen.";
    }
    return @"";
}

+ (void)perform:(XSGitAction)action on:(NSString *)root from:(UIViewController *)host {
    __weak UIViewController *weakHost = host;
    void (^run)(NSString *) = ^(NSString *message) {
        [XSSyncCenter.shared perform:action on:root message:message completion:^(XSSyncOutcome *outcome, NSError *error) {
            UIViewController *h = weakHost;
            if (!h) return;
            if (error.code == XSSyncFailureConflict) {
                [XSToast show:error.localizedDescription in:h.view action:@"Lösen" handler:^{
                    UIViewController *hh = weakHost;
                    if (hh) [XSSyncSheetViewController askResolutionFor:root from:hh source:nil];
                }];
                return;
            }
            [XSToast show:error ? error.localizedDescription : DoneText(action, outcome) in:h.view action:nil handler:nil];
        }];
    };
    if (action != XSGitActionCommit) { run(nil); return; }
    XSWorkspaceState *state = [XSSyncCenter.shared stateOfWorkspace:root];
    NSString *what = state.changedFiles == 1 ? @"1 geänderte Datei"
                   : [NSString stringWithFormat:@"%lu geänderte Dateien", (unsigned long)state.changedFiles];
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Commit"
        message:[NSString stringWithFormat:@"%@ werden committet (nicht hochgeladen). Nachricht:", what]
        preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = [NSString stringWithFormat:@"Sync from %@", XSSyncCenter.shared.machineName];
        f.autocapitalizationType = UITextAutocapitalizationTypeSentences;
        f.returnKeyType = UIReturnKeyDone;
    }];
    [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *commit = [UIAlertAction actionWithTitle:@"Commit" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *text = [ask.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        run(text ?: @"");
    }];
    [ask addAction:commit];
    ask.preferredAction = commit;
    [host presentViewController:ask animated:YES completion:nil];
}

+ (void)askResolutionFor:(NSString *)root from:(UIViewController *)host source:(id)source {
    XSWorkspaceState *state = [XSSyncCenter.shared stateOfWorkspace:root];
    NSMutableArray *names = [NSMutableArray new];
    for (NSString *c in state.conflicts) [names addObject:[NSString stringWithFormat:@"„%@“", Relative(c)]];
    NSString *message = [NSString stringWithFormat:@"%@ wurde hier und auf einem anderen Gerät geändert. Deine Änderungen "
                         "sind gesichert, aber noch nicht hochgeladen. Welche Version soll gelten?",
                         names.count ? [names componentsJoinedByString:@", "] : @"Eine Notiz"];
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Konflikt lösen" message:message
                                                          preferredStyle:UIAlertControllerStyleActionSheet];
    __weak UIViewController *weakHost = host;
    void (^answer)(XSResolution, NSString *) = ^(XSResolution resolution, NSString *done) {
        [XSSyncCenter.shared resolve:root with:resolution completion:^(NSError *error) {
            UIViewController *h = weakHost;
            if (h) [XSToast show:error ? error.localizedDescription : done in:h.view action:nil handler:nil];
        }];
    };
    [ask addAction:[UIAlertAction actionWithTitle:@"Beide behalten (meine als Kopie)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        answer(XSResolutionKeepBoth, @"Gelöst: deine Version liegt als Kopie daneben.");
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Meine behalten" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        answer(XSResolutionKeepMine, @"Gelöst: deine Version gilt; die andere bleibt in der Git-Historie.");
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Version vom anderen Gerät übernehmen" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        answer(XSResolutionTakeServer, @"Gelöst: die Version vom anderen Gerät gilt; deine bleibt in der Git-Historie.");
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Später" style:UIAlertActionStyleCancel handler:nil]];
    if ([source isKindOfClass:UIView.class]) {
        ask.popoverPresentationController.sourceView = source;
        ask.popoverPresentationController.sourceRect = [source bounds];
    } else if ([source isKindOfClass:UIBarButtonItem.class]) {
        ask.popoverPresentationController.barButtonItem = source;
    } else {
        ask.popoverPresentationController.sourceView = host.view;
        ask.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(host.view.bounds), CGRectGetMidY(host.view.bounds), 1, 1);
        ask.popoverPresentationController.permittedArrowDirections = 0;
    }
    [host presentViewController:ask animated:YES completion:nil];
}

+ (void)askSignInFor:(NSString *)root from:(UIViewController *)host {
    NSString *url = [XSGitBridge remoteURLOf:root];
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Anmeldung ändern"
        message:[NSString stringWithFormat:@"Benutzername und Token für %@. Sie bleiben nur auf diesem Gerät.", url ?: @"den Server"]
        preferredStyle:UIAlertControllerStyleAlert];
    NSString *user = url ? [XSGitBridge signInUserFor:url] : nil;
    [ask addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = @"Benutzername";
        f.text = user;
        f.autocapitalizationType = UITextAutocapitalizationTypeNone;
        f.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = @"Token";
        f.secureTextEntry = YES;
    }];
    __weak UIViewController *weakHost = host;
    [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Sichern" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [XSSyncCenter.shared updateSignIn:root user:ask.textFields[0].text ?: @"" token:ask.textFields[1].text ?: @"" completion:^(NSError *error) {
            UIViewController *h = weakHost;
            if (h) [XSToast show:error ? error.localizedDescription : @"Angemeldet und synchronisiert." in:h.view action:nil handler:nil];
        }];
    }]];
    [host presentViewController:ask animated:YES completion:nil];
}

@end
