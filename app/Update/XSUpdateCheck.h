// XSUpdateCheck - asks the development portal (its URL is Info.plist's DevPortalURL, set at build time) whether a
// newer build is published: GET <portal>api/apps/<bundle id>?installed=<its build> (the portal's docs/api.md; installed
// tells the portal which build this device runs). Purely optional: without the
// key, without a network, with the portal unreachable or answering anything but a different build, nothing happens -
// no message, no delay (it runs in the background, at most every 30 minutes, when the app comes to the front).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSUpdate : NSObject
@property (nonatomic, readonly) NSString *version, *build;
@property (nonatomic, readonly, nullable) NSString *notes;
@property (nonatomic, readonly) NSURL *install;   // <page>/install: Safari follows its redirect to iOS's installer
/// Opens the install page in Safari whatever the default browser: x-safari-https://<host><path> (iOS 17+; Firefox or
/// Chrome would open the https page and not hand the redirect to iOS's installer), else the https page itself.
- (void)openInstall;
/// x-safari-https://<host>[:port]<path> for an https URL without user, query or fragment; nil otherwise.
+ (nullable NSURL *)safariURLFor:(nullable NSURL *)https;
@end

/// Posted on the main thread with the update as the object.
extern NSNotificationName const XSUpdateAvailable;

@interface XSUpdateCheck : NSObject
+ (void)start;
@property (class, nonatomic, readonly, nullable) XSUpdate *available;
/// Compares CFBundleVersion strings as dot-separated numbers: <0, 0, >0.
+ (NSComparisonResult)compareBuild:(NSString *)a with:(NSString *)b;
@end

NS_ASSUME_NONNULL_END
