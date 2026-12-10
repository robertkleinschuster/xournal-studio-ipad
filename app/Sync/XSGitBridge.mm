#import "XSGitBridge.h"

#include "xournal/git/Conflicts.h"
#include "xournal/git/GitCredentials.h"
#include "xournal/git/GitSync.h"
#include "xournal/git/SyncState.h"
#include "xournal/git/Workspace.h"

#include <memory>

using namespace xournal;

NSErrorDomain const XSSyncErrorDomain = @"XSSync";
NSString *const XSConflictPathsKey = @"XSConflictPaths";

static NSString *Str(std::string const &s) { return [[NSString alloc] initWithUTF8String:s.c_str()] ?: @""; }
static std::string Utf8(NSString *s) { return s.UTF8String ?: ""; }

// The German text for the user; the core's own message when it is meant for the user.
static NSError *ErrorFrom(std::exception const &e, NSString *root) {
    NSString *technical = Str(e.what());
    if (auto conflict = dynamic_cast<git::SyncConflict const *>(&e)) {
        NSMutableArray *paths = [NSMutableArray new];
        NSMutableArray *names = [NSMutableArray new];
        for (auto const &p : conflict->Paths()) {
            [paths addObject:[root stringByAppendingPathComponent:Str(p)]];
            [names addObject:[NSString stringWithFormat:@"„%@“", Str(p).lastPathComponent.stringByDeletingPathExtension]];
        }
        NSString *what = names.count ? [names componentsJoinedByString:@", "] : @"einer Datei";
        NSString *text = [NSString stringWithFormat:@"Konflikt in %@: hier und auf einem anderen Gerät geändert. "
                          "Deine Änderungen sind gesichert, aber noch nicht hochgeladen.", what];
        return [NSError errorWithDomain:XSSyncErrorDomain code:XSSyncFailureConflict
                               userInfo:@{NSLocalizedDescriptionKey: text, NSDebugDescriptionErrorKey: technical, XSConflictPathsKey: paths}];
    }
    XSSyncFailure failure = XSSyncFailureOther;
    NSString *text = nil;
    if (auto sync = dynamic_cast<git::SyncError const *>(&e)) {
        switch (sync->Kind()) {
        case git::Failure::Offline:
            failure = XSSyncFailureOffline;
            text = @"Keine Verbindung zum Server. Die Änderungen bleiben hier gesichert und ausstehend.";
            break;
        case git::Failure::SignIn:
            failure = XSSyncFailureSignIn;
            text = sync->ForUser() ? technical : @"Der Server hat die Anmeldung abgelehnt. Bitte Benutzername und Token "
                                                  "prüfen (Synchronisierung → Anmeldung ändern).";
            break;
        case git::Failure::Other:
            text = sync->ForUser() ? technical : nil;
            break;
        }
    }
    if (!text) text = @"Git-Aktion fehlgeschlagen. Einzelheiten stehen im Protokoll.";
    return [NSError errorWithDomain:XSSyncErrorDomain code:failure
                           userInfo:@{NSLocalizedDescriptionKey: text, NSDebugDescriptionErrorKey: technical}];
}

@implementation XSWorkspaceState {
    std::shared_ptr<git::WorkspaceState> _state;
}

- (instancetype)initWithState:(git::WorkspaceState)state remoteKnown:(BOOL)remoteKnown {
    if ((self = [super init])) {
        _state = std::make_shared<git::WorkspaceState>(std::move(state));
        _root = Str(_state->root.string());
        _hasUpstream = _state->divergence.has_value();
        _changedFiles = _state->changes.size();
        _ahead = _state->divergence ? _state->divergence->ahead : 0;
        _behind = _state->divergence ? _state->divergence->behind : 0;
        NSMutableArray *conflicts = [NSMutableArray new];
        for (auto const &c : _state->conflicts) [conflicts addObject:Str(c)];
        _conflicts = conflicts;
        git::SyncStatus status = _state->Status(remoteKnown);
        _countsText = Str(status.CountsText());
        _details = Str(status.Details());
    }
    return self;
}

- (XSSyncItemState)stateOf:(NSString *)path {
    switch (_state->Of(Utf8(path))) {
    case git::ItemSync::Synced: return XSSyncItemSynced;
    case git::ItemSync::Pending: return XSSyncItemPending;
    case git::ItemSync::Conflict: return XSSyncItemConflict;
    }
    return XSSyncItemNone;
}

@end

@implementation XSSyncOutcome
- (instancetype)initWithResult:(git::SyncResult const &)result {
    if ((self = [super init])) {
        NSMutableArray *files = [NSMutableArray new];
        for (auto const &f : result.pulledFiles) [files addObject:Str(f.string())];
        _pulledFiles = files;
        _committed = result.committed;
        _pushed = result.pushed;
    }
    return self;
}
@end

@implementation XSDiscardPlan {
    @package
    git::DiscardPlan _plan;
}

static NSArray<NSString *> *Paths(std::vector<std::filesystem::path> const &list) {
    NSMutableArray *out = [NSMutableArray new];
    for (auto const &p : list) [out addObject:Str(p.string())];
    return out;
}

- (instancetype)initWithPlan:(git::DiscardPlan)plan root:(NSString *)root item:(NSString *)item {
    if ((self = [super init])) {
        _plan = std::move(plan);
        _root = root;
        _item = item;
        _restore = Paths(_plan.restore);
        _overwritten = Paths(_plan.overwritten);
        _remove = Paths(_plan.remove);
        _unstage = Paths(_plan.unstage);
    }
    return self;
}

- (BOOL)empty { return _plan.Empty(); }

- (BOOL)isEqualToPlan:(XSDiscardPlan *)o {
    auto same = [](NSArray *a, NSArray *b) { return [[NSSet setWithArray:a] isEqualToSet:[NSSet setWithArray:b]] && a.count == b.count; };
    return [_root isEqualToString:o.root] && same(_restore, o.restore) && same(_overwritten, o.overwritten) &&
           same(_remove, o.remove) && same(_unstage, o.unstage);
}

@end

@implementation XSGitBridge

+ (NSArray<NSString *> *)workspacesIn:(NSString *)root {
    NSMutableArray *out = [NSMutableArray new];
    try {
        for (auto const &p : git::Workspace::Find(Utf8(root))) [out addObject:Str(p.string())];
    } catch (std::exception const &e) {
        NSLog(@"sync: find workspaces: %s", e.what());
    }
    return out;
}

+ (XSWorkspaceState *)stateOf:(NSString *)root remoteKnown:(BOOL)remoteKnown error:(NSError **)error {
    try {
        return [[XSWorkspaceState alloc] initWithState:git::ReadState(Utf8(root)) remoteKnown:remoteKnown];
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, root);
        return nil;
    }
}

+ (XSSyncOutcome *)sync:(NSString *)root machine:(NSString *)machine error:(NSError **)error {
    try {
        auto result = git::GitSync::Sync(Utf8(root), git::GitCredentials::FromKeychain(), Utf8(machine), git::Moment::Now());
        return [[XSSyncOutcome alloc] initWithResult:result];
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, root);
        return nil;
    }
}

// The single steps (manual git): each one alone, as the user asked for it.
+ (XSSyncOutcome *)step:(NSString *)root error:(NSError **)error work:(git::SyncResult (^)(void))work {
    try {
        return [[XSSyncOutcome alloc] initWithResult:work()];
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, root);
        return nil;
    }
}

+ (XSSyncOutcome *)commit:(NSString *)root message:(NSString *)message machine:(NSString *)machine error:(NSError **)error {
    return [self step:root error:error work:^git::SyncResult {
        git::SyncResult r;
        r.committed = git::GitSync::Commit(Utf8(root), Utf8(message), Utf8(machine), git::Moment::Now());
        return r;
    }];
}

+ (XSSyncOutcome *)pull:(NSString *)root error:(NSError **)error {
    return [self step:root error:error work:^git::SyncResult {
        return git::GitSync::Pull(Utf8(root), git::GitCredentials::FromKeychain(), git::Moment::Now());
    }];
}

+ (XSSyncOutcome *)push:(NSString *)root error:(NSError **)error {
    return [self step:root error:error work:^git::SyncResult {
        git::SyncResult r;
        r.pushed = git::GitSync::Push(Utf8(root), git::GitCredentials::FromKeychain());
        return r;
    }];
}

+ (XSSyncOutcome *)fetch:(NSString *)root error:(NSError **)error {
    return [self step:root error:error work:^git::SyncResult {
        if (!git::GitSync::Fetch(Utf8(root), git::GitCredentials::FromKeychain())) {
            throw git::SyncError("Dieser Ordner hat keinen Upstream-Zweig: es gibt nichts abzurufen.", git::Failure::Other, 0, true);
        }
        return {};
    }];
}

+ (BOOL)autoSyncOf:(NSString *)root {
    try {
        return git::Workspace::GetAutoSync(Utf8(root));
    } catch (std::exception const &e) {
        NSLog(@"sync: autosync of %@: %s", root.lastPathComponent, e.what());
        return NO;
    }
}

+ (BOOL)setAutoSync:(BOOL)on of:(NSString *)root error:(NSError **)error {
    try {
        git::Workspace::SetAutoSync(Utf8(root), on);
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, root);
        return NO;
    }
}

+ (XSSyncOutcome *)resolve:(NSString *)root with:(XSResolution)resolution pushing:(BOOL)pushing
                   machine:(NSString *)machine error:(NSError **)error {
    git::Resolution r = resolution == XSResolutionTakeServer ? git::Resolution::TakeServer
                      : resolution == XSResolutionKeepMine ? git::Resolution::KeepMine : git::Resolution::KeepBoth;
    try {
        auto result = pushing ? git::Conflicts::Resolve(Utf8(root), r, git::GitCredentials::FromKeychain(), Utf8(machine), git::Moment::Now())
                              : git::Conflicts::ResolveByPulling(Utf8(root), r, git::GitCredentials::FromKeychain(), Utf8(machine),
                                                                 git::Moment::Now());
        return [[XSSyncOutcome alloc] initWithResult:result];
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, root);
        return nil;
    }
}

+ (BOOL)connect:(NSString *)folder url:(NSString *)url name:(NSString *)name email:(NSString *)email
        machine:(NSString *)machine error:(NSError **)error {
    try {
        git::Workspace::Connect(Utf8(folder), Utf8(url), {Utf8(name), Utf8(email)}, git::GitCredentials::FromKeychain(),
                                Utf8(machine), git::Moment::Now());
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, folder);
        return NO;
    }
}

+ (BOOL)storeSignInFor:(NSString *)url user:(NSString *)user token:(NSString *)token error:(NSError **)error {
    if (!token.length) return YES;
    try {
        git::GitCredentials::Store(Utf8(url), {Utf8(user.length ? user : @"git"), Utf8(token)});
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, @"");
        return NO;
    }
}

+ (NSString *)signInUserFor:(NSString *)url {
    try {
        return Str(git::GitCredentials::Get(Utf8(url), "").userName);
    } catch (std::exception const &) {
        return nil;   // none stored (or the URL is not one): the form starts empty
    }
}

+ (XSDiscardPlan *)planDiscard:(NSString *)item in:(NSString *)root error:(NSError **)error {
    try {
        return [[XSDiscardPlan alloc] initWithPlan:git::GitSync::PlanDiscard(Utf8(root), Utf8(item)) root:root item:item];
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, root);
        return nil;
    }
}

+ (BOOL)discard:(XSDiscardPlan *)plan error:(NSError **)error {
    try {
        git::GitSync::Discard(Utf8(plan.root), plan->_plan);
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = ErrorFrom(e, plan.root);
        return NO;
    }
}

+ (NSString *)remoteURLOf:(NSString *)root {
    try {
        auto url = git::Workspace::RemoteUrl(Utf8(root));
        return url ? Str(*url) : nil;
    } catch (std::exception const &e) {
        NSLog(@"sync: remote of %@: %s", root.lastPathComponent, e.what());
        return nil;
    }
}

+ (NSArray<NSString *> *)identityOf:(NSString *)root {
    try {
        auto identity = git::Workspace::GetIdentity(Utf8(root));
        return identity ? @[Str(identity->name), Str(identity->email)] : nil;
    } catch (std::exception const &e) {
        NSLog(@"sync: identity of %@: %s", root.lastPathComponent, e.what());
        return nil;
    }
}

@end
