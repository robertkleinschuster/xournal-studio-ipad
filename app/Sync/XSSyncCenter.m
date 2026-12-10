#import "XSSyncCenter.h"

#import "XSDiagnostics.h"

#import "XSBackgroundSync.h"
#import "XSDocument.h"
#import "XSLibrary.h"

#import <Network/Network.h>
#import <UIKit/UIKit.h>

NSNotificationName const XSSyncDidChange = @"XSSyncDidChange";
NSNotificationName const XSSyncDidPullOpenDocument = @"XSSyncDidPullOpenDocument";
NSString *const XSSyncHandledKey = @"XSSyncHandled";

static const NSTimeInterval kFirstRetry = 30, kLongestRetry = 15 * 60;
static const NSTimeInterval kQuietBeforeSync = 5;   // syncSoon: after the last change

typedef XSSyncOutcome *_Nullable (^XSSyncWork)(NSError **error);

static NSString *PathOf(NSURL *url) { return url.URLByStandardizingPath.path; }

static BOOL IsAtOrBelow(NSString *path, NSString *folder) {
    return [path isEqualToString:folder] || [path hasPrefix:[folder stringByAppendingString:@"/"]];
}

@implementation XSSyncCenter {
    dispatch_queue_t _queue;                                  // every git call, one at a time
    NSDictionary<NSString *, XSWorkspaceState *> *_states;
    NSMutableDictionary<NSString *, NSError *> *_errors;
    NSMutableDictionary<NSString *, NSDate *> *_lastSync;
    NSMutableDictionary<NSString *, NSNumber *> *_failures;   // failures in a row (the retry delay)
    NSMutableDictionary<NSString *, NSDate *> *_nextRetry;    // not before then after a failure (background runs too)
    NSMutableDictionary<NSString *, NSNumber *> *_retryGeneration;
    NSMutableDictionary<NSString *, NSNumber *> *_soonGeneration;   // syncSoon: only the last change's timer syncs
    NSMutableDictionary<NSString *, NSMutableArray *> *_waiting;   // completions of the running sync of a workspace
    NSMutableDictionary<NSString *, NSMutableArray *> *_queued;    // completions of the run after it
    NSMutableSet<NSString *> *_syncing, *_again;
    NSSet<NSString *> *_auto;                                 // workspaces this device syncs on its own
    NSHashTable<XSDocument *> *_documents;
    nw_path_monitor_t _monitor;
    BOOL _started, _refreshing, _refreshAgain;
}

+ (XSSyncCenter *)shared {
    static XSSyncCenter *center;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ center = [XSSyncCenter new]; });
    return center;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("xournal.git", DISPATCH_QUEUE_SERIAL);
        _workspaces = @[];
        _states = @{};
        _errors = [NSMutableDictionary new];
        _lastSync = [NSMutableDictionary new];
        _failures = [NSMutableDictionary new];
        _nextRetry = [NSMutableDictionary new];
        _retryGeneration = [NSMutableDictionary new];
        _soonGeneration = [NSMutableDictionary new];
        _waiting = [NSMutableDictionary new];
        _queued = [NSMutableDictionary new];
        _syncing = [NSMutableSet new];
        _again = [NSMutableSet new];
        _auto = [NSSet set];
        _documents = [NSHashTable weakObjectsHashTable];
        _online = YES;
        _machineName = UIDevice.currentDevice.name.length ? UIDevice.currentDevice.name : UIDevice.currentDevice.model;
    }
    return self;
}

#pragma mark - Life cycle

- (void)start {
    if (_started) return;
    _started = YES;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(foreground) name:UIApplicationWillEnterForegroundNotification object:nil];
    [nc addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(refresh) name:XSLibraryDidChange object:nil];
    _monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(_monitor, dispatch_get_main_queue());
    __weak XSSyncCenter *weakSelf = self;
    nw_path_monitor_set_update_handler(_monitor, ^(nw_path_t path) {
        [weakSelf networkChanged:nw_path_get_status(path) == nw_path_status_satisfied];
    });
    nw_path_monitor_start(_monitor);
    // launched in the background for a background task: that task syncs (with its rules), not the launch
    BOOL background = UIApplication.sharedApplication.applicationState == UIApplicationStateBackground;
    [self discoverThen:^{ if (!background) [weakSelf syncAll]; }];
}

- (void)foreground { [self syncAll]; }

// The automatic triggers sync only the workspaces with "Automatisch synchronisieren"; the others are only fetched (the
// status shows what the server has), never committed.
- (BOOL)autoSyncOf:(NSString *)root { return [_auto containsObject:root]; }

- (void)setAutoSync:(BOOL)on of:(NSString *)root completion:(void (^)(NSError *))completion {
    dispatch_async(_queue, ^{
        NSError *error = nil;
        BOOL ok = [XSGitBridge setAutoSync:on of:root error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                NSMutableSet *now = [self->_auto mutableCopy];
                if (on) [now addObject:root]; else [now removeObject:root];
                self->_auto = now;
                if (!on) { [self->_failures removeObjectForKey:root]; [self->_nextRetry removeObjectForKey:root]; }
                self->_retryGeneration[root] = @(self->_retryGeneration[root].integerValue + 1);   // no planned retry
                [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidChange object:self];
            }
            if (completion) completion(ok ? nil : error);
            if (ok && on) [self run:root manual:NO work:nil completion:nil];
        });
    });
}

- (void)background {
    [XSBackgroundSync schedule];
    // The final push: the system gives the app time to finish; whatever is not done waits for the next trigger.
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    task = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"git sync" expirationHandler:^{
        [UIApplication.sharedApplication endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    }];
    dispatch_group_t all = dispatch_group_create();
    for (NSString *root in _workspaces) {
        if (![_auto containsObject:root]) continue;   // manual: nothing leaves the device without the user
        dispatch_group_enter(all);
        [self run:root manual:NO work:nil completion:^(NSError *e) { dispatch_group_leave(all); }];
    }
    dispatch_group_notify(all, dispatch_get_main_queue(), ^{
        if (task != UIBackgroundTaskInvalid) [UIApplication.sharedApplication endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    });
}

- (void)networkChanged:(BOOL)online {
    BOOL back = online && !_online;
    _online = online;
    [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidChange object:self];
    if (!back) return;
    for (NSString *root in _workspaces) {   // retry at once what waited for the connection
        if (![_auto containsObject:root]) continue;
        NSError *e = _errors[root];
        if (e.code == XSSyncFailureOffline || e.code == XSSyncFailureOther) [self run:root manual:NO work:nil completion:nil];
    }
}

#pragma mark - Reading

- (void)refresh { [self discoverThen:nil]; }

// Finds the workspaces and reads every state on the git queue (after any sync before it).
- (void)discoverThen:(nullable dispatch_block_t)then {
    if (_refreshing) { _refreshAgain = YES; if (then) dispatch_async(_queue, ^{ dispatch_async(dispatch_get_main_queue(), then); }); return; }
    _refreshing = YES;
    NSMutableArray<NSString *> *places = [NSMutableArray array];   // the library and the opened folders
    for (NSURL *r in XSLibrary.shared.roots) [places addObject:PathOf(r)];
    NSDictionary *errors = [_errors copy];
    dispatch_async(_queue, ^{
        NSMutableArray<NSString *> *roots = [NSMutableArray array];
        for (NSString *place in places) [roots addObjectsFromArray:[XSGitBridge workspacesIn:place]];
        NSMutableDictionary *states = [NSMutableDictionary new];
        NSMutableSet *autoSync = [NSMutableSet new];
        for (NSString *root in roots) {
            if ([XSGitBridge autoSyncOf:root]) [autoSync addObject:root];
            NSError *error = nil;
            NSInteger code = [errors[root] code];
            BOOL remoteKnown = !errors[root] || (code != XSSyncFailureOffline && code != XSSyncFailureOther);
            XSWorkspaceState *s = [XSGitBridge stateOf:root remoteKnown:remoteKnown error:&error];
            if (s) states[root] = s; else NSLog(@"sync: state of %@: %@", root.lastPathComponent, error.userInfo[NSDebugDescriptionErrorKey]);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_workspaces = roots;
            self->_states = states;
            self->_auto = autoSync;
            self->_refreshing = NO;
            [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidChange object:self];
            if (then) then();
            if (self->_refreshAgain) { self->_refreshAgain = NO; [self refresh]; }
        });
    });
}

- (NSString *)workspaceOf:(NSURL *)url {
    NSString *path = PathOf(url);
    for (NSString *root in _workspaces) if (IsAtOrBelow(path, root)) return root;
    return nil;
}

- (XSSyncItemState)stateOf:(NSURL *)url {
    NSString *root = [self workspaceOf:url];
    XSWorkspaceState *s = root ? _states[root] : nil;
    return s ? [s stateOf:PathOf(url)] : XSSyncItemNone;
}

- (XSWorkspaceState *)stateOfWorkspace:(NSString *)root { return _states[root]; }
- (NSError *)lastErrorOf:(NSString *)root { return _errors[root]; }
- (NSDate *)lastSyncOf:(NSString *)root { return _lastSync[root]; }
- (BOOL)isSyncing:(NSString *)root { return [_syncing containsObject:root]; }

#pragma mark - Syncing

- (void)syncAll {
    for (NSString *root in _workspaces) {
        if (_errors[root].code == XSSyncFailureSignIn) continue;   // waits for new credentials
        if ([_auto containsObject:root]) [self run:root manual:NO work:nil completion:nil];
        else [self fetchQuietly:root];
    }
}

// A manual workspace at launch and in front: the server's side for the status, nothing else; a failure (offline) is
// not an error to show - the user did not ask for anything.
- (void)fetchQuietly:(NSString *)root {
    if (!_online || [_syncing containsObject:root]) return;
    NSError *last = _errors[root];
    dispatch_async(_queue, ^{
        NSError *error = nil;
        BOOL fetched = [XSGitBridge fetch:root error:&error] != nil;
        if (!fetched) NSLog(@"sync: fetch %@: %@", root.lastPathComponent, error.userInfo[NSDebugDescriptionErrorKey]);
        BOOL remoteKnown = fetched || !last;
        XSWorkspaceState *state = [XSGitBridge stateOf:root remoteKnown:remoteKnown error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!state) return;
            NSMutableDictionary *states = [self->_states mutableCopy];
            states[root] = state;
            self->_states = states;
            [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidChange object:self];
        });
    });
}

- (void)perform:(XSGitAction)action on:(NSString *)root message:(NSString *)message
     completion:(void (^)(XSSyncOutcome *, NSError *))completion {
    if ([_syncing containsObject:root]) {   // one step at a time: a manual step is never queued behind another
        completion(nil, [NSError errorWithDomain:XSSyncErrorDomain code:XSSyncFailureOther userInfo:@{
            NSLocalizedDescriptionKey: @"Gerade läuft eine Git-Aktion für diesen Ordner. Bitte gleich noch einmal versuchen."}]);
        return;
    }
    NSString *machine = _machineName, *text = message ?: @"";
    __block XSSyncOutcome *result = nil;
    XSSyncWork work = ^XSSyncOutcome *(NSError **error) {
        switch (action) {
        case XSGitActionSync: result = [XSGitBridge sync:root machine:machine error:error]; break;
        case XSGitActionCommit: result = [XSGitBridge commit:root message:text machine:machine error:error]; break;
        case XSGitActionPull: result = [XSGitBridge pull:root error:error]; break;
        case XSGitActionPush: result = [XSGitBridge push:root error:error]; break;
        case XSGitActionFetch: result = [XSGitBridge fetch:root error:error]; break;
        }
        return result;
    };
    BOOL holding = action != XSGitActionFetch && action != XSGitActionPush;   // neither touches the notes
    [self run:root manual:YES holding:holding work:work completion:^(NSError *error) { completion(error ? nil : result, error); }];
}

- (void)syncInBackground:(void (^)(BOOL))completion {
    __weak XSSyncCenter *weakSelf = self;
    [self discoverThen:^{
        XSSyncCenter *s = weakSelf;
        if (!s || !s->_online) { completion(s != nil); return; }   // offline: the network's return in front syncs
        for (XSDocument *d in s->_documents) {
            if (d.hasUnsavedChanges) { completion(YES); return; }   // the editor's edits first: never in between
        }
        NSDate *now = [NSDate date];
        __block BOOL ok = YES;
        dispatch_group_t all = dispatch_group_create();
        for (NSString *root in s->_workspaces) {
            if (![s->_auto containsObject:root]) continue;   // manual: only the user syncs it
            NSInteger code = s->_errors[root] ? s->_errors[root].code : -1;
            if (code == XSSyncFailureSignIn || code == XSSyncFailureConflict) continue;   // waits for the user
            NSDate *retry = s->_nextRetry[root];
            if (retry && [retry compare:now] == NSOrderedDescending) continue;           // the backoff is not over
            dispatch_group_enter(all);
            void (^done)(NSError *) = ^(NSError *e) { if (e) ok = NO; dispatch_group_leave(all); };
            if ([s->_syncing containsObject:root]) [s->_waiting[root] addObject:[done copy]];   // joins the running one
            else [s run:root manual:NO work:nil completion:done];
        }
        dispatch_group_notify(all, dispatch_get_main_queue(), ^{ completion(ok); });
    }];
}

- (void)syncNow:(NSString *)root completion:(void (^)(NSError *))completion {
    [self run:root manual:YES work:nil completion:completion];
}

- (void)resolve:(NSString *)root with:(XSResolution)resolution completion:(void (^)(NSError *))completion {
    if ([_syncing containsObject:root]) {   // the answer belongs to the state the user saw: not queued behind a sync
        if (completion) completion([NSError errorWithDomain:XSSyncErrorDomain code:XSSyncFailureOther userInfo:@{
            NSLocalizedDescriptionKey: @"Die Synchronisierung läuft gerade. Bitte gleich noch einmal versuchen."}]);
        return;
    }
    NSString *machine = _machineName;
    BOOL pushing = [_auto containsObject:root];   // by hand: resolving pulls only, nothing is committed or uploaded
    [self run:root manual:YES work:^XSSyncOutcome *(NSError **error) {
        return [XSGitBridge resolve:root with:resolution pushing:pushing machine:machine error:error];
    } completion:completion];
}

- (void)connect:(NSURL *)folder url:(NSString *)url user:(NSString *)user token:(NSString *)token name:(NSString *)name
          email:(NSString *)email completion:(void (^)(NSError *))completion {
    NSString *path = PathOf(folder), *machine = _machineName;
    dispatch_async(_queue, ^{
        NSError *error = nil;
        BOOL ok = [XSGitBridge storeSignInFor:url user:user token:token error:&error]
               && [XSGitBridge connect:path url:url name:name email:email machine:machine error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) self->_lastSync[path] = [NSDate date];
            [self discoverThen:^{
                [NSNotificationCenter.defaultCenter postNotificationName:XSLibraryDidChange object:nil];
                completion(ok ? nil : error);
            }];
        });
    });
}

- (void)updateSignIn:(NSString *)root user:(NSString *)user token:(NSString *)token completion:(void (^)(NSError *))completion {
    dispatch_async(_queue, ^{
        NSError *error = nil;
        NSString *url = [XSGitBridge remoteURLOf:root];
        BOOL ok = url && [XSGitBridge storeSignInFor:url user:user token:token error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) { completion(error); return; }
            [self->_errors removeObjectForKey:root];
            [self syncNow:root completion:completion];
        });
    });
}

#pragma mark - Discarding

static NSError *DiscardError(NSString *text, NSError *_Nullable cause) {
    NSMutableDictionary *info = [@{NSLocalizedDescriptionKey: text} mutableCopy];
    if (cause) info[NSUnderlyingErrorKey] = cause;
    if (cause.userInfo[NSDebugDescriptionErrorKey]) info[NSDebugDescriptionErrorKey] = cause.userInfo[NSDebugDescriptionErrorKey];
    return [NSError errorWithDomain:XSSyncErrorDomain code:XSSyncFailureOther userInfo:info];
}

- (void)planDiscard:(NSURL *)item completion:(void (^)(XSDiscardPlan *, NSError *))completion {
    NSString *root = [self workspaceOf:item], *path = PathOf(item);
    if (!root) { completion(nil, DiscardError(@"Nicht in einem synchronisierten Ordner.", nil)); return; }
    dispatch_async(_queue, ^{
        NSError *error = nil;
        XSDiscardPlan *plan = [XSGitBridge planDiscard:path in:root error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(plan, plan ? nil : DiscardError(@"Die Änderungen konnten nicht ermittelt werden.", error));
        });
    });
}

- (XSDocument *)openDocumentIn:(XSDiscardPlan *)plan {
    NSMutableSet *paths = [NSMutableSet setWithArray:plan.restore];
    [paths addObjectsFromArray:plan.remove];
    for (XSDocument *d in _documents) if ([paths containsObject:PathOf(d.url)]) return d;
    return nil;
}

- (void)discard:(XSDiscardPlan *)plan completion:(void (^)(id, NSError *))completion {
    NSString *root = plan.root;
    NSError *last = _errors[root];
    BOOL remoteKnown = !last || (last.code != XSSyncFailureOffline && last.code != XSSyncFailureOther);
    dispatch_async(_queue, ^{   // one block on the git queue: no sync runs in between
        NSError *error = nil;
        id token = nil;
        XSDiscardPlan *now = [XSGitBridge planDiscard:plan.item in:root error:&error];
        if (!now || ![now isEqualToPlan:plan]) {
            error = DiscardError(@"Der Ordner hat sich inzwischen geändert (synchronisiert). Bitte noch einmal versuchen.", error);
        } else {
            NSMutableArray *copies = [NSMutableArray new], *files = [NSMutableArray new];
            for (NSString *p in plan.overwritten) [copies addObject:[NSURL fileURLWithPath:p]];
            for (NSString *p in plan.remove) [files addObject:[NSURL fileURLWithPath:p]];
            NSError *trashError = nil;
            token = copies.count || files.count ? [XSLibrary.shared keepCopiesOf:copies andTrash:files error:&trashError] : nil;
            if ((copies.count || files.count) && !token) {
                error = DiscardError(@"Die bisherigen Fassungen konnten nicht in den Papierkorb gelegt werden; nichts wurde verworfen.", trashError);
            } else if (![XSGitBridge discard:plan error:&error]) {
                if (token) [XSLibrary.shared undoTrash:token];   // nothing lost: the files are as they were
                token = nil;
                error = DiscardError(@"Die Änderungen konnten nicht verworfen werden.", error);
            }
        }
        NSError *stateError = nil;
        XSWorkspaceState *state = [XSGitBridge stateOf:root remoteKnown:remoteKnown error:&stateError];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (state) {
                NSMutableDictionary *states = [self->_states mutableCopy];
                states[root] = state;
                self->_states = states;
            }
            [NSNotificationCenter.defaultCenter postNotificationName:XSLibraryDidChange object:nil];
            [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidChange object:self];
            if (error) XSLogError([NSString stringWithFormat:@"discard %@: %@ (%@)", root.lastPathComponent, error.localizedDescription,
                                   error.userInfo[NSDebugDescriptionErrorKey]]);
            completion(error ? nil : (token ?: [NSNull null]), error);
        });
    });
}

- (void)performBetweenSyncs:(dispatch_block_t)work { dispatch_async(_queue, work); }

- (void)syncSoon:(NSURL *)url {
    NSString *root = [self workspaceOf:url];
    if (!root || ![_auto containsObject:root]) return;
    NSNumber *generation = @(_soonGeneration[root].integerValue + 1);
    _soonGeneration[root] = generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kQuietBeforeSync * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (![self->_soonGeneration[root] isEqual:generation]) return;   // a later change waits on its own
        if (![self->_auto containsObject:root]) return;                   // switched to by hand meanwhile
        [self run:root manual:NO work:nil completion:nil];
    });
}

- (void)documentOpened:(XSDocument *)document { [_documents addObject:document]; }

- (void)documentClosed:(XSDocument *)document {
    [_documents removeObject:document];
    NSString *root = [self workspaceOf:document.url];
    if (root && [_auto containsObject:root]) [self run:root manual:NO work:nil completion:nil];
    else if (root) [self refresh];   // the badges show the note as changed
}

// One sync of a workspace: open notes saved and held, the git work on the queue, then the outcome on the main thread.
// A sync asked for while one runs is joined to a second run right after it.
// No work: the automatic sync - in a workspace synced by hand only a fetch (whatever asked for it: a retry or a 5 s
// timer planned before auto-sync was switched off, a run joined behind another, a changed sign-in), so nothing is
// ever committed or uploaded there without the user. `holding`: open notes are saved and held while it runs (every
// step that reads or writes the working tree; fetch and push do neither).
- (void)run:(NSString *)root manual:(BOOL)manual work:(nullable XSSyncWork)work completion:(nullable void (^)(NSError *))completion {
    [self run:root manual:manual holding:YES work:work completion:completion];
}

- (void)run:(NSString *)root manual:(BOOL)manual holding:(BOOL)holding work:(nullable XSSyncWork)work
 completion:(nullable void (^)(NSError *))completion {
    if (!work && ![_auto containsObject:root]) {
        work = ^XSSyncOutcome *(NSError **error) { return [XSGitBridge fetch:root error:error]; };
        holding = NO;
    }
    if (!work) {
        NSString *machine = _machineName;
        work = ^XSSyncOutcome *(NSError **error) { return [XSGitBridge sync:root machine:machine error:error]; };
    }
    BOOL running = [_syncing containsObject:root];
    NSMutableDictionary *list = running ? _queued : _waiting;
    NSMutableArray *completions = list[root] ?: (list[root] = [NSMutableArray new]);
    if (completion) [completions addObject:[completion copy]];
    if (running) { [_again addObject:root]; return; }
    [_syncing addObject:root];
    _retryGeneration[root] = @(_retryGeneration[root].integerValue + 1);   // a running sync replaces a planned retry
    [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidChange object:self];

    NSMutableArray<XSDocument *> *held = [NSMutableArray new];
    if (holding) for (XSDocument *d in _documents) if (IsAtOrBelow(PathOf(d.url), root)) [held addObject:d];
    dispatch_group_t saved = dispatch_group_create();
    for (XSDocument *d in held) { dispatch_group_enter(saved); [d holdForSync:^{ dispatch_group_leave(saved); }]; }
    dispatch_group_notify(saved, _queue, ^{
        NSError *error = nil;
        XSSyncOutcome *outcome = work(&error);
        NSInteger code = error ? error.code : -1;
        BOOL remoteKnown = !error || (code != XSSyncFailureOffline && code != XSSyncFailureOther);
        NSError *stateError = nil;
        XSWorkspaceState *state = [XSGitBridge stateOf:root remoteKnown:remoteKnown error:&stateError];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finish:root outcome:outcome error:error state:state held:held manual:manual];
        });
    });
}

- (void)finish:(NSString *)root outcome:(XSSyncOutcome *)outcome error:(NSError *)error state:(XSWorkspaceState *)state
          held:(NSArray<XSDocument *> *)held manual:(BOOL)manual {
    [_syncing removeObject:root];
    if (state) {
        NSMutableDictionary *states = [_states mutableCopy];
        states[root] = state;
        _states = states;
    }
    if (error) {
        _errors[root] = error;
        XSLogError([NSString stringWithFormat:@"sync %@: %@ (%@)", root.lastPathComponent, error.localizedDescription,
                    error.userInfo[NSDebugDescriptionErrorKey]]);
    } else {
        [_errors removeObjectForKey:root];
        _lastSync[root] = [NSDate date];
    }
    [self planRetry:root error:error];

    // Open notes: the ones the pull changed go to their editors; the others save what waited.
    NSSet<NSString *> *pulled = [NSSet setWithArray:outcome.pulledFiles ?: @[]];
    for (XSDocument *d in held) {
        if ([pulled containsObject:PathOf(d.url)]) {
            NSMutableDictionary *info = [NSMutableDictionary new];
            [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidPullOpenDocument object:d userInfo:info];
            if ([info[XSSyncHandledKey] boolValue]) continue;
            if (d.hasUnsavedChanges) [d releaseSyncHold]; else [d abandonChangesForSync];
        } else {
            [d releaseSyncHold];
        }
    }
    if (pulled.count) [NSNotificationCenter.defaultCenter postNotificationName:XSLibraryDidChange object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:XSSyncDidChange object:self];

    NSArray *waiting = _waiting[root];
    [_waiting removeObjectForKey:root];
    for (void (^c)(NSError *) in waiting) c(error);
    if ([_again containsObject:root]) {
        [_again removeObject:root];
        NSArray *queued = _queued[root];
        [_queued removeObjectForKey:root];
        [self run:root manual:manual work:nil completion:nil];
        [_waiting[root] addObjectsFromArray:queued ?: @[]];
    }
}

// Offline and other errors: again after 30 s, 1, 2, 4 ... min, at most every 15 min (and at once when the network
// comes back). Sign-in failures wait for new credentials, conflicts for the user's answer.
- (void)planRetry:(NSString *)root error:(NSError *)error {
    if (!error || error.code == XSSyncFailureSignIn || error.code == XSSyncFailureConflict || ![_auto containsObject:root]) {
        [_failures removeObjectForKey:root];
        [_nextRetry removeObjectForKey:root];
        return;
    }
    NSInteger n = _failures[root].integerValue + 1;
    _failures[root] = @(n);
    NSTimeInterval delay = MIN(kFirstRetry * pow(2, (double)(n - 1)), kLongestRetry);
    _nextRetry[root] = [NSDate dateWithTimeIntervalSinceNow:delay];
    NSInteger generation = _retryGeneration[root].integerValue;
    __weak XSSyncCenter *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XSSyncCenter *s = weakSelf;
        if (!s || s->_retryGeneration[root].integerValue != generation) return;   // something synced since
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;   // foreground syncs
        [s run:root manual:NO work:nil completion:nil];
    });
}

@end
