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
            text = @"Keine Verbindung zum Server. Die Änderungen bleiben ausstehend und werden hochgeladen, sobald wieder "
                   "eine Verbindung besteht.";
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
    if (!text) text = @"Synchronisieren fehlgeschlagen. Es wird später erneut versucht; Einzelheiten stehen im Protokoll.";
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

+ (XSSyncOutcome *)resolve:(NSString *)root with:(XSResolution)resolution machine:(NSString *)machine error:(NSError **)error {
    git::Resolution r = resolution == XSResolutionTakeServer ? git::Resolution::TakeServer
                      : resolution == XSResolutionKeepMine ? git::Resolution::KeepMine : git::Resolution::KeepBoth;
    try {
        auto result = git::Conflicts::Resolve(Utf8(root), r, git::GitCredentials::FromKeychain(), Utf8(machine), git::Moment::Now());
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
