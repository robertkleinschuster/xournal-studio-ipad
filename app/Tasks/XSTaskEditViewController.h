// XSTaskEditViewController - a task's form (new or existing): the words, Projekte and Kontexte (chosen from the ones
// the list uses, or new), Priorität, Fällig am with an optional Uhrzeit, and the linked page. todo.txt's notation
// (+, @, (A), due:) never shows; XSTaskList turns the fields into the line (core TaskEdit). Saving writes and closes; an
// error keeps the form open with what was typed.
#import <UIKit/UIKit.h>

@class XSTask, XSTaskList, XSTaskValues;

NS_ASSUME_NONNULL_BEGIN

@interface XSTaskEditViewController : UIViewController
/// A form sheet (in its own navigation controller). `task` nil: a new task with `values` as its start (a link to the
/// page in view, the filter's project). `onDelete` (an existing task's "Löschen"): the presenter deletes, with undo.
+ (UIViewController *)sheetForList:(XSTaskList *)list task:(nullable XSTask *)task values:(XSTaskValues *)values
                          onDelete:(nullable void (^)(XSTask *task))onDelete;
@end

NS_ASSUME_NONNULL_END
