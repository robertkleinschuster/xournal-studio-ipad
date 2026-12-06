// XSDiscardFlow - "Änderungen verwerfen" for the user, as the Windows app's explorer asks it (ExplorerCommands::Discard):
// what would happen is listed (files that get the state of the last sync back, new files that go to the trash), the
// user confirms, then XSSyncCenter carries it out. The current versions are kept in the app's trash, so "Widerrufen"
// brings them back. A note open in the editor is discarded by its editor (XSEditorViewController+Sync), which reloads it.
#import <UIKit/UIKit.h>

#import "XSGitBridge.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSDiscardFlow : NSObject

/// The question for a plan: the files by name (at most eight per list), the trash, and - `unsaved` - that the note open
/// in the editor goes back too. `confirmed` runs on "Verwerfen", `cancelled` on "Abbrechen".
+ (UIAlertController *)questionFor:(XSDiscardPlan *)plan name:(NSString *)name openNote:(BOOL)openNote
                         confirmed:(void (^)(void))confirmed cancelled:(nullable void (^)(void))cancelled;

/// The whole flow for a file or folder of the library (or a workspace's root): plan, nothing to do ("… hat keine
/// Änderungen seit der letzten Synchronisierung."), ask, discard, a toast with "Widerrufen".
+ (void)discard:(NSURL *)item name:(NSString *)name from:(UIViewController *)controller;

@end

NS_ASSUME_NONNULL_END
