// XSGitBridge - the core's git sync (core/git) for Objective-C: synchronous calls, made on the sync queue
// (XSSyncCenter), never on the main thread. Paths are standardized file paths (NSURL.URLByStandardizingPath.path), the
// same form everywhere in the app, so the core's results compare equal to the library's URLs.
//
// Errors are NSError in XSSyncErrorDomain with the failure as code and a plain German localizedDescription; the core's
// technical message is in NSDebugDescriptionErrorKey (and in the log).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XSSyncItemState) {
    XSSyncItemNone,       // not in a workspace
    XSSyncItemSynced,     // synchronisiert
    XSSyncItemPending,    // ausstehend
    XSSyncItemConflict,   // Konflikt
};

typedef NS_ENUM(NSInteger, XSSyncFailure) {
    XSSyncFailureOther,
    XSSyncFailureOffline,   // no connection to the server: retried later
    XSSyncFailureSignIn,    // no or refused credentials: waits for new ones
    XSSyncFailureConflict,  // a conflict (XSConflictPathsKey): waits for the user's answer
};

/// The Windows app's answers to a document changed on two devices (core/git Conflicts.h).
typedef NS_ENUM(NSInteger, XSResolution) {
    XSResolutionTakeServer,  // "Version vom anderen Gerät übernehmen" (mine stays in the history)
    XSResolutionKeepBoth,    // "Beide behalten" (mine as a copy next to it)
    XSResolutionKeepMine,    // "Meine behalten" (the other stays in the history)
};

extern NSErrorDomain const XSSyncErrorDomain;
/// NSArray<NSString *> of the conflicting files (full paths) in a conflict error.
extern NSString *const XSConflictPathsKey;

/// A workspace's state as read from its repository (no network; the server's side as of the last fetch).
@interface XSWorkspaceState : NSObject
@property (nonatomic, readonly) NSString *root;
@property (nonatomic, readonly) BOOL hasUpstream;
@property (nonatomic, readonly) NSUInteger changedFiles, ahead, behind;
/// Full paths of the files a sync would conflict on.
@property (nonatomic, readonly) NSArray<NSString *> *conflicts;
/// The Windows app's sync button texts: "3  ↑1  ↓2" and the same in words.
@property (nonatomic, readonly) NSString *countsText, *details;
- (XSSyncItemState)stateOf:(NSString *)path;
@end

@interface XSSyncOutcome : NSObject
@property (nonatomic, readonly) NSArray<NSString *> *pulledFiles;   // full paths
@property (nonatomic, readonly) BOOL committed, pushed;
@end

/// What "Änderungen verwerfen" would do for a file or folder (core GitSync::PlanDiscard; full paths).
@interface XSDiscardPlan : NSObject
@property (nonatomic, readonly) NSString *root, *item;
/// Back to the last commit (the last sync): modified files get its content, deleted ones come back.
@property (nonatomic, readonly) NSArray<NSString *> *restore;
/// Of those, the files on disk now (their current versions are kept as copies in the trash).
@property (nonatomic, readonly) NSArray<NSString *> *overwritten;
/// New since the last commit: into the trash.
@property (nonatomic, readonly) NSArray<NSString *> *remove;
/// Only in git's index: taken out of it.
@property (nonatomic, readonly) NSArray<NSString *> *unstage;
@property (nonatomic, readonly) BOOL empty;
- (BOOL)isEqualToPlan:(XSDiscardPlan *)other;
@end

@interface XSGitBridge : NSObject

/// Folders with a repository below root (root included), not looking into hidden folders or repositories.
+ (NSArray<NSString *> *)workspacesIn:(NSString *)root;
+ (nullable XSWorkspaceState *)stateOf:(NSString *)root remoteKnown:(BOOL)remoteKnown error:(NSError **)error;

/// Commit all, fetch, rebase or fast-forward, push (GitSync::Sync) with the Keychain's sign-in.
+ (nullable XSSyncOutcome *)sync:(NSString *)root machine:(NSString *)machine error:(NSError **)error;
/// Manual git (docs/git-sync.md "Manual"): commit only, with the user's message (empty: the sync's); no network.
+ (nullable XSSyncOutcome *)commit:(NSString *)root message:(NSString *)message machine:(NSString *)machine error:(NSError **)error;
/// Pull only (GitSync::Pull): fast-forward or rebase of own commits; never commits, never uploads.
+ (nullable XSSyncOutcome *)pull:(NSString *)root error:(NSError **)error;
/// Push only (GitSync::Push): refused when the server has commits this device does not; never commits or rebases.
+ (nullable XSSyncOutcome *)push:(NSString *)root error:(NSError **)error;
/// Fetch only: the server's side for the status ("↓2"); nothing local changes.
+ (nullable XSSyncOutcome *)fetch:(NSString *)root error:(NSError **)error;
/// This device syncs the workspace on its own (Workspace::GetAutoSync; off unless turned on).
+ (BOOL)autoSyncOf:(NSString *)root;
+ (BOOL)setAutoSync:(BOOL)on of:(NSString *)root error:(NSError **)error;
/// A sync that answers each conflict with `resolution` (Conflicts::Resolve).
/// `pushing` NO (a workspace synced by hand): a pull that answers them so - nothing committed or pushed
/// (Conflicts::ResolveByPulling).
+ (nullable XSSyncOutcome *)resolve:(NSString *)root with:(XSResolution)resolution pushing:(BOOL)pushing
                            machine:(NSString *)machine error:(NSError **)error;

/// Workspace::Connect: clones into an empty folder or connects a folder with notes to an empty remote.
+ (BOOL)connect:(NSString *)folder url:(NSString *)url name:(NSString *)name email:(NSString *)email
        machine:(NSString *)machine error:(NSError **)error;

/// The sign-in for the URL's host in the Keychain (empty token: nothing stored).
+ (BOOL)storeSignInFor:(NSString *)url user:(NSString *)user token:(NSString *)token error:(NSError **)error;
/// The user name stored for the URL's host (nil: none).
+ (nullable NSString *)signInUserFor:(NSString *)url;

/// GitSync::PlanDiscard for `item` (a file or folder in the workspace, or its root).
+ (nullable XSDiscardPlan *)planDiscard:(NSString *)item in:(NSString *)root error:(NSError **)error;
/// GitSync::Discard: the git part of a plan (the files to trash and copy are the caller's, done before).
+ (BOOL)discard:(XSDiscardPlan *)plan error:(NSError **)error;

+ (nullable NSString *)remoteURLOf:(NSString *)root;
/// user.name and user.email of the workspace: @[name, email], nil when unset.
+ (nullable NSArray<NSString *> *)identityOf:(NSString *)root;

@end

NS_ASSUME_NONNULL_END
