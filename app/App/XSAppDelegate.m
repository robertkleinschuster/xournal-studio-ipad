#import "XSTaskReminders.h"
#import "XSAppDelegate.h"

#import "XSBackgroundSync.h"
#import "XSDiagnostics.h"
#import "XSExporter.h"
#import "XSSyncCenter.h"
#import "XSUpdateCheck.h"
#import "XSPortalFeedback.h"

@implementation XSAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [XSDiagnostics start];   // first: everything after it logs to the device's error log
    [XSUpdateCheck start];   // optional: without the portal nothing happens
    [XSPortalFeedback start];
    [XSBackgroundSync registerTasks];   // before launching ends, as BGTaskScheduler requires
    [XSSyncCenter.shared start];   // the library's git workspaces: sync now and on the app's life cycle
    [XSExporter removeOldExports];   // what earlier shares left in Caches/Export
    [XSTaskReminders.shared start];   // due tasks as notifications (when switched on); before launching ends: a tap
                                      // that launched the app reaches the delegate
    return YES;
}

- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)session
                              options:(UISceneConnectionOptions *)options {
    return [[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:session.role];
}

@end
