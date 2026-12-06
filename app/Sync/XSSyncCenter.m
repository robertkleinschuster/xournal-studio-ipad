#import "XSSyncCenter.h"

#import "XSDocument.h"
#import "XSLibrary.h"

#import <Network/Network.h>
#import <UIKit/UIKit.h>

NSNotificationName const XSSyncDidChange = @"XSSyncDidChange";
NSNotificationName const XSSyncDidPullOpenDocument = @"XSSyncDidPullOpenDocument";
NSString *const XSSyncHandledKey = @"XSSyncHandled";

static const NSTimeInterval kFirstRetry = 30, kLongestRetry = 15 * 60;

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
    NSMutableDictionary<NSString *, NSNumber *> *_retryGeneration;
    NSMutableDictionary<NSString *, NSMutableArray *> *_waiting;   // completions of the running sync of a workspace
    NSMutableDictionary<NSString *, NSMutableArray *> *_queued;    // completions of the run after it
    NSMutableSet<NSString *> *_syncing, *_again;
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
        _retryGeneration = [NSMutableDictionary new];
        _waiting = [NSMutableDictionary new];
        _queued = [NSMutableDictionary new];
        _syncing = [NSMutableSet new];
        _again = [NSMutableSet new];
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
    [self discoverThen:^{ [weakSelf syncAll]; }];
}

- (void)foreground { [self syncAll]; }

- (void)background {
    // The final push: the system gives the app time to finish; whatever is not done waits for the next trigger.
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    task = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"git sync" expirationHandler:^{
        [UIApplication.sharedApplication endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    }];
    dispatch_group_t all = dispatch_group_create();
    for (NSString *root in _workspaces) {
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
    NSString *library = PathOf(XSLibrary.shared.root);
    NSDictionary *errors = [_errors copy];
    dispatch_async(_queue, ^{
        NSArray<NSString *> *roots = [XSGitBridge workspacesIn:library];
        NSMutableDictionary *states = [NSMutableDictionary new];
        for (NSString *root in roots) {
            NSError *error = nil;
            NSInteger code = [errors[root] code];
            BOOL remoteKnown = !errors[root] || (code != XSSyncFailureOffline && code != XSSyncFailureOther);
            XSWorkspaceState *s = [XSGitBridge stateOf:root remoteKnown:remoteKnown error:&error];
            if (s) states[root] = s; else NSLog(@"sync: state of %@: %@", root.lastPathComponent, error.userInfo[NSDebugDescriptionErrorKey]);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_workspaces = roots;
            self->_states = states;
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
        [self run:root manual:NO work:nil completion:nil];
    }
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
    [self run:root manual:YES work:^XSSyncOutcome *(NSError **error) {
        return [XSGitBridge resolve:root with:resolution machine:machine error:error];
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

- (void)documentOpened:(XSDocument *)document { [_documents addObject:document]; }

- (void)documentClosed:(XSDocument *)document {
    [_documents removeObject:document];
    NSString *root = [self workspaceOf:document.url];
    if (root) [self run:root manual:NO work:nil completion:nil];
}

// One sync of a workspace: open notes saved and held, the git work on the queue, then the outcome on the main thread.
// A sync asked for while one runs is joined to a second run right after it.
- (void)run:(NSString *)root manual:(BOOL)manual work:(nullable XSSyncWork)work completion:(nullable void (^)(NSError *))completion {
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
    for (XSDocument *d in _documents) if (IsAtOrBelow(PathOf(d.url), root)) [held addObject:d];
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
        NSLog(@"sync %@: %@ (%@)", root.lastPathComponent, error.localizedDescription, error.userInfo[NSDebugDescriptionErrorKey]);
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
    if (!error || error.code == XSSyncFailureSignIn || error.code == XSSyncFailureConflict) {
        [_failures removeObjectForKey:root];
        return;
    }
    NSInteger n = _failures[root].integerValue + 1;
    _failures[root] = @(n);
    NSTimeInterval delay = MIN(kFirstRetry * pow(2, (double)(n - 1)), kLongestRetry);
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
