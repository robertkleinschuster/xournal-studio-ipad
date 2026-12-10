// The task list's menus and actions: the bar's "Darstellung" menu (Gruppieren nach, Filter, Erledigte anzeigen,
// Erledigte archivieren, Liste), a task's context menu and swipe actions, and the changes they make (XSTaskList).
#import "XSTasksViewController+Private.h"

#import "XSTaskEditViewController.h"
#import "XSTaskReminders.h"
#import "XSToast.h"

static NSString *AxisName(XSTaskGrouping axis) {
    switch (axis) {
        case XSTaskGroupingProject: return @"Projekt";
        case XSTaskGroupingContext: return @"Kontext";
        case XSTaskGroupingPriority: return @"Priorität";
        case XSTaskGroupingDue: return @"Fälligkeit";
        case XSTaskGroupingDocument: return @"Dokument";
        case XSTaskGroupingNone: return @"Nicht gruppieren";
    }
    return @"";
}

static NSString *AxisSymbol(XSTaskGrouping axis) {
    switch (axis) {
        case XSTaskGroupingProject: return @"folder";
        case XSTaskGroupingContext: return @"at";
        case XSTaskGroupingPriority: return @"exclamationmark.circle";
        case XSTaskGroupingDue: return @"calendar";
        case XSTaskGroupingDocument: return @"doc.text";
        case XSTaskGroupingNone: return @"list.bullet";
    }
    return @"list.bullet";
}

@implementation XSTasksViewController (Actions)

#pragma mark - The bar's menu

- (UIMenu *)optionsMenu {
    __weak XSTasksViewController *weakSelf = self;
    NSMutableArray *grouping = [NSMutableArray new];
    for (XSTaskGrouping g = XSTaskGroupingProject; g <= XSTaskGroupingNone; g++) {
        UIAction *a = [UIAction actionWithTitle:AxisName(g) image:[UIImage systemImageNamed:AxisSymbol(g)] identifier:nil
                                        handler:^(UIAction *x) { weakSelf.grouping = g; [weakSelf reload]; }];
        a.state = self.grouping == g ? UIMenuElementStateOn : UIMenuElementStateOff;
        [grouping addObject:a];
    }
    UIMenu *group = [UIMenu menuWithTitle:@"Gruppieren nach" image:[UIImage systemImageNamed:@"square.grid.3x1.below.line.grid.1x2"]
                               identifier:nil options:0 children:grouping];
    group.subtitle = AxisName(self.grouping);

    UIAction *showDone = [UIAction actionWithTitle:@"Erledigte anzeigen" image:[UIImage systemImageNamed:@"checkmark.circle"] identifier:nil
                                           handler:^(UIAction *x) { [weakSelf setShowDone:!weakSelf.list.showDone]; }];
    showDone.state = self.list.showDone ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *archive = [UIAction actionWithTitle:@"Erledigte archivieren …" image:[UIImage systemImageNamed:@"archivebox"] identifier:nil
                                          handler:^(UIAction *x) { [weakSelf confirmArchive]; }];
    archive.subtitle = @"in die done.txt daneben";

    BOOL remind = XSTaskReminders.shared.enabled;
    UIAction *reminders = [UIAction actionWithTitle:@"Erinnerungen" image:[UIImage systemImageNamed:remind ? @"bell.fill" : @"bell"]
                                         identifier:nil handler:^(UIAction *x) { [weakSelf toggleReminders]; }];
    reminders.subtitle = @"zur Uhrzeit, sonst um 8 Uhr";
    reminders.state = remind ? UIMenuElementStateOn : UIMenuElementStateOff;

    NSMutableArray *top = [NSMutableArray arrayWithObjects:group, [self filterMenu], nil];
    [top addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[showDone, archive]]];
    [top addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[reminders]]];
    UIMenu *lists = [self listsMenu];
    if (lists) [top addObject:lists];
    return [UIMenu menuWithChildren:top];
}

// The filters with their counts of open tasks, by axis; "Alle Aufgaben" clears.
- (UIMenu *)filterMenu {
    __weak XSTasksViewController *weakSelf = self;
    UIAction *all = [UIAction actionWithTitle:@"Alle Aufgaben" image:[UIImage systemImageNamed:@"tray.full"] identifier:nil
                                      handler:^(UIAction *x) { weakSelf.filter = nil; [weakSelf reload]; }];
    all.state = self.filter ? UIMenuElementStateOff : UIMenuElementStateOn;
    NSMutableArray *children = [NSMutableArray arrayWithObject:all];
    NSArray<XSTaskFilter *> *filters = [self.list filters];
    for (XSTaskGrouping axis = XSTaskGroupingProject; axis < XSTaskGroupingNone; axis++) {
        NSMutableArray *items = [NSMutableArray new];
        for (XSTaskFilter *f in filters) {
            if (f.axis != axis) continue;
            UIAction *a = [UIAction actionWithTitle:f.value image:nil identifier:nil
                                            handler:^(UIAction *x) { weakSelf.filter = f; [weakSelf reload]; }];
            a.subtitle = [NSString stringWithFormat:@"%lu offen", (unsigned long)f.count];
            a.state = [self.filter isEqual:f] ? UIMenuElementStateOn : UIMenuElementStateOff;
            [items addObject:a];
        }
        if (items.count) {
            [children addObject:[UIMenu menuWithTitle:AxisName(axis) image:[UIImage systemImageNamed:AxisSymbol(axis)]
                                           identifier:nil options:0 children:items]];
        }
    }
    UIMenu *menu = [UIMenu menuWithTitle:@"Filter" image:[UIImage systemImageNamed:@"line.3.horizontal.decrease"]
                              identifier:nil options:0 children:children];
    menu.subtitle = self.filter ? self.filter.value : @"Alle Aufgaben";
    return menu;
}

// The library's other todo.txt files (a repository each, usually); nil when this is the only one.
- (UIMenu *)listsMenu {
    NSMutableArray<NSURL *> *files = [[XSTaskList allFiles] mutableCopy];
    if (![files containsObject:self.list.file]) [files insertObject:self.list.file atIndex:0];
    if (files.count < 2) return nil;
    __weak XSTasksViewController *weakSelf = self;
    NSMutableArray *items = [NSMutableArray new];
    for (NSURL *f in files) {
        UIAction *a = [UIAction actionWithTitle:[XSTaskList nameOf:f] image:nil identifier:nil
                                        handler:^(UIAction *x) { [weakSelf switchToFile:f]; }];
        a.state = [f isEqual:self.list.file] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:a];
    }
    UIMenu *menu = [UIMenu menuWithTitle:@"Aufgabenliste" image:[UIImage systemImageNamed:@"list.bullet.rectangle"]
                              identifier:nil options:0 children:items];
    menu.subtitle = self.list.name;
    return menu;
}

// "Erinnerungen": on asks iOS for the permission; refused, the way to the Settings app is offered.
- (void)toggleReminders {
    __weak XSTasksViewController *weakSelf = self;
    BOOL on = !XSTaskReminders.shared.enabled;
    [XSTaskReminders.shared setEnabled:on done:^(BOOL ok) {
        XSTasksViewController *s = weakSelf;
        [s reload];   // the menu shows the new state
        if (ok) {
            [XSToast show:on ? @"Erinnerungen an: fällige Aufgaben melden sich zur Uhrzeit, sonst um 8 Uhr" : @"Erinnerungen aus"
                       in:s.view.window ?: s.view action:nil handler:nil];
            return;
        }
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Mitteilungen sind nicht erlaubt"
            message:@"Erlaube Xournal Studio Mitteilungen in den Einstellungen, damit fällige Aufgaben sich melden."
            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
        [a addAction:[UIAlertAction actionWithTitle:@"Einstellungen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenNotificationSettingsURLString]
                                             options:@{} completionHandler:nil];
        }]];
        [s presentViewController:a animated:YES completion:nil];
    }];
}

- (void)confirmArchive {
    NSUInteger done = 0;
    BOOL wasShown = self.list.showDone;
    self.list.showDone = YES;
    [self.list reload];
    for (XSTask *t in self.list.tasks) if (t.done) done++;
    self.list.showDone = wasShown;
    [self.list reload];
    if (!done) { [XSToast show:@"Es gibt keine erledigten Aufgaben zum Archivieren." in:self.view action:nil handler:nil]; return; }
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Erledigte Aufgaben archivieren?"
        message:[NSString stringWithFormat:@"%lu erledigte Aufgabe%@ %@ aus der todo.txt in die done.txt daneben verschoben.",
                 (unsigned long)done, done == 1 ? @"" : @"n", done == 1 ? @"wird" : @"werden"]
        preferredStyle:UIAlertControllerStyleAlert];
    __weak XSTasksViewController *weakSelf = self;
    [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Archivieren" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf.list archiveDoneWithCompletion:^(NSUInteger moved, NSError *error) {
            if (error) { [weakSelf showError:error]; return; }
            [XSToast show:[NSString stringWithFormat:@"%lu Aufgabe%@ archiviert.", (unsigned long)moved, moved == 1 ? @"" : @"n"]
                       in:weakSelf.view action:nil handler:nil];
        }];
    }]];
    [self presentViewController:ask animated:YES completion:nil];
}

#pragma mark - A task

- (UIMenu *)menuFor:(XSTask *)task {
    __weak XSTasksViewController *weakSelf = self;
    NSMutableArray *items = [NSMutableArray new];
    [items addObject:[UIAction actionWithTitle:@"Bearbeiten …" image:[UIImage systemImageNamed:@"pencil"] identifier:nil
                                       handler:^(UIAction *a) { [weakSelf editTask:task]; }]];
    if (task.linkURL) {
        UIAction *open = [UIAction actionWithTitle:@"Verknüpfte Seite öffnen" image:[UIImage systemImageNamed:@"arrow.up.forward.square"]
                                        identifier:nil handler:^(UIAction *a) { [weakSelf openLink:task]; }];
        open.subtitle = task.linkText;
        [items addObject:open];
    }
    [items addObject:[UIAction actionWithTitle:task.done ? @"Wieder öffnen" : @"Erledigt"
                                         image:[UIImage systemImageNamed:task.done ? @"circle" : @"checkmark.circle"] identifier:nil
                                       handler:^(UIAction *a) { [weakSelf toggleTask:task]; }]];
    NSMutableArray *priorities = [NSMutableArray new];
    for (NSString *p in @[@"A", @"B", @"C", @"D", @"E"]) {
        UIAction *a = [UIAction actionWithTitle:p image:nil identifier:nil handler:^(UIAction *x) { [weakSelf setPriority:p of:task]; }];
        a.state = [task.priority isEqualToString:p] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [priorities addObject:a];
    }
    UIAction *none = [UIAction actionWithTitle:@"Keine" image:nil identifier:nil handler:^(UIAction *x) { [weakSelf setPriority:nil of:task]; }];
    none.state = task.priority ? UIMenuElementStateOff : UIMenuElementStateOn;
    [priorities addObject:none];
    UIMenu *priority = [UIMenu menuWithTitle:@"Priorität" image:[UIImage systemImageNamed:@"exclamationmark.circle"] identifier:nil
                                     options:0 children:priorities];
    priority.subtitle = task.priority ?: @"Keine";
    [items addObject:priority];
    UIAction *delete = [UIAction actionWithTitle:@"Löschen" image:[UIImage systemImageNamed:@"trash"] identifier:nil
                                         handler:^(UIAction *a) { [weakSelf deleteTask:task]; }];
    delete.attributes = UIMenuElementAttributesDestructive;
    [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[delete]]];
    return [UIMenu menuWithChildren:items];
}

- (UISwipeActionsConfiguration *)leadingSwipeFor:(XSTask *)task {
    __weak XSTasksViewController *weakSelf = self;
    UIContextualAction *toggle = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
        title:task.done ? @"Wieder offen" : @"Erledigt" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [weakSelf toggleTask:task];
        done(YES);
    }];
    toggle.image = [UIImage systemImageNamed:task.done ? @"arrow.uturn.backward.circle" : @"checkmark.circle"];
    toggle.backgroundColor = task.done ? UIColor.systemGrayColor : UIColor.systemGreenColor;
    return [UISwipeActionsConfiguration configurationWithActions:@[toggle]];
}

- (UISwipeActionsConfiguration *)trailingSwipeFor:(XSTask *)task {
    __weak XSTasksViewController *weakSelf = self;
    UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Löschen"
        handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [weakSelf deleteTask:task];
        done(YES);
    }];
    delete.image = [UIImage systemImageNamed:@"trash"];
    NSMutableArray *actions = [NSMutableArray arrayWithObject:delete];
    if (task.linkURL) {
        UIContextualAction *open = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Seite"
            handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
            done(YES);
            [weakSelf openLink:task];
        }];
        open.image = [UIImage systemImageNamed:@"arrow.up.forward.square"];
        open.backgroundColor = UIColor.systemBlueColor;
        [actions addObject:open];
    }
    UISwipeActionsConfiguration *c = [UISwipeActionsConfiguration configurationWithActions:actions];
    c.performsFirstActionWithFullSwipe = NO;   // deleting needs a tap: a long swipe should not lose a task
    return c;
}

#pragma mark - Changes

- (void)newTask {
    XSTaskValues *values = [XSTaskValues new];
    // a filtered list starts the new task in its project or context
    if (self.filter && ![self.filter.value hasPrefix:@"Ohne "]) {
        if (self.filter.axis == XSTaskGroupingProject) values.projects = @[self.filter.value];
        if (self.filter.axis == XSTaskGroupingContext) values.contexts = @[self.filter.value];
    }
    UIViewController *sheet = [XSTaskEditViewController sheetForList:self.list task:nil values:values onDelete:nil];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)editTask:(XSTask *)task {
    __weak XSTasksViewController *weakSelf = self;
    UIViewController *sheet = [XSTaskEditViewController sheetForList:self.list task:task values:[self.list valuesOf:task]
                                                            onDelete:^(XSTask *t) { [weakSelf deleteTask:t]; }];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)toggleTask:(XSTask *)task {
    __weak XSTasksViewController *weakSelf = self;
    UISelectionFeedbackGenerator *feedback = [UISelectionFeedbackGenerator new];
    [feedback selectionChanged];
    [self.list toggle:task completion:^(NSError *error) { [weakSelf showError:error]; }];
}

- (void)setPriority:(NSString *)priority of:(XSTask *)task {
    __weak XSTasksViewController *weakSelf = self;
    [self.list setPriority:priority of:task completion:^(NSError *error) { [weakSelf showError:error]; }];
}

- (void)deleteTask:(XSTask *)task {
    __weak XSTasksViewController *weakSelf = self;
    [self.list remove:task completion:^(dispatch_block_t undo, NSError *error) {
        XSTasksViewController *s = weakSelf;
        if (!s) return;
        if (error) { [s showError:error]; return; }
        [XSToast show:@"Aufgabe gelöscht." in:s.view action:@"Widerrufen" handler:undo];
    }];
}

- (void)openLink:(XSTask *)task {
    if (!task.linkURL) return;
    if (![NSFileManager.defaultManager fileExistsAtPath:task.linkURL.path]) {
        [XSToast show:[NSString stringWithFormat:@"%@ gibt es nicht mehr (umbenannt oder verschoben?).", task.linkURL.lastPathComponent]
                   in:self.view action:nil handler:nil];
        return;
    }
    self.open(task.linkURL, task.linkPage);
}

@end
