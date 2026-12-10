#import "XSTaskReminders.h"

#import "XSLibrary.h"
#import "XSTaskList.h"

#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>

NSNotificationName const XSTaskReminderOpened = @"XSTaskReminderOpened";

static NSString *const kEnabledKey = @"tasks.reminders";
static NSString *const kPrefix = @"task|";       // the identifiers of this app's reminders
static const NSInteger kDefaultHour = 8;         // a due date without a time: the morning of its day
static const NSUInteger kMostPending = 60;       // iOS keeps 64

@interface XSTaskReminders () <UNUserNotificationCenterDelegate>
@end

@implementation XSTaskReminders {
    BOOL _scheduled;   // a reschedule is on its way (changes come in bursts)
    NSURL *_opened;    // a tapped reminder's todo.txt not shown yet
}

- (NSURL *)takeOpenedFile {
    NSURL *file = _opened;
    _opened = nil;
    return file;
}

+ (XSTaskReminders *)shared {
    static XSTaskReminders *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [XSTaskReminders new]; });
    return s;
}

- (BOOL)enabled { return [NSUserDefaults.standardUserDefaults boolForKey:kEnabledKey]; }

- (void)start {
    UNUserNotificationCenter.currentNotificationCenter.delegate = self;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(reschedule) name:XSTaskListDidChange object:nil];
    [nc addObserver:self selector:@selector(reschedule) name:XSLibraryDidChange object:nil];   // a sync pulled
    [nc addObserver:self selector:@selector(reschedule) name:UIApplicationWillEnterForegroundNotification object:nil];
    [self reschedule];
}

- (void)setEnabled:(BOOL)enabled done:(void (^)(BOOL))done {
    if (!enabled) {
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:kEnabledKey];
        [self reschedule];
        if (done) done(YES);
        return;
    }
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
                                                                      completionHandler:^(BOOL granted, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSUserDefaults.standardUserDefaults setBool:granted forKey:kEnabledKey];
            [self reschedule];
            if (done) done(granted);
        });
    }];
}

- (void)reschedule {
    if (_scheduled) return;
    _scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_scheduled = NO;
        [self scheduleNow];
    });
}

// When a task is announced: its time, else kDefaultHour on its day; nil when that is past.
static NSDate *FireDate(XSTask *task, NSCalendar *cal) {
    NSDateComponents *c = [task.due copy];
    if (!c) return nil;
    BOOL timed = c.hour != NSDateComponentUndefined;
    c.hour = timed ? c.hour : kDefaultHour;
    c.minute = timed && c.minute != NSDateComponentUndefined ? c.minute : 0;
    c.calendar = cal;
    NSDate *date = [cal dateFromComponents:c];
    return date && date.timeIntervalSinceNow > 0 ? date : nil;
}

static NSString *Relative(NSURL *file) {
    NSString *root = XSLibrary.shared.root.URLByStandardizingPath.path, *path = file.URLByStandardizingPath.path;
    return [path hasPrefix:[root stringByAppendingString:@"/"]] ? [path substringFromIndex:root.length + 1] : path;
}

- (void)scheduleNow {
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    NSMutableArray<UNNotificationRequest *> *requests = [NSMutableArray array];
    if (self.enabled) {
        NSCalendar *cal = NSCalendar.currentCalendar;
        NSMutableArray<NSDictionary *> *due = [NSMutableArray array];
        for (NSURL *file in XSTaskList.allFiles) {
            XSTaskList *list = [[XSTaskList alloc] initWithFile:file];
            if ([list reload]) continue;   // unreadable: nothing announced from it
            for (XSTask *task in list.tasks) {
                NSDate *date = task.done ? nil : FireDate(task, cal);
                if (date) [due addObject:@{@"date": date, @"task": task, @"list": list}];
            }
        }
        [due sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"date"] compare:b[@"date"]]; }];
        NSMutableSet *ids = [NSMutableSet set];
        for (NSDictionary *d in due) {
            if (requests.count >= kMostPending) break;
            XSTask *task = d[@"task"];
            XSTaskList *list = d[@"list"];
            NSString *rel = Relative(list.file);
            NSString *identifier = [NSString stringWithFormat:@"%@%@|%@", kPrefix, rel, task.identifier];
            if ([ids containsObject:identifier]) continue;
            [ids addObject:identifier];
            UNMutableNotificationContent *content = [UNMutableNotificationContent new];
            content.title = task.words.length ? task.words : @"Aufgabe";
            NSMutableArray *about = [NSMutableArray arrayWithArray:task.projects];
            if (XSTaskList.allFiles.count > 1) [about insertObject:list.name atIndex:0];
            content.subtitle = [about componentsJoinedByString:@" · "];
            content.body = task.dueText ? [@"Fällig " stringByAppendingString:task.dueText] : @"Fällig";
            content.sound = UNNotificationSound.defaultSound;
            content.threadIdentifier = rel;
            content.userInfo = @{@"file": rel};
            NSDateComponents *when = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour |
                                                     NSCalendarUnitMinute fromDate:d[@"date"]];
            [requests addObject:[UNNotificationRequest requestWithIdentifier:identifier content:content
                trigger:[UNCalendarNotificationTrigger triggerWithDateMatchingComponents:when repeats:NO]]];
        }
    }
    // what is no longer due (done, deleted, changed, switched off) goes; the rest is added or replaced
    [center getPendingNotificationRequestsWithCompletionHandler:^(NSArray<UNNotificationRequest *> *pending) {
        NSMutableSet *keep = [NSMutableSet set];
        for (UNNotificationRequest *r in requests) [keep addObject:r.identifier];
        NSMutableArray *gone = [NSMutableArray array];
        for (UNNotificationRequest *r in pending) {
            if ([r.identifier hasPrefix:kPrefix] && ![keep containsObject:r.identifier]) [gone addObject:r.identifier];
        }
        if (gone.count) [center removePendingNotificationRequestsWithIdentifiers:gone];
        for (UNNotificationRequest *r in requests) {
            [center addNotificationRequest:r withCompletionHandler:^(NSError *error) {
                if (error) NSLog(@"reminders: %@", error.localizedDescription);
            }];
        }
    }];
}

#pragma mark - UNUserNotificationCenterDelegate

- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completion {
    completion(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completion {
    NSString *rel = response.notification.request.content.userInfo[@"file"];
    if ([rel isKindOfClass:NSString.class] && [response.actionIdentifier isEqualToString:UNNotificationDefaultActionIdentifier]) {
        NSURL *file = [rel hasPrefix:@"/"] ? [NSURL fileURLWithPath:rel] : [XSLibrary.shared.root URLByAppendingPathComponent:rel];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_opened = file;
            [NSNotificationCenter.defaultCenter postNotificationName:XSTaskReminderOpened object:file];
        });
    }
    completion();
}

@end
