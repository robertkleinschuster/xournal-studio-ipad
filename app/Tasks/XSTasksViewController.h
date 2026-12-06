// XSTasksViewController - "Aufgaben": the tasks of one todo.txt (XSTaskList) as a list grouped by todo.txt's axes
// (Projekt, Kontext, Priorität, Fälligkeit, Dokument), docs/tasks.md. A round button ticks a task off, a tap edits it,
// the page button opens its linked page; swiping completes or deletes (with "Widerrufen"); the bar adds a task,
// groups, filters, shows or archives the done ones and switches to another list of the library.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Opens a linked note at a page (0-based; -1: where it starts).
typedef void (^XSOpenPage)(NSURL *note, NSInteger page);

@interface XSTasksViewController : UIViewController
/// The list of `file` (XSTaskList fileForFolder:); `open` opens a linked page (the presenter knows how).
- (instancetype)initWithFile:(NSURL *)file open:(XSOpenPage)open;
@end

NS_ASSUME_NONNULL_END
