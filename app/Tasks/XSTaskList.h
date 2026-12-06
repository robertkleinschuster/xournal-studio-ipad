// XSTaskList - the tasks of one todo.txt for Objective-C (docs/tasks.md): the core's TaskRows (grouping, filters,
// counts), TaskEdit (the form's fields and the line they make) and TaskFile (line edits that keep the file's format).
//
// Which todo.txt: a folder's list is the todo.txt in the nearest folder at or above it that has one (a notebook
// repository keeps it at its root, as the Windows app does); without one, the folder's workspace root (git), else the
// library's root - where the first task creates it. In the library's root, which belongs to no workspace, the list last
// shown (or the first found) is taken, so a repository's tasks are one tap away.
//
// Reading happens on the main thread (a todo.txt is small). Every change runs between syncs on the git queue
// (XSSyncCenter performBetweenSyncs:), re-reads the file and touches only its own line; a line changed meanwhile (by a
// sync, another device, another app) is not overwritten - the change is refused and the list shows the file again.
// After a change: XSTaskListDidChange, and the workspace syncs after a quiet moment.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A todo.txt was changed by the app (object: its NSURL; main thread).
extern NSNotificationName const XSTaskListDidChange;

/// todo.txt's axes (the core's TaskGrouping, same order).
typedef NS_ENUM(NSInteger, XSTaskGrouping) {
    XSTaskGroupingProject, XSTaskGroupingContext, XSTaskGroupingPriority, XSTaskGroupingDue, XSTaskGroupingDocument,
    XSTaskGroupingNone,
};

@interface XSTask : NSObject
@property (nonatomic, readonly) NSString *identifier;       // stable while the line is unchanged (line + occurrence)
@property (nonatomic, readonly) NSString *line;             // as in the file
@property (nonatomic, readonly) NSString *words;            // what is shown (no +, @, (A) or the app's tags)
@property (nonatomic, readonly) NSArray<NSString *> *projects, *contexts;
@property (nonatomic, readonly, nullable) NSString *priority;   // "A"
@property (nonatomic, readonly) BOOL done, overdue, dueSoon;
@property (nonatomic, readonly, nullable) NSString *dueText;    // "heute 10:00", "morgen", "Mo 24.11."
@property (nonatomic, readonly, nullable) NSURL *linkURL;       // the linked note (or PDF)
@property (nonatomic, readonly) NSInteger linkPage;             // 0-based, -1: none
@property (nonatomic, readonly, nullable) NSString *linkText;   // "Blatt 3.xopp, Seite 2"
@property (nonatomic, readonly, nullable) NSDateComponents *due;    // year, month, day (+ hour, minute with a time)
@end

@interface XSTaskGroup : NSObject
@property (nonatomic, readonly) NSString *name;             // "GET", "Ohne Projekt", "Überfällig", "Erledigt", ...
@property (nonatomic, readonly) NSArray<XSTask *> *tasks;
@property (nonatomic, readonly) NSUInteger overdue;
@end

/// One entry of the filter menu: a project, context, priority, due group or document, with its open tasks.
@interface XSTaskFilter : NSObject
@property (nonatomic, readonly) XSTaskGrouping axis;
@property (nonatomic, readonly) NSString *value;            // as shown ("GET", "Priorität A", "Ohne Projekt", ...)
@property (nonatomic, readonly) NSUInteger count;
- (instancetype)initWithAxis:(XSTaskGrouping)axis value:(NSString *)value;
@end

/// A task's fields as the form edits them.
@interface XSTaskValues : NSObject <NSCopying>
@property (nonatomic, copy) NSString *words;
@property (nonatomic, copy) NSArray<NSString *> *projects, *contexts;
@property (nonatomic, copy, nullable) NSString *priority;           // "A"-"Z"
@property (nonatomic, copy, nullable) NSDateComponents *due;        // year, month, day
@property (nonatomic, copy, nullable) NSDateComponents *time;       // hour, minute (only with a due date)
@property (nonatomic, copy, nullable) NSString *doc;                // the doc: value; nil: no link
@end

@interface XSTaskList : NSObject

/// The todo.txt a folder's tasks are in (it may not exist yet).
+ (NSURL *)fileForFolder:(NSURL *)folder;
/// Every todo.txt in the library (hidden folders such as .git left out), by path.
+ (NSArray<NSURL *> *)allFiles;
/// The name a list goes by: its folder's ("Uni"), "Bibliothek" for the library's root.
+ (NSString *)nameOf:(NSURL *)file;
/// A typed project / context name as todo.txt can hold it ("Mathe A" -> "Mathe-A", a leading + or @ dropped); nil: empty.
+ (nullable NSString *)projectName:(NSString *)typed;
+ (nullable NSString *)contextName:(NSString *)typed;

- (instancetype)initWithFile:(NSURL *)file;
@property (nonatomic, readonly) NSURL *file;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) BOOL exists;
@property (nonatomic) BOOL showDone;
/// This list was shown: the library's root offers it next time (fileForFolder:).
- (void)rememberShown;

/// Reads the file again; an error (not UTF-8, unreadable) leaves the list empty and is returned.
- (nullable NSError *)reload;
@property (nonatomic, readonly) NSArray<XSTask *> *tasks;   // open by due date (none last), then done (newest first)
@property (nonatomic, readonly) NSArray<NSString *> *projects, *contexts;   // used in the file, sorted as Finder sorts
/// The groups of the tasks the filter lets through (nil: all), in their order; empty groups left out.
- (NSArray<XSTaskGroup *> *)groups:(XSTaskGrouping)grouping filter:(nullable XSTaskFilter *)filter;
/// The filters that have open tasks, with their counts.
- (NSArray<XSTaskFilter *> *)filters;
/// Open tasks due today or overdue (a badge).
- (NSUInteger)dueNowCount;

- (XSTaskValues *)valuesOf:(XSTask *)task;
/// A doc: value linking a page (0-based; -1: the note) of a note, relative to this todo.txt.
- (NSString *)linkTo:(NSURL *)note page:(NSInteger)page;
/// "Blatt 3.xopp, Seite 2" for a doc: value; nil when it names no path.
- (nullable NSString *)linkTextOf:(NSString *)doc;

// Changes (main thread in, completion on the main thread; error nil: done).
- (void)add:(XSTaskValues *)values completion:(nullable void (^)(NSError *_Nullable error))completion;
- (void)edit:(XSTask *)task values:(XSTaskValues *)values completion:(nullable void (^)(NSError *_Nullable error))completion;
/// Erledigt / wieder offen (todo.txt's "x" with today's date; the priority kept in pri:).
- (void)toggle:(XSTask *)task completion:(nullable void (^)(NSError *_Nullable error))completion;
- (void)setPriority:(nullable NSString *)priority of:(XSTask *)task completion:(nullable void (^)(NSError *_Nullable error))completion;
/// Deletes the line; `undo` puts it back where it was.
- (void)remove:(XSTask *)task completion:(nullable void (^)(dispatch_block_t _Nullable undo, NSError *_Nullable error))completion;
/// "Erledigte archivieren": the done tasks to done.txt next to todo.txt.
- (void)archiveDoneWithCompletion:(nullable void (^)(NSUInteger moved, NSError *_Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
