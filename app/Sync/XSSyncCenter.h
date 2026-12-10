// XSSyncCenter - when and how the library's workspaces sync (docs/git-sync.md "When"). Workspaces are the library's
// folders with a git repository (found in the library, nothing registered). Every git call runs on one serial
// background queue; the editor is never blocked.
//
// Automatic or manual (docs/git-sync.md): per workspace and device, "Automatisch synchronisieren" (off unless turned
// on). Only automatic workspaces sync on the triggers below; manual ones are only fetched at launch and in front (the
// status), and the user commits, pulls, pushes, fetches or syncs them with -perform:.
//
// When (automatic): at launch and when the app comes to the foreground; when a note is closed (its workspace); when the app goes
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

/// The manual git steps (each alone, as the Windows command line would do it).
typedef NS_ENUM(NSInteger, XSGitAction) {
    XSGitActionSync,     // commit, pull (rebase), push: what the automatic sync does
    XSGitActionCommit,   // everything, with the user's message
    XSGitActionPull,     // the server's commits in; never commits or uploads
    XSGitActionPush,     // the commits up; refused when the server moved
    XSGitActionFetch,    // the server's side for the status
};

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

/// This device syncs the workspace on its own ("Automatisch synchronisieren"; off unless turned on).
- (BOOL)autoSyncOf:(NSString *)root;
/// Turns it on (then a sync runs at once) or off (no retry stays planned); kept in the workspace's .git/config.
- (void)setAutoSync:(BOOL)on of:(NSString *)root completion:(nullable void (^)(NSError *_Nullable error))completion;
/// A manual step now (open notes saved and held as for a sync; a note a pull changed goes to its editor). Refused while
/// another step of the workspace runs. `message`: the commit's (empty: "Sync from <device> (...)").
- (void)perform:(XSGitAction)action on:(NSString *)root message:(nullable NSString *)message
     completion:(void (^)(XSSyncOutcome *_Nullable outcome, NSError *_Nullable error))completion;

/// "Jetzt synchronisieren": now, also right after a failure; the completion gets the error (nil: done).
- (void)syncNow:(NSString *)root completion:(nullable void (^)(NSError *_Nullable error))completion;
/// The automatic triggers: the automatic workspaces sync, the manual ones are fetched.
- (void)syncAll;
/// A background run (XSBackgroundSync): the workspaces found again, then those that may sync without the user - not
/// while an open note has unsaved edits, not offline, not before a workspace's retry delay is over, not one waiting for
/// a sign-in or a conflict answer. `completion` (main thread): YES when everything it ran succeeded or nothing was due.
- (void)syncInBackground:(void (^)(BOOL ok))completion;
/// Answers the conflicts of a workspace (a sync with a resolution).
- (void)resolve:(NSString *)root with:(XSResolution)resolution completion:(nullable void (^)(NSError *_Nullable error))completion;
/// Sets up a workspace (clone into an empty folder or connect a folder with notes) and stores the sign-in first.
- (void)connect:(NSURL *)folder url:(NSString *)url user:(NSString *)user token:(NSString *)token name:(NSString *)name
          email:(NSString *)email completion:(void (^)(NSError *_Nullable error))completion;
/// New credentials for a workspace's server, then a sync.
- (void)updateSignIn:(NSString *)root user:(NSString *)user token:(NSString *)token completion:(void (^)(NSError *_Nullable error))completion;

/// "Änderungen verwerfen" (docs/git-sync.md): what discarding the changes of a file or folder (or a whole workspace)
/// since the last commit - the last sync - would do; nil plan with an error, or an empty plan (nothing to discard).
- (void)planDiscard:(NSURL *)item completion:(void (^)(XSDiscardPlan *_Nullable plan, NSError *_Nullable error))completion;
/// Carries a plan the user confirmed out, on the git queue between syncs: if the workspace changed since (a sync ran),
/// nothing happens and the error says so. The current versions of overwritten files are kept as copies in the
/// trash, new files go there; then git restores the rest. `token` undoes it (XSLibrary undoTrash; NSNull when nothing
/// went to the trash, nil with an error).
- (void)discard:(XSDiscardPlan *)plan completion:(void (^)(id _Nullable token, NSError *_Nullable error))completion;
/// An open note of a workspace that a discard would change (the editor discards its own note itself).
- (nullable XSDocument *)openDocumentIn:(XSDiscardPlan *)plan;

/// A change to a file outside a note (the tasks' todo.txt, docs/tasks.md): `work` runs on the git queue, between syncs,
/// so the file is never written while git reads or rewrites it.
- (void)performBetweenSyncs:(dispatch_block_t)work;
/// A file outside a note changed (url: the file): its workspace syncs after a quiet moment, so several changes in a
/// row (tasks ticked off one after another) make one sync.
- (void)syncSoon:(NSURL *)url;

/// The editor's note: held during syncs of its workspace.
- (void)documentOpened:(XSDocument *)document;
/// The note was closed (and saved): no longer held; its workspace syncs.
- (void)documentClosed:(XSDocument *)document;

@end

NS_ASSUME_NONNULL_END
