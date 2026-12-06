// XSBackgroundSync - the library's workspaces sync while the app is not in front (BGTaskScheduler, docs/git-sync.md
// "When"): an app refresh task (short, as often as iOS allows - at most every 15 minutes is asked for) and a processing
// task that needs the network (iOS runs it when it suits the device, with more time for a large push). Both are
// registered at launch (Info.plist BGTaskSchedulerPermittedIdentifiers, UIBackgroundModes fetch and processing; no
// entitlement is needed for either) and asked for again whenever the app goes to the background with workspaces.
//
// A background run syncs only what can be synced without the user (XSSyncCenter -syncInBackground:): never while an
// open note has unsaved edits, never offline, never before a workspace's retry delay after a failure is over, never a
// workspace waiting for a sign-in or a conflict answer.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const XSBackgroundRefreshTask;
extern NSString *const XSBackgroundProcessingTask;

@interface XSBackgroundSync : NSObject
/// application:didFinishLaunchingWithOptions: - before it returns, as BGTaskScheduler requires.
+ (void)registerTasks;
/// Asks iOS for the next runs (the app went to the background).
+ (void)schedule;
@end

NS_ASSUME_NONNULL_END
