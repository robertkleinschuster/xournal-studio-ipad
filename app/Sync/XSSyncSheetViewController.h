// XSSyncSheetViewController - one workspace's synchronization (docs/git-sync.md "In the library"): its state in words
// (the Windows app's sync button texts), the last error in plain German, the server, and what can be done -
// "Jetzt synchronisieren", resolving a conflict with the Windows app's three answers, a new sign-in.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSSyncSheetViewController : UITableViewController
+ (UIViewController *)sheetFor:(NSString *)root;
/// The conflict question for a workspace (an action sheet from `source`): "Beide behalten", "Meine behalten",
/// "Version vom anderen Gerät übernehmen"; the answer is a sync (XSSyncCenter resolve), its outcome shown in `host`.
+ (void)askResolutionFor:(NSString *)root from:(UIViewController *)host source:(nullable id)source;
/// "Anmeldung ändern": user name and token for the workspace's server, then a sync.
+ (void)askSignInFor:(NSString *)root from:(UIViewController *)host;
@end

NS_ASSUME_NONNULL_END
