#import "XSTaskEditViewController.h"

#import "XSTaskList.h"

typedef NS_ENUM(NSInteger, XSRow) {
    XSRowWords, XSRowProjects, XSRowContexts, XSRowPriority, XSRowDue, XSRowDueDate, XSRowTime, XSRowTimePicker,
    XSRowLink, XSRowDelete,
};

@interface XSTaskEditViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@end

@implementation XSTaskEditViewController {
    XSTaskList *_list;
    XSTask *_task;
    XSTaskValues *_values;
    void (^_onDelete)(XSTask *);
    BOOL _wordsRequired;            // an existing task without words (only projects, a date) stays editable without
    UITableView *_table;
    NSArray<NSArray<NSNumber *> *> *_sections;
    UITextField *_words;
    UIBarButtonItem *_save;
    BOOL _saving;
}

+ (UIViewController *)sheetForList:(XSTaskList *)list task:(XSTask *)task values:(XSTaskValues *)values
                          onDelete:(void (^)(XSTask *))onDelete {
    XSTaskEditViewController *form = [XSTaskEditViewController new];
    form->_list = list;
    form->_task = task;
    form->_values = [values copy];
    form->_onDelete = onDelete;
    form->_wordsRequired = !task || values.words.length > 0;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:form];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    return nav;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _task ? @"Aufgabe" : @"Neue Aufgabe";
    self.navigationItem.subtitle = _list.name;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                          target:self action:@selector(cancel)];
    _save = [[UIBarButtonItem alloc] initWithTitle:_task ? @"Sichern" : @"Hinzufügen" style:UIBarButtonItemStyleProminent
                                            target:self action:@selector(save)];
    self.navigationItem.rightBarButtonItem = _save;

    _words = [UITextField new];
    _words.text = _values.words;
    _words.placeholder = @"Was ist zu tun?";
    _words.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _words.adjustsFontForContentSizeCategory = YES;
    _words.clearButtonMode = UITextFieldViewModeWhileEditing;
    _words.returnKeyType = UIReturnKeyDone;
    _words.delegate = self;
    _words.accessibilityLabel = @"Aufgabe";
    [_words addTarget:self action:@selector(wordsChanged) forControlEvents:UIControlEventEditingChanged];

    _table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _table.dataSource = self;
    _table.delegate = self;
    _table.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:_table];
    [self rebuild];
    [self wordsChanged];
    // A modal form loses nothing typed by a swipe down: it asks the delegate first (below).
    self.navigationController.presentationController.delegate = (id<UIAdaptivePresentationControllerDelegate>)self;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_task) [_words becomeFirstResponder];   // a new task: write right away (keyboard or Scribble)
}

- (void)rebuild {
    NSMutableArray *sections = [NSMutableArray arrayWithObjects:@[@(XSRowWords)], @[@(XSRowProjects), @(XSRowContexts), @(XSRowPriority)], nil];
    NSMutableArray *due = [NSMutableArray arrayWithObject:@(XSRowDue)];
    if (_values.due) {
        [due addObjectsFromArray:@[@(XSRowDueDate), @(XSRowTime)]];
        if (_values.time) [due addObject:@(XSRowTimePicker)];
    }
    [sections addObject:due];
    if (_values.doc) [sections addObject:@[@(XSRowLink)]];
    if (_task && _onDelete) [sections addObject:@[@(XSRowDelete)]];
    _sections = sections;
    [_table reloadData];
}

#pragma mark - Saving

- (void)wordsChanged {
    _values.words = [_words.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    _save.enabled = !_saving && (!_wordsRequired || _values.words.length > 0);
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (_save.enabled) [self save];
    return NO;
}

- (BOOL)changed { return !_task ? _values.words.length > 0 : ![self sameAs:[_list valuesOf:_task]]; }

- (BOOL)sameAs:(XSTaskValues *)v {
    return [v.words isEqualToString:_values.words] && [v.projects isEqualToArray:_values.projects]
        && [v.contexts isEqualToArray:_values.contexts] && (v.priority == _values.priority || [v.priority isEqualToString:_values.priority])
        && (v.due == _values.due || [v.due isEqual:_values.due]) && (v.time == _values.time || [v.time isEqual:_values.time])
        && (v.doc == _values.doc || [v.doc isEqualToString:_values.doc]);
}

- (void)save {
    [self wordsChanged];
    if (!_save.enabled) return;
    _saving = YES;
    _save.enabled = NO;
    __weak XSTaskEditViewController *weakSelf = self;
    void (^done)(NSError *) = ^(NSError *error) {
        XSTaskEditViewController *s = weakSelf;
        if (!s) return;
        s->_saving = NO;
        if (error) {   // the form stays, with what was typed
            [s wordsChanged];
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Nicht gespeichert" message:error.localizedDescription
                                                                preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [s presentViewController:a animated:YES completion:nil];
            return;
        }
        [s dismissViewControllerAnimated:YES completion:nil];
    };
    if (_task) [_list edit:_task values:_values completion:done];
    else [_list add:_values completion:done];
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (BOOL)presentationControllerShouldDismiss:(UIPresentationController *)controller { return ![self changed]; }

- (void)presentationControllerDidAttemptToDismiss:(UIPresentationController *)controller {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak XSTaskEditViewController *weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:_task ? @"Sichern" : @"Hinzufügen" style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *x) { [weakSelf save]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Änderungen verwerfen" style:UIAlertActionStyleDestructive
                                        handler:^(UIAlertAction *x) { [weakSelf cancel]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Weiter bearbeiten" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.barButtonItem = self.navigationItem.leftBarButtonItem;
    [self presentViewController:a animated:YES completion:nil];
}

#pragma mark - Rows

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_sections[s].count; }

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    XSRow first = (XSRow)_sections[s].firstObject.integerValue;
    if (first == XSRowLink) return @"Der Pfeil in der Liste öffnet diese Seite.";
    if (first == XSRowProjects) return @"Projekte sind z. B. Fächer (GET, Mathe), Kontexte der Anlass (VO-Prüfung, Uni) – "
                                       @"wie in Xournal Studio für Windows.";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    XSRow row = (XSRow)_sections[ip.section][ip.row].integerValue;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIListContentConfiguration *c = [UIListContentConfiguration valueCellConfiguration];
    switch (row) {
        case XSRowWords: {
            _words.translatesAutoresizingMaskIntoConstraints = NO;
            [cell.contentView addSubview:_words];
            UILayoutGuide *m = cell.contentView.layoutMarginsGuide;
            [NSLayoutConstraint activateConstraints:@[
                [_words.leadingAnchor constraintEqualToAnchor:m.leadingAnchor],
                [_words.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],
                [_words.topAnchor constraintEqualToAnchor:m.topAnchor constant:4],
                [_words.bottomAnchor constraintEqualToAnchor:m.bottomAnchor constant:-4],
                [_words.heightAnchor constraintGreaterThanOrEqualToConstant:36],
            ]];
            return cell;
        }
        case XSRowProjects:
        case XSRowContexts:
        case XSRowPriority:
            return [self menuCell:row];
        case XSRowDue:
            c.text = @"Fällig am";
            c.image = [UIImage systemImageNamed:@"calendar"];
            cell.accessoryView = [self switchOn:_values.due != nil action:@selector(dueSwitched:) label:@"Fällig am"];
            break;
        case XSRowDueDate:
            c.text = @"Datum";
            cell.accessoryView = [self pickerFor:UIDatePickerModeDate];
            break;
        case XSRowTime:
            c.text = @"Uhrzeit";
            c.image = [UIImage systemImageNamed:@"clock"];
            cell.accessoryView = [self switchOn:_values.time != nil action:@selector(timeSwitched:) label:@"Uhrzeit"];
            break;
        case XSRowTimePicker:
            c.text = @"Um";
            cell.accessoryView = [self pickerFor:UIDatePickerModeTime];
            break;
        case XSRowLink:
            c.text = [_list linkTextOf:_values.doc] ?: _values.doc;
            c.secondaryText = nil;
            c.image = [UIImage systemImageNamed:@"doc.text"];
            c.textProperties.numberOfLines = 2;
            cell.accessoryView = [self removeLinkButton];
            break;
        case XSRowDelete:
            c = [UIListContentConfiguration cellConfiguration];
            c.text = @"Aufgabe löschen";
            c.textProperties.color = UIColor.systemRedColor;
            c.textProperties.alignment = UIListContentTextAlignmentCenter;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
    }
    cell.contentConfiguration = c;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if ((XSRow)_sections[ip.section][ip.row].integerValue != XSRowDelete) return;
    XSTask *task = _task;
    void (^onDelete)(XSTask *) = _onDelete;
    [self dismissViewControllerAnimated:YES completion:^{ onDelete(task); }];   // the list says "gelöscht" with Widerrufen
}

- (UISwitch *)switchOn:(BOOL)on action:(SEL)action label:(NSString *)label {
    UISwitch *s = [UISwitch new];
    s.on = on;
    s.accessibilityLabel = label;
    [s addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return s;
}

- (UIDatePicker *)pickerFor:(UIDatePickerMode)mode {
    UIDatePicker *p = [UIDatePicker new];
    p.datePickerMode = mode;
    p.preferredDatePickerStyle = UIDatePickerStyleCompact;
    p.locale = [NSLocale localeWithLocaleIdentifier:@"de_AT"];
    NSCalendar *cal = NSCalendar.currentCalendar;
    NSDateComponents *c = [(mode == UIDatePickerModeDate ? _values.due : _values.time) copy];
    if (mode == UIDatePickerModeTime) { c.year = 2000; c.month = 1; c.day = 1; }
    p.date = [cal dateFromComponents:c] ?: NSDate.date;
    [p sizeToFit];
    [p addTarget:self action:mode == UIDatePickerModeDate ? @selector(dateChanged:) : @selector(timeChanged:)
        forControlEvents:UIControlEventValueChanged];
    return p;
}

- (UIButton *)removeLinkButton {
    UIButtonConfiguration *bc = [UIButtonConfiguration plainButtonConfiguration];
    bc.image = [UIImage systemImageNamed:@"xmark.circle.fill"];
    bc.baseForegroundColor = UIColor.tertiaryLabelColor;
    __weak XSTaskEditViewController *weakSelf = self;
    UIButton *b = [UIButton buttonWithConfiguration:bc primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
        XSTaskEditViewController *s = weakSelf;
        if (!s) return;
        s->_values.doc = nil;
        [s rebuild];
    }]];
    b.accessibilityLabel = @"Verknüpfung entfernen";
    [b sizeToFit];
    return b;
}

#pragma mark - Dates

- (void)dueSwitched:(UISwitch *)s {
    if (s.on) {
        // tomorrow: the usual first answer to "until when"
        NSCalendar *cal = NSCalendar.currentCalendar;
        NSDate *tomorrow = [cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:NSDate.date options:0];
        _values.due = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:tomorrow];
    } else {
        _values.due = nil;
        _values.time = nil;   // a time only with a date
    }
    [self rebuild];
}

- (void)timeSwitched:(UISwitch *)s {
    if (s.on) {
        NSDateComponents *c = [NSDateComponents new];
        c.hour = 9; c.minute = 0;
        _values.time = c;
    } else {
        _values.time = nil;
    }
    [self rebuild];
}

- (void)dateChanged:(UIDatePicker *)p {
    _values.due = [NSCalendar.currentCalendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:p.date];
}

- (void)timeChanged:(UIDatePicker *)p {
    _values.time = [NSCalendar.currentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:p.date];
}

#pragma mark - Projects, contexts, priority

static NSString *Joined(NSArray<NSString *> *names) { return names.count ? [names componentsJoinedByString:@", "] : @"Keine"; }

// A row that is a pop-up button: its title, the chosen value, and a menu (names to tick, or the priorities).
- (UITableViewCell *)menuCell:(XSRow)row {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIButtonConfiguration *bc = [UIButtonConfiguration plainButtonConfiguration];
    bc.contentInsets = NSDirectionalEdgeInsetsMake(12, 0, 12, 0);
    bc.imagePadding = 12;
    bc.baseForegroundColor = UIColor.labelColor;
    NSString *title = row == XSRowProjects ? @"Projekte" : row == XSRowContexts ? @"Kontexte" : @"Priorität";
    NSString *value = row == XSRowProjects ? Joined(_values.projects) : row == XSRowContexts ? Joined(_values.contexts)
                    : _values.priority ?: @"Keine";
    bc.image = [UIImage systemImageNamed:row == XSRowProjects ? @"folder" : row == XSRowContexts ? @"at" : @"exclamationmark.circle"];
    bc.title = title;
    bc.subtitle = value;
    bc.subtitleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attrs) {
        NSMutableDictionary *a = [attrs mutableCopy];
        a[NSForegroundColorAttributeName] = UIColor.secondaryLabelColor;
        return a;
    };
    __weak XSTaskEditViewController *weakSelf = self;
    UIButton *button = [UIButton buttonWithConfiguration:bc primaryAction:nil];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    button.showsMenuAsPrimaryAction = YES;
    button.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray *)) {
        completion([weakSelf menuItemsFor:row] ?: @[]);
    }]]];
    button.accessibilityLabel = title;
    button.accessibilityValue = value;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:button];
    UILayoutGuide *m = cell.contentView.layoutMarginsGuide;
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.up.chevron.down"]];
    chevron.tintColor = UIColor.tertiaryLabelColor;
    chevron.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:chevron];
    [NSLayoutConstraint activateConstraints:@[
        [button.leadingAnchor constraintEqualToAnchor:m.leadingAnchor],
        [button.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],
        [button.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor],
        [button.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor],
        [chevron.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],
        [chevron.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
    ]];
    return cell;
}

- (NSArray<UIMenuElement *> *)menuItemsFor:(XSRow)row {
    __weak XSTaskEditViewController *weakSelf = self;
    if (row == XSRowPriority) {
        NSMutableArray *items = [NSMutableArray new];
        for (NSString *p in @[@"A", @"B", @"C", @"D", @"E"]) {
            UIAction *a = [UIAction actionWithTitle:p image:nil identifier:nil handler:^(UIAction *x) { [weakSelf setPriority:p]; }];
            a.state = [_values.priority isEqualToString:p] ? UIMenuElementStateOn : UIMenuElementStateOff;
            [items addObject:a];
        }
        UIAction *none = [UIAction actionWithTitle:@"Keine" image:nil identifier:nil handler:^(UIAction *x) { [weakSelf setPriority:nil]; }];
        none.state = _values.priority ? UIMenuElementStateOff : UIMenuElementStateOn;
        [items addObject:none];
        return items;
    }
    BOOL projects = row == XSRowProjects;
    NSArray<NSString *> *chosen = projects ? _values.projects : _values.contexts;
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithArray:projects ? _list.projects : _list.contexts];
    for (NSString *n in chosen) if (![names containsObject:n]) [names addObject:n];
    NSMutableArray *items = [NSMutableArray new];
    for (NSString *n in names) {
        UIAction *a = [UIAction actionWithTitle:n image:nil identifier:nil handler:^(UIAction *x) { [weakSelf toggleName:n project:projects]; }];
        a.state = [chosen containsObject:n] ? UIMenuElementStateOn : UIMenuElementStateOff;
        a.attributes = UIMenuElementAttributesKeepsMenuPresented;   // tick several in one go
        [items addObject:a];
    }
    UIAction *add = [UIAction actionWithTitle:projects ? @"Neues Projekt …" : @"Neuer Kontext …" image:[UIImage systemImageNamed:@"plus"]
                                   identifier:nil handler:^(UIAction *x) { [weakSelf askNewName:projects]; }];
    [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[add]]];
    return items;
}

- (void)setPriority:(NSString *)priority {
    _values.priority = priority;
    [self rebuild];
}

- (void)toggleName:(NSString *)name project:(BOOL)project {
    NSMutableArray *list = [(project ? _values.projects : _values.contexts) mutableCopy];
    if ([list containsObject:name]) [list removeObject:name]; else [list addObject:name];
    if (project) _values.projects = list; else _values.contexts = list;
    [_table reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)askNewName:(BOOL)project {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:project ? @"Neues Projekt" : @"Neuer Kontext"
        message:project ? @"Zum Beispiel ein Fach: GET, Mathe, Physik." : @"Zum Beispiel: VO-Prüfung, Uni, Zuhause."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.placeholder = @"Name";
        f.autocapitalizationType = UITextAutocapitalizationTypeSentences;
    }];
    __weak XSTaskEditViewController *weakSelf = self;
    __weak UIAlertController *weakAlert = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Hinzufügen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *typed = weakAlert.textFields.firstObject.text ?: @"";
        NSString *name = project ? [XSTaskList projectName:typed] : [XSTaskList contextName:typed];
        XSTaskEditViewController *s = weakSelf;
        if (!name || !s) return;
        NSArray *current = project ? s->_values.projects : s->_values.contexts;
        if (![current containsObject:name]) [s toggleName:name project:project];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
