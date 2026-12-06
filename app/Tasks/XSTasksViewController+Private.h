// What the task list's files share: the list itself (XSTasksViewController.m) and its menus and actions (+Actions).
#import "XSTasksViewController.h"

#import "XSTaskList.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSTasksViewController ()
@property (nonatomic) XSTaskList *list;
@property (nonatomic, copy) XSOpenPage open;
@property (nonatomic) XSTaskGrouping grouping;
@property (nonatomic, nullable) XSTaskFilter *filter;
@property (nonatomic) UICollectionView *collection;
- (void)reload;
/// Erledigte anzeigen (remembered).
- (void)setShowDone:(BOOL)showDone;
- (void)showError:(nullable NSError *)error;
/// Shows another todo.txt of the library.
- (void)switchToFile:(NSURL *)file;
@end

@interface XSTasksViewController (Actions)
/// The bar's "Darstellung" menu: Gruppieren nach, Filter, Erledigte anzeigen / archivieren, Liste.
- (UIMenu *)optionsMenu;
/// A task's context menu: Bearbeiten, Seite öffnen, Erledigt, Priorität, Löschen.
- (UIMenu *)menuFor:(XSTask *)task;
- (nullable UISwipeActionsConfiguration *)leadingSwipeFor:(XSTask *)task;
- (nullable UISwipeActionsConfiguration *)trailingSwipeFor:(XSTask *)task;
- (void)newTask;
- (void)editTask:(XSTask *)task;
- (void)toggleTask:(XSTask *)task;
- (void)openLink:(XSTask *)task;
@end

NS_ASSUME_NONNULL_END
