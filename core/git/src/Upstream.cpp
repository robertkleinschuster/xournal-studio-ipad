#include "Upstream.h"

#include "xournal/base/Log.h"

#include <cerrno>
#include <format>

namespace xournal::git
{
    using namespace git2;

    namespace
    {
        // What the libgit2 callbacks of one transfer report back.
        struct Callbacks
        {
            CredentialProvider const* credentials = nullptr;
            std::function<bool()> const* cancelled = nullptr;
            int credentialRequests = 0;
            bool stopped = false; // a progress callback stopped the transfer because `cancelled` said so
            std::exception_ptr error;
            std::string rejected; // references the remote refused to update, with their reasons
        };

        int AcquireCredential(git_credential** out, char const* url, char const* userName, unsigned int allowed, void* payload)
        {
            auto& callbacks = *static_cast<Callbacks*>(payload);
            if ((allowed & GIT_CREDENTIAL_USERPASS_PLAINTEXT) == 0)
            {
                return GIT_PASSTHROUGH;
            }
            try
            {
                if (++callbacks.credentialRequests > 1)
                {
                    // libgit2 asks again only after the server refused the answer: the stored sign-in is wrong.
                    ThrowTechnical(std::format("git: the server refused the sign-in for {}", url), Failure::SignIn);
                }
                Credential credential = (*callbacks.credentials)(url, userName ? userName : "");
                return git_credential_userpass_plaintext_new(out, credential.userName.c_str(), credential.password.c_str());
            }
            catch (...)
            {
                callbacks.error = std::current_exception();
                return GIT_EUSER;
            }
        }

        int PushUpdateReference(char const* refName, char const* status, void* payload)
        {
            if (status)
            {
                auto& callbacks = *static_cast<Callbacks*>(payload);
                callbacks.rejected += std::format("{}{}: {}", callbacks.rejected.empty() ? "" : ", ", refName, status);
            }
            return 0;
        }

        // libgit2's documented way to cancel a transfer: a progress callback returns non-zero.
        int Progress(Callbacks& callbacks)
        {
            try
            {
                if (callbacks.cancelled && *callbacks.cancelled && (*callbacks.cancelled)())
                {
                    callbacks.stopped = true;
                    return GIT_EUSER;
                }
                return 0;
            }
            catch (...)
            {
                callbacks.error = std::current_exception();
                return GIT_EUSER;
            }
        }

        int TransferProgress(git_indexer_progress const*, void* payload) { return Progress(*static_cast<Callbacks*>(payload)); }
        int SidebandProgress(char const*, int, void* payload) { return Progress(*static_cast<Callbacks*>(payload)); }

        void SetUp(git_remote_callbacks& remoteCallbacks, Callbacks& callbacks)
        {
            remoteCallbacks.payload = &callbacks;
            if (callbacks.credentials && *callbacks.credentials)
            {
                remoteCallbacks.credentials = AcquireCredential;
            }
            if (callbacks.cancelled && *callbacks.cancelled)
            {
                remoteCallbacks.transfer_progress = TransferProgress;
                remoteCallbacks.sideband_progress = SidebandProgress;
            }
        }

        // A libgit2 call that may have failed inside a callback: the callback's own error is the real one.
        void CheckWithCallbacks(std::string_view step, int result, Callbacks const& callbacks)
        {
            if (result < 0 && callbacks.error)
            {
                LogException(std::format("git {}", step), callbacks.error);
                std::rethrow_exception(callbacks.error);
            }
            if (result < 0 && callbacks.stopped)
            {
                Log(std::format("git {}: cancelled", step)); // asked for, not a failure
                throw SyncError(std::format("git {}: cancelled", step), Failure::Other, ECANCELED, false);
            }
            CheckTransfer(step, result);
        }
    }

    std::mutex& upstream::NetworkLock()
    {
        static std::mutex lock;
        return lock;
    }

    Remote upstream::RemoteOf(git_repository* repo, git_reference* head)
    {
        Buffer remoteName;
        Check("remote of upstream", git_branch_upstream_remote(&remoteName.buf, repo, git_reference_name(head)));
        git_remote* remote = nullptr;
        Check("look up remote", git_remote_lookup(&remote, repo, remoteName.Text().c_str()));
        return Remote(remote);
    }

    void upstream::Fetch(git_remote* remote, CredentialProvider const& credentials, std::function<bool()> const& cancelled)
    {
        Callbacks callbacks{ &credentials, &cancelled };
        git_fetch_options options = GIT_FETCH_OPTIONS_INIT;
        SetUp(options.callbacks, callbacks);
        CheckWithCallbacks("fetch", git_remote_fetch(remote, nullptr, &options, nullptr), callbacks);
    }

    std::string upstream::PushRefspec(git_remote* remote, std::string const& refspec, CredentialProvider const& credentials)
    {
        std::string spec = refspec;
        char* specs[] = { spec.data() };
        git_strarray refspecs{ specs, 1 };
        Callbacks callbacks{ &credentials };
        git_push_options options = GIT_PUSH_OPTIONS_INIT;
        SetUp(options.callbacks, callbacks);
        options.callbacks.push_update_reference = PushUpdateReference;
        CheckWithCallbacks("push", git_remote_push(remote, &refspecs, &options), callbacks);
        if (!callbacks.rejected.empty())
        {
            Log(std::format("git push rejected: {}", callbacks.rejected)); // the caller decides: retry or throw
        }
        return callbacks.rejected;
    }

    std::string upstream::Push(git_repository* repo, git_remote* remote, git_reference* head, CredentialProvider const& credentials)
    {
        Buffer merge;
        Check("upstream of branch", git_branch_upstream_merge(&merge.buf, repo, git_reference_name(head)));
        return PushRefspec(remote, std::format("{}:{}", git_reference_name(head), merge.Text()), credentials);
    }

    std::vector<std::string> upstream::RemoteBranches(git_remote* remote, CredentialProvider const& credentials)
    {
        Callbacks callbacks{ &credentials };
        git_remote_callbacks remoteCallbacks = GIT_REMOTE_CALLBACKS_INIT;
        SetUp(remoteCallbacks, callbacks);
        CheckWithCallbacks("connect", git_remote_connect(remote, GIT_DIRECTION_FETCH, &remoteCallbacks, nullptr, nullptr), callbacks);
        git_remote_head const** heads = nullptr;
        size_t count = 0;
        int listed = git_remote_ls(&heads, &count, remote);
        std::vector<std::string> branches;
        for (size_t i = 0; listed == 0 && i < count; i++)
        {
            std::string name = heads[i]->name;
            if (name.starts_with("refs/heads/"))
            {
                branches.push_back(name);
            }
        }
        git_remote_disconnect(remote);
        CheckTransfer("list remote", listed);
        return branches;
    }

    struct upstream::CloneCallbacks::State
    {
        CredentialProvider credentials;
        Callbacks callbacks;
    };

    upstream::CloneCallbacks::CloneCallbacks(CredentialProvider const& credentials) : state(std::make_unique<State>())
    {
        state->credentials = credentials;
        state->callbacks.credentials = &state->credentials;
    }

    upstream::CloneCallbacks::~CloneCallbacks() = default;

    void upstream::CloneCallbacks::Apply(git_remote_callbacks& callbacks) { SetUp(callbacks, state->callbacks); }

    void upstream::CloneCallbacks::CheckResult(std::string_view step, int result) { CheckWithCallbacks(step, result, state->callbacks); }

    std::optional<Divergence> GitSync::GetDivergence(path const& root)
    {
        Library library;
        Repository repo = Open(root);
        git_reference* rawHead = nullptr;
        int result = git_repository_head(&rawHead, repo.get());
        if (result == GIT_EUNBORNBRANCH || result == GIT_ENOTFOUND)
        {
            return std::nullopt;
        }
        Check("HEAD", result);
        Reference head(rawHead);
        if (!git_reference_is_branch(head.get()))
        {
            return std::nullopt; // detached
        }
        git_reference* rawUpstream = nullptr;
        result = git_branch_upstream(&rawUpstream, head.get());
        if (result == GIT_ENOTFOUND)
        {
            return std::nullopt;
        }
        Check("upstream branch", result);
        Reference upstream(rawUpstream);
        git_oid const* local = git_reference_target(head.get());
        git_oid const* remote = git_reference_target(upstream.get());
        if (!local || !remote)
        {
            return std::nullopt; // symbolic references: nothing to count
        }
        Divergence divergence;
        Check("ahead/behind", git_graph_ahead_behind(&divergence.ahead, &divergence.behind, repo.get(), local, remote));
        return divergence;
    }

    bool GitSync::Fetch(path const& root, CredentialProvider const& credentials, std::function<bool()> const& cancelled)
    {
        if (!GetDivergence(root))
        {
            return false; // no upstream branch
        }
        std::lock_guard network(upstream::NetworkLock());
        Library library;
        Repository repo = Open(root);
        Remote remote = upstream::RemoteOf(repo.get(), Head(repo.get()).get());
        upstream::Fetch(remote.get(), credentials, cancelled);
        return true;
    }
}
