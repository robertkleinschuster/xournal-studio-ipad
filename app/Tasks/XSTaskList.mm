#import "XSTaskList.h"

#import "XSLibrary.h"
#import "XSSyncCenter.h"

#include "xournal/base/Error.h"
#include "xournal/base/Log.h"
#include "xournal/base/Text.h"
#include "xournal/tasks/TaskEdit.h"
#include "xournal/tasks/TaskFile.h"
#include "xournal/tasks/TaskRows.h"

#include <algorithm>
#include <cerrno>
#include <format>

using namespace xournal;
using namespace xournal::tasks;

NSNotificationName const XSTaskListDidChange = @"XSTaskListDidChange";

static NSString *const kLastListKey = @"tasks.lastList";   // relative to the library's root
static NSErrorDomain const XSTaskErrorDomain = @"XSTaskErrorDomain";

static NSString *NS(std::wstring const &s) { return [NSString stringWithUTF8String:ToUtf8(s).c_str()] ?: @""; }
static std::wstring W(NSString *s) { return FromUtf8(s.UTF8String ?: ""); }
static NSString *PathOf(NSURL *url) { return url.URLByStandardizingPath.path; }

static NSArray<NSString *> *Strings(std::vector<std::wstring> const &list) {
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:list.size()];
    for (auto const &s : list) [out addObject:NS(s)];
    return out;
}

static std::vector<std::wstring> Wide(NSArray<NSString *> *list) {
    std::vector<std::wstring> out;
    for (NSString *s in list) out.push_back(W(s));
    return out;
}

static NSError *TaskError(NSString *text, NSString *_Nullable debug) {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:text forKey:NSLocalizedDescriptionKey];
    if (debug) info[NSDebugDescriptionErrorKey] = debug;
    return [NSError errorWithDomain:XSTaskErrorDomain code:0 userInfo:info];
}

// A core exception as the user reads it; the technical message stays in the log (the core logged it when thrown).
static NSError *ErrorFrom(std::exception const &e, NSString *what) {
    auto const *error = dynamic_cast<xournal::Error const *>(&e);
    NSString *debug = [NSString stringWithUTF8String:e.what()];
    if (error && error->Code() == EINVAL) {
        return TaskError(@"Die todo.txt ist nicht in UTF-8 (oder UTF-16) gespeichert. Xournal Studio lässt sie unverändert, "
                         @"damit nichts verloren geht.", debug);
    }
    return TaskError(what, debug);
}

#pragma mark - Values

@interface XSTask ()
@property (nonatomic) NSString *identifier;
@property (nonatomic) TaskRow row;
@end

@implementation XSTask
- (NSString *)line { return NS(_row.line); }
- (NSString *)words { return NS(_row.words); }
- (NSArray<NSString *> *)projects { return Strings(_row.projects); }
- (NSArray<NSString *> *)contexts { return Strings(_row.contexts); }
- (NSString *)priority {
    auto values = ValuesOf(_row.task);
    return values.priority ? NS(std::wstring(1, *values.priority)) : nil;
}
- (BOOL)done { return _row.task.done; }
- (BOOL)overdue { return _row.overdue; }
- (BOOL)dueSoon { return _row.dueSoon; }
- (NSString *)dueText { return _row.dueText.empty() ? nil : NS(_row.dueText); }
- (NSURL *)linkURL { return _row.link ? [NSURL fileURLWithPath:NS(_row.link->first.wstring())] : nil; }
- (NSInteger)linkPage { return _row.link ? _row.link->second : -1; }
- (NSString *)linkText { return _row.link ? NS(_row.linkText) : nil; }
- (NSDateComponents *)due {
    auto due = _row.task.Due();
    if (!due) return nil;
    NSDateComponents *c = [NSDateComponents new];
    c.year = due->year; c.month = due->month; c.day = due->day;
    if (auto time = _row.task.Time()) { c.hour = time->hour; c.minute = time->minute; }
    return c;
}
@end

@implementation XSTaskGroup
- (instancetype)initWithName:(NSString *)name tasks:(NSArray<XSTask *> *)tasks overdue:(NSUInteger)overdue {
    if ((self = [super init])) { _name = name; _tasks = tasks; _overdue = overdue; }
    return self;
}
@end

@implementation XSTaskFilter
- (instancetype)initWithAxis:(XSTaskGrouping)axis value:(NSString *)value {
    return [self initWithAxis:axis value:value count:0];
}
- (instancetype)initWithAxis:(XSTaskGrouping)axis value:(NSString *)value count:(NSUInteger)count {
    if ((self = [super init])) { _axis = axis; _value = [value copy]; _count = count; }
    return self;
}
- (BOOL)isEqual:(id)other {
    return [other isKindOfClass:XSTaskFilter.class] && ((XSTaskFilter *)other).axis == _axis && [((XSTaskFilter *)other).value isEqualToString:_value];
}
- (NSUInteger)hash { return _value.hash ^ (NSUInteger)_axis; }
- (TaskFilter)core { return { static_cast<TaskGrouping>(_axis), W(_value) }; }
@end

@implementation XSTaskValues
- (instancetype)init {
    if ((self = [super init])) { _words = @""; _projects = @[]; _contexts = @[]; }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    XSTaskValues *c = [XSTaskValues new];
    c.words = _words; c.projects = _projects; c.contexts = _contexts; c.priority = _priority;
    c.due = _due; c.time = _time; c.doc = _doc;
    return c;
}
@end

static TaskValues CoreValues(XSTaskValues *v) {
    TaskValues values;
    values.words = W(v.words);
    values.projects = Wide(v.projects);
    values.contexts = Wide(v.contexts);
    if (v.priority.length == 1) values.priority = W(v.priority)[0];
    if (v.due) values.due = Date{ (int)v.due.year, (int)v.due.month, (int)v.due.day };
    if (v.due && v.time) values.time = TimeOfDay{ (int)v.time.hour, (int)v.time.minute };
    if (v.doc.length) values.doc = W(v.doc);
    return values;
}

static XSTaskValues *ValuesFrom(TaskValues const &values) {
    XSTaskValues *v = [XSTaskValues new];
    v.words = NS(values.words);
    v.projects = Strings(values.projects);
    v.contexts = Strings(values.contexts);
    v.priority = values.priority ? NS(std::wstring(1, *values.priority)) : nil;
    if (values.due) {
        NSDateComponents *c = [NSDateComponents new];
        c.year = values.due->year; c.month = values.due->month; c.day = values.due->day;
        v.due = c;
    }
    if (values.time) {
        NSDateComponents *c = [NSDateComponents new];
        c.hour = values.time->hour; c.minute = values.time->minute;
        v.time = c;
    }
    v.doc = values.doc ? NS(*values.doc) : nil;
    return v;
}

#pragma mark - The list

@implementation XSTaskList {
    TaskRows _rows;
    NSArray<XSTask *> *_tasks;
}

+ (NSURL *)fileForFolder:(NSURL *)folder {
    NSFileManager *fm = NSFileManager.defaultManager;
    // within the folder's place: the library, or an opened folder (whose root counts as the library's does)
    NSString *root = PathOf([XSLibrary.shared rootOf:folder] ?: XSLibrary.shared.root), *path = PathOf(folder);
    for (NSString *dir = path; [dir hasPrefix:root]; dir = dir.stringByDeletingLastPathComponent) {
        NSString *todo = [dir stringByAppendingPathComponent:@"todo.txt"];
        if ([fm fileExistsAtPath:todo]) return [NSURL fileURLWithPath:todo];
        if ([dir isEqualToString:root]) break;
    }
    NSString *workspace = [XSSyncCenter.shared workspaceOf:folder];
    if (workspace) return [NSURL fileURLWithPath:[workspace stringByAppendingPathComponent:@"todo.txt"]];
    if ([path isEqualToString:PathOf(XSLibrary.shared.root)]) {
        NSString *last = [NSUserDefaults.standardUserDefaults stringForKey:kLastListKey];
        NSArray<NSURL *> *all = [self allFiles];
        NSString *wanted = [last hasPrefix:@"/"] ? last : [root stringByAppendingPathComponent:last ?: @""];
        for (NSURL *u in all) if (last && [PathOf(u) isEqualToString:wanted]) return u;
        if (all.count) return all.firstObject;
    }
    return [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"todo.txt"]];
}

+ (NSArray<NSURL *> *)allFiles {
    NSMutableArray<NSURL *> *found = [NSMutableArray new];
    for (NSURL *root in XSLibrary.shared.roots) {   // the library and the opened folders
        NSDirectoryEnumerator *e = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:nil
            options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants errorHandler:nil];
        for (NSURL *u in e) if ([u.lastPathComponent isEqualToString:@"todo.txt"]) [found addObject:u.URLByStandardizingPath];
    }
    [found sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) { return [a.path localizedStandardCompare:b.path]; }];
    return found;
}

+ (NSString *)nameOf:(NSURL *)file {
    NSString *folder = PathOf(file).stringByDeletingLastPathComponent;
    return [folder isEqualToString:PathOf(XSLibrary.shared.root)] ? @"Bibliothek" : folder.lastPathComponent;
}

+ (NSString *)projectName:(NSString *)typed {
    auto name = TodoTxt::ProjectName(W(typed));
    return name ? NS(*name) : nil;
}

+ (NSString *)contextName:(NSString *)typed {
    auto name = TodoTxt::ContextName(W(typed));
    return name ? NS(*name) : nil;
}

- (instancetype)initWithFile:(NSURL *)file {
    if ((self = [super init])) {
        _file = file.URLByStandardizingPath;
        _tasks = @[];
    }
    return self;
}

- (void)rememberShown {
    NSString *root = PathOf(XSLibrary.shared.root), *path = _file.path;
    // relative in the library (its container moves with app updates), absolute in an opened folder
    [NSUserDefaults.standardUserDefaults setObject:[path hasPrefix:[root stringByAppendingString:@"/"]]
                                                       ? [path substringFromIndex:root.length + 1] : path forKey:kLastListKey];
}

- (NSString *)name { return [XSTaskList nameOf:_file]; }
- (BOOL)exists { return [NSFileManager.defaultManager fileExistsAtPath:_file.path]; }
- (std::filesystem::path)path { return std::filesystem::path(W(_file.path)); }

- (NSError *)reload {
    NSError *error = nil;
    try {
        _rows = TaskRows::From(TaskFile([self path]).ReadLines(), [self path], _showDone);
    } catch (std::exception const &e) {
        _rows = TaskRows();
        error = ErrorFrom(e, @"Die Aufgaben konnten nicht gelesen werden.");
    }
    NSMutableArray *tasks = [NSMutableArray arrayWithCapacity:_rows.rows.size()];
    NSCountedSet *seen = [NSCountedSet new];
    for (auto const &row : _rows.rows) {
        XSTask *t = [XSTask new];
        t.row = row;
        NSString *line = NS(row.line);
        [seen addObject:line];
        t.identifier = [NSString stringWithFormat:@"%lu\n%@", (unsigned long)[seen countForObject:line], line];
        [tasks addObject:t];
    }
    _tasks = tasks;
    return error;
}

- (NSArray<XSTask *> *)tasks { return _tasks; }
- (NSArray<NSString *> *)projects { return Strings(_rows.projects); }
- (NSArray<NSString *> *)contexts { return Strings(_rows.contexts); }

- (NSArray<XSTaskGroup *> *)groups:(XSTaskGrouping)grouping filter:(XSTaskFilter *)filter {
    TaskRows shown = filter ? _rows.Filtered([filter core]) : _rows;
    // The filtered rows are a subsequence of the list in its order: each is matched to its XSTask by walking along.
    std::vector<XSTask *> objects;
    size_t j = 0;
    for (auto const &row : shown.rows) {
        while (j < _rows.rows.size() && _rows.rows[j].line != row.line) ++j;
        objects.push_back(j < _rows.rows.size() ? _tasks[j++] : nil);
    }
    NSMutableArray *groups = [NSMutableArray new];
    for (TaskGroup const &g : shown.Groups(static_cast<TaskGrouping>(grouping))) {
        NSMutableArray *tasks = [NSMutableArray new];
        for (size_t i : g.rows) if (objects[i]) [tasks addObject:objects[i]];
        [groups addObject:[[XSTaskGroup alloc] initWithName:NS(g.name) tasks:tasks overdue:g.overdue]];
    }
    return groups;
}

- (NSArray<XSTaskFilter *> *)filters {
    NSMutableArray *out = [NSMutableArray new];
    for (auto const &[f, count] : _rows.FilterCounts()) {
        [out addObject:[[XSTaskFilter alloc] initWithAxis:(XSTaskGrouping)f.by value:NS(f.value) count:count]];
    }
    return out;
}

- (NSUInteger)dueNowCount {
    NSUInteger n = 0;
    for (auto const &row : _rows.rows) if (!row.task.done && row.task.Due() && (row.overdue || row.dueDays <= 0)) ++n;
    return n;
}

- (XSTaskValues *)valuesOf:(XSTask *)task { return ValuesFrom(ValuesOf(task.row.task)); }

- (NSString *)linkTo:(NSURL *)note page:(NSInteger)page {
    return NS(TodoTxt::DocumentLink([self path], std::filesystem::path(W(PathOf(note))), (int)page));
}

- (NSString *)linkTextOf:(NSString *)doc {
    auto link = TodoTxt::ResolveDocumentLink([self path], W(doc));
    if (!link) return nil;
    std::wstring text = link->first.filename().wstring();
    if (link->second >= 0) text += std::format(L", Seite {}", link->second + 1);
    return NS(text);
}

#pragma mark - Changes

// One change: on the git queue between syncs; `work` returns NO when its line is no longer there.
- (void)change:(NSString *)what work:(BOOL (^)(TaskFile &file))work completion:(void (^)(NSError *))completion {
    std::filesystem::path path = [self path];
    NSURL *url = _file;
    [XSSyncCenter.shared performBetweenSyncs:^{
        NSError *error = nil;
        try {
            TaskFile file(path);
            if (!work(file)) {
                error = TaskError(@"Die Aufgabe wurde inzwischen geändert (synchronisiert oder in einer anderen App). "
                                  @"Die Liste zeigt jetzt den neuen Stand.", nil);
            }
        } catch (std::exception const &e) {
            LogException(std::format("tasks: {}", what.UTF8String));
            error = ErrorFrom(e, @"Die Aufgabe konnte nicht gespeichert werden.");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:XSTaskListDidChange object:url];
            [NSNotificationCenter.defaultCenter postNotificationName:XSLibraryDidChange object:nil];
            if (!error) [XSSyncCenter.shared syncSoon:url];
            if (completion) completion(error);
        });
    }];
}

- (void)replace:(XSTask *)task with:(TodoTask const &)changed what:(NSString *)what completion:(void (^)(NSError *))completion {
    std::wstring oldLine = task.row.line, newLine = changed.ToString();
    if (oldLine == newLine) { if (completion) completion(nil); return; }
    [self change:what work:^BOOL(TaskFile &file) { return file.Replace(oldLine, newLine); } completion:completion];
}

- (void)add:(XSTaskValues *)values completion:(void (^)(NSError *))completion {
    std::wstring line = Created(CoreValues(values), Today()).ToString();
    [self change:@"add" work:^BOOL(TaskFile &file) { file.Append(line); return YES; } completion:completion];
}

- (void)edit:(XSTask *)task values:(XSTaskValues *)values completion:(void (^)(NSError *))completion {
    TodoTask const &t = task.row.task;
    [self replace:task with:Edited(t, ValuesOf(t), CoreValues(values)) what:@"edit" completion:completion];
}

- (void)toggle:(XSTask *)task completion:(void (^)(NSError *))completion {
    TodoTask const &t = task.row.task;
    [self replace:task with:t.done ? t.Reopen() : t.Complete(Today()) what:@"toggle" completion:completion];
}

- (void)setPriority:(NSString *)priority of:(XSTask *)task completion:(void (^)(NSError *))completion {
    std::optional<wchar_t> p = priority.length == 1 ? std::optional(W(priority)[0]) : std::nullopt;
    [self replace:task with:TodoTxt::WithPriority(task.row.task, p) what:@"priority" completion:completion];
}

- (void)remove:(XSTask *)task completion:(void (^)(dispatch_block_t, NSError *))completion {
    std::wstring line = task.row.line;
    __block size_t index = 0;
    __weak XSTaskList *weakSelf = self;
    [self change:@"delete" work:^BOOL(TaskFile &file) {
        auto lines = file.ReadLines();
        index = static_cast<size_t>(std::find(lines.begin(), lines.end(), line) - lines.begin());
        return file.Remove(line);
    } completion:^(NSError *error) {
        dispatch_block_t undo = ^{
            [weakSelf change:@"undo delete" work:^BOOL(TaskFile &file) { file.Insert(index, line); return YES; } completion:nil];
        };
        if (completion) completion(error ? (dispatch_block_t)nil : undo, error);
    }];
}

- (void)archiveDoneWithCompletion:(void (^)(NSUInteger, NSError *))completion {
    std::filesystem::path done = [self path].parent_path() / "done.txt";
    __block size_t moved = 0;
    [self change:@"archive" work:^BOOL(TaskFile &file) {
        TaskFile archive(done);
        moved = ArchiveDone(file, archive);
        return YES;
    } completion:^(NSError *error) {
        if (completion) completion(moved, error);
    }];
}

@end
