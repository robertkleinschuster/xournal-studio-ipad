// XSSyncCenter - when and how the library's workspaces sync (docs/git-sync.md "When"). Workspaces are the library's
// folders with a git repository (found in the library, nothing registered). Every git call runs on one serial
// background queue; the editor is never blocked.
//
// When: at launch and when the app comes to the foreground; when a note is closed (its workspace); when the app goes
// to the background (a background task for the final push); "Jetzt synchronisieren". A sync that failed for want of a
// connection (or another error) is retried with a growing delay (30 s doubling up to 15 min) and at once when the
// network comes back; a sign-in failure waits for new credentials, a conflict for the user's answer.
//
// Open notes: before a sync their pending changes are saved, and saving waits while the sync runs (as the Windows
// app's SyncController::DeferSave); if the sync changed an open note, XSSyncDidPullOpenDocument lets its editor decide
// (reload, or ask when it was written in meanwhile) - otherwise the deferred save goes ahead.
#import <Foundation/Foundation.h>

#import "XSGitBridge.h"

@class XSDocument;

NS_ASSUME_NONNULL_BEGIN

/// States, errors or the syncing flag of a workspace changed (main thread).
extern NSNotificationName const XSSyncDidChange;
/// A sync changed an open note: object is its XSDocument, still held (main thread). An editor that shows it sets
/// userInfo[XSSyncHandledKey] = @YES and later calls -releaseSyncHold or -abandonChangesForSync. Unhandled (the editor
/// was closed meanwhile): the file wins when the note had nothing unsaved, else the note's version is saved over it
/// (the pulled one stays in the history, as "Meine behalten").
extern NSNotificationName const XSSyncDidPullOpenDocument;
extern NSString *const XSSyncHandledKey;

@interface XSSyncCenter : NSObject

@property (class, nonatomic, readonly) XSSyncCenter *shared;
/// The device's name in commit messages ("Sync from iPad (...)").
@property (nonatomic, readonly) NSString *machineName;
/// Workspace roots (standardized paths), sorted.
@property (nonatomic, readonly) NSArray<NSString *> *workspaces;
/// The network is there (as far as the system knows).
@property (nonatomic, readonly) BOOL online;

/// Launch: finds the workspaces, reads their states, syncs them; follows the app's life cycle and the network.
- (void)start;
/// Finds the workspaces and reads their states again (no network), e.g. after the library changed.
- (void)refresh;

- (XSSyncItemState)stateOf:(NSURL *)url;
/// The workspace root containing url (or url itself), nil when it is in none.
- (nullable NSString *)workspaceOf:(NSURL *)url;
- (nullable XSWorkspaceState *)stateOfWorkspace:(NSString *)root;
- (nullable NSError *)lastErrorOf:(NSString *)root;
- (nullable NSDate *)lastSyncOf:(NSString *)root;
- (BOOL)isSyncing:(NSString *)root;

/// "Jetzt synchronisieren": now, also right after a failure; the completion gets the error (nil: done).
- (void)syncNow:(NSString *)root completion:(nullable void (^)(NSError *_Nullable error))completion;
/// Every workspace (the automatic triggers).
- (void)syncAll;
/// Answers the conflicts of a workspace (a sync with a resolution).
- (void)resolve:(NSString *)root with:(XSResolution)resolution completion:(nullable void (^)(NSError *_Nullable error))completion;
/// Sets up a workspace (clone into an empty folder or connect a folder with notes) and stores the sign-in first.
- (void)connect:(NSURL *)folder url:(NSString *)url user:(NSString *)user token:(NSString *)token name:(NSString *)name
          email:(NSString *)email completion:(void (^)(NSError *_Nullable error))completion;
/// New credentials for a workspace's server, then a sync.
- (void)updateSignIn:(NSString *)root user:(NSString *)user token:(NSString *)token completion:(void (^)(NSError *_Nullable error))completion;

/// The editor's note: held during syncs of its workspace.
- (void)documentOpened:(XSDocument *)document;
/// The note was closed (and saved): no longer held; its workspace syncs.
- (void)documentClosed:(XSDocument *)document;

@end

NS_ASSUME_NONNULL_END
