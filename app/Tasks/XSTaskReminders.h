// XSTaskReminders - local notifications for due tasks (docs/tasks.md "Erinnerungen"): every open task of the library's
// todo.txt files with a due date is announced at its time (time:), or at 8:00 on its day when it has none. Off until
// switched on in the task list ("Erinnerungen"), which asks for the permission; then kept in step with the files after
// every change, sync and launch. iOS holds at most 64 pending notifications: the 60 nearest are scheduled. Tapping one
// opens its task list.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A reminder was tapped: object is the todo.txt (NSURL) to show (main thread).
extern NSNotificationName const XSTaskReminderOpened;

@interface XSTaskReminders : NSObject
+ (XSTaskReminders *)shared;
/// At launch: becomes the notification center's delegate, follows the task files, schedules.
- (void)start;
@property (nonatomic, readonly) BOOL enabled;
/// Switches reminders on (asking for the permission; `done` gets NO when it is refused) or off (`done` gets YES).
- (void)setEnabled:(BOOL)enabled done:(nullable void (^)(BOOL ok))done;
/// The todo.txt of the reminder tapped last, once (nil: none waiting) - a tap that launched the app comes before the
/// library is there to show it.
- (nullable NSURL *)takeOpenedFile;
/// Schedules again from the files (after changes; coalesced).
- (void)reschedule;
@end

NS_ASSUME_NONNULL_END
