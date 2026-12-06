#import "XSAppDelegate.h"

#import "XSBackgroundSync.h"
#import "XSExporter.h"
#import "XSSyncCenter.h"
#import "XSUpdateCheck.h"

@implementation XSAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [XSUpdateCheck start];   // optional: without the portal nothing happens
    [XSBackgroundSync registerTasks];   // before launching ends, as BGTaskScheduler requires
    [XSSyncCenter.shared start];   // the library's git workspaces: sync now and on the app's life cycle
    [XSExporter removeOldExports];   // what earlier shares left in Caches/Export
    return YES;
}

- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)session
                              options:(UISceneConnectionOptions *)options {
    return [[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:session.role];
}

@end
