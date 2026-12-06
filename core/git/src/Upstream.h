#pragma once

// The upstream branch's remote for this module: fetch and push with the app's credential provider (exceptions never
// cross libgit2's C frames: a callback's error is kept and thrown after the call). As the Windows app's
// services/git/src/Upstream.h, plus: a second credential request within one transfer means the server refused the
// first answer - that ends the transfer as a sign-in failure instead of asking libgit2 to replay it. Internal.

#include "LibGit2.h"

#include <functional>
#include <mutex>
#include <string>
#include <vector>

namespace xournal::git::upstream
{
    /// Held for every network operation (fetch, sync, clone): two never update the same references at the same time.
    std::mutex& NetworkLock();

    /// The remote the branch `head` tracks (branch.<name>.remote).
    git2::Remote RemoteOf(git_repository* repo, git_reference* head);

    /// Fetches the remote's configured refspecs: only remote-tracking references change, never the working tree.
    void Fetch(git_remote* remote, CredentialProvider const& credentials, std::function<bool()> const& cancelled = {});

    /// Pushes `refspec` ("refs/heads/main:refs/heads/main"). Returns what the remote refused ("<ref>: <reason>"),
    /// empty when it took everything. Transport and sign-in errors are thrown.
    std::string PushRefspec(git_remote* remote, std::string const& refspec, CredentialProvider const& credentials);

    /// Pushes `head` to its upstream branch (PushRefspec).
    std::string Push(git_repository* repo, git_remote* remote, git_reference* head, CredentialProvider const& credentials);

    /// The branches the remote has (refs/heads/...), asked over the network (git ls-remote --heads).
    std::vector<std::string> RemoteBranches(git_remote* remote, CredentialProvider const& credentials);

    /// A callback set for git_clone_options / git_fetch_options: credentials with the same rules as above. The object
    /// must outlive the call; Rethrow() after the call turns a callback's failure into the real error.
    class CloneCallbacks
    {
    public:
        explicit CloneCallbacks(CredentialProvider const& credentials);
        ~CloneCallbacks();
        CloneCallbacks(CloneCallbacks const&) = delete;
        CloneCallbacks& operator=(CloneCallbacks const&) = delete;
        void Apply(git_remote_callbacks& callbacks);
        void CheckResult(std::string_view step, int result);

    private:
        struct State;
        std::unique_ptr<State> state;
    };
}
