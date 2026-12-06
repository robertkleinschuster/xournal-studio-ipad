// The editor's part in the tasks (docs/tasks.md): a task linked to the page in sight, and the note's task list as a
// sheet. A task's page in this note is scrolled to; a page in another note opens that note in this editor's place
// (through the library, which knows how to open notes and PDFs).
#import "XSEditorViewController+Private.h"

#import "XSLibraryViewController.h"
#import "XSTaskEditViewController.h"
#import "XSTaskList.h"
#import "XSTasksViewController.h"

@implementation XSEditorViewController (Tasks)

- (NSArray<UIMenuElement *> *)taskMenuElements {
    __weak XSEditorViewController *weakSelf = self;
    UIAction *add = [UIAction actionWithTitle:@"Aufgabe zu dieser Seite …" image:[UIImage systemImageNamed:@"checklist.unchecked"]
                                   identifier:nil handler:^(UIAction *a) { [weakSelf addTaskForPage]; }];
    add.subtitle = @"in die Aufgabenliste, mit Sprung hierher";
    UIAction *list = [UIAction actionWithTitle:@"Aufgaben" image:[UIImage systemImageNamed:@"checklist"]
                                    identifier:nil handler:^(UIAction *a) { [weakSelf showTasks]; }];
    return @[[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[add, list]]];
}

- (NSURL *)taskFile { return [XSTaskList fileForFolder:self.document.url.URLByDeletingLastPathComponent]; }

- (void)addTaskForPage {
    [self finishTool];
    XSTaskList *list = [[XSTaskList alloc] initWithFile:[self taskFile]];
    [list reload];   // its projects and contexts to choose from
    XSTaskValues *values = [XSTaskValues new];
    values.doc = [list linkTo:self.document.url page:self.currentPage];
    UIViewController *sheet = [XSTaskEditViewController sheetForList:list task:nil values:values onDelete:nil];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)showTasks {
    [self finishTool];
    __weak XSEditorViewController *weakSelf = self;
    XSTasksViewController *tasks = [[XSTasksViewController alloc] initWithFile:[self taskFile] open:^(NSURL *note, NSInteger page) {
        [weakSelf dismissViewControllerAnimated:YES completion:^{ [weakSelf openTaskPage:note page:page]; }];
    }];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:tasks];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.navigationBar.prefersLargeTitles = YES;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openTaskPage:(NSURL *)note page:(NSInteger)page {
    if ([note.URLByStandardizingPath isEqual:self.document.url.URLByStandardizingPath]) {
        if (page >= 0) [self goToPage:page animated:YES];
        return;
    }
    UINavigationController *nav = self.navigationController;
    NSArray *stack = nav.viewControllers;
    NSUInteger at = [stack indexOfObject:self];
    XSLibraryViewController *library = nil;
    for (UIViewController *vc in stack.reverseObjectEnumerator) {
        if ([vc isKindOfClass:XSLibraryViewController.class]) { library = (XSLibraryViewController *)vc; break; }
    }
    if (!library || at == NSNotFound || at == 0) return;
    [nav popToViewController:stack[at - 1] animated:NO];   // this note closes (saved) as when going back
    [library openURL:note page:page];
}

@end
