#import "XSSyncSheetViewController.h"

#import "XSLibrary.h"
#import "XSSyncCenter.h"
#import "XSToast.h"

typedef NS_ENUM(NSInteger, XSSheetSection) { XSSheetStatus, XSSheetActions, XSSheetServer, XSSheetCount };

static NSString *Relative(NSString *path) {
    NSString *root = XSLibrary.shared.root.path;
    return [path hasPrefix:root] && path.length > root.length ? [path substringFromIndex:root.length + 1] : path.lastPathComponent;
}

@implementation XSSyncSheetViewController {
    NSString *_root;
    NSArray<NSString *> *_statusLines;
    NSArray<NSString *> *_actions;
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
    if (!center.online) [lines addObject:@"Kein Netzwerk: synchronisiert wird, sobald wieder eine Verbindung besteht."];
    NSDate *last = [center lastSyncOf:_root];
    if (last) [lines addObject:[NSString stringWithFormat:@"Zuletzt synchronisiert: %@",
        [NSDateFormatter localizedStringFromDate:last dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle]]];
    _statusLines = lines;
    NSMutableArray *actions = [NSMutableArray arrayWithObject:@"Jetzt synchronisieren"];
    if (state.conflicts.count) [actions addObject:@"Konflikt lösen …"];
    _actions = actions;
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return XSSheetCount; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == XSSheetStatus ? (NSInteger)_statusLines.count : section == XSSheetActions ? (NSInteger)_actions.count : 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == XSSheetStatus ? @"Status" : section == XSSheetServer ? @"Server" : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell" forIndexPath:ip];
    UIListContentConfiguration *c = [UIListContentConfiguration cellConfiguration];
    c.textProperties.numberOfLines = 0;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (ip.section == XSSheetStatus) {
        c.text = _statusLines[(NSUInteger)ip.row];
        if (ip.row == 0) c.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    } else if (ip.section == XSSheetActions) {
        c.text = _actions[(NSUInteger)ip.row];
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
    cell.contentConfiguration = c;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tableView deselectRowAtIndexPath:ip animated:YES];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:ip];
    if (ip.section == XSSheetServer && ip.row == 1) { [XSSyncSheetViewController askSignInFor:_root from:self]; return; }
    if (ip.section != XSSheetActions || [XSSyncCenter.shared isSyncing:_root]) return;
    if (ip.row == 0) {
        __weak XSSyncSheetViewController *weakSelf = self;
        [XSSyncCenter.shared syncNow:_root completion:^(NSError *error) {
            XSSyncSheetViewController *s = weakSelf;
            if (s) [XSToast show:error ? error.localizedDescription : @"Synchronisiert." in:s.view action:nil handler:nil];
        }];
    } else {
        [XSSyncSheetViewController askResolutionFor:_root from:self source:cell];
    }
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
