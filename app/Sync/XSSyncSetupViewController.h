// XSSyncSetupViewController - sets a workspace up (docs/git-sync.md "Setting up"): "Aus Git klonen…" clones a remote
// into a new folder in the folder shown; "Mit Git verbinden…" connects a folder with notes to an empty remote. Asks for
// the remote's address, the sign-in (user name and personal access token, stored in the Keychain) and who the commits
// are by (name, e-mail - remembered for the next workspace). The work runs on the sync queue; the form shows progress
// and plain German errors and stays open until it worked.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XSSyncSetupMode) { XSSyncSetupClone, XSSyncSetupConnect };

@interface XSSyncSetupViewController : UIViewController
/// Clone: `folder` is where the new folder goes. Connect: `folder` is the folder to connect. `done` gets the
/// workspace's folder (main thread) once it worked.
+ (UIViewController *)sheetWithMode:(XSSyncSetupMode)mode folder:(NSURL *)folder done:(void (^)(NSURL *workspace))done;
@end

NS_ASSUME_NONNULL_END
