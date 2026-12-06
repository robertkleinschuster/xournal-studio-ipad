#import "XSBackgroundSync.h"

#import "XSSyncCenter.h"

#import <BackgroundTasks/BackgroundTasks.h>

NSString *const XSBackgroundRefreshTask = @"tools.robs.xournalstudio.sync";
NSString *const XSBackgroundProcessingTask = @"tools.robs.xournalstudio.sync-processing";

static const NSTimeInterval kEarliest = 15 * 60;

@implementation XSBackgroundSync

+ (void)registerTasks {
    for (NSString *identifier in @[XSBackgroundRefreshTask, XSBackgroundProcessingTask]) {
        BOOL ok = [BGTaskScheduler.sharedScheduler registerForTaskWithIdentifier:identifier usingQueue:nil
                                                                   launchHandler:^(__kindof BGTask *task) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self run:task]; });   // the sync center lives on the main thread
        }];
        if (!ok) NSLog(@"background sync: %@ not registered (Info.plist)", identifier);
    }
}

+ (void)schedule {
    if (!XSSyncCenter.shared.workspaces.count) return;   // nothing to sync: iOS is not asked to wake the app
    NSDate *earliest = [NSDate dateWithTimeIntervalSinceNow:kEarliest];
    BGAppRefreshTaskRequest *refresh = [[BGAppRefreshTaskRequest alloc] initWithIdentifier:XSBackgroundRefreshTask];
    refresh.earliestBeginDate = earliest;
    BGProcessingTaskRequest *processing = [[BGProcessingTaskRequest alloc] initWithIdentifier:XSBackgroundProcessingTask];
    processing.requiresNetworkConnectivity = YES;
    processing.earliestBeginDate = earliest;
    for (BGTaskRequest *request in @[refresh, processing]) {
        NSError *error = nil;   // a request of the same identifier replaces the earlier one
        if (![BGTaskScheduler.sharedScheduler submitTaskRequest:request error:&error]) {
            NSLog(@"background sync: %@ not scheduled: %@", request.identifier, error.localizedDescription);
        }
    }
}

+ (void)run:(BGTask *)task {
    [self schedule];   // the next one, whatever happens to this one
    __block BOOL done = NO;
    __weak BGTask *weakTask = task;   // the task holds its expiration handler
    task.expirationHandler = ^{   // out of time: the git step in flight finishes on its own; the next trigger goes on
        dispatch_async(dispatch_get_main_queue(), ^{
            if (done) return;
            done = YES;
            [weakTask setTaskCompletedWithSuccess:NO];
        });
    };
    [XSSyncCenter.shared syncInBackground:^(BOOL ok) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (done) return;
            done = YES;
            [task setTaskCompletedWithSuccess:ok];
        });
    }];
}

@end
