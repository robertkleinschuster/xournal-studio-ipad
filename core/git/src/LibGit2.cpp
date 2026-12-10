#include "LibGit2.h"

#include "xournal/base/Log.h"

#include <format>
#include <mutex>

namespace xournal::git::git2
{
    // A transfer never hangs: a server that does not answer within these is offline (open notes wait for a pull,
    // so a stalled connection must end - docs/git-sync.md).
    constexpr int ConnectTimeoutMs = 15'000;
    constexpr int ServerTimeoutMs = 60'000; // no byte read or written for a minute

    Library::Library()
    {
        Check("libgit2_init", git_libgit2_init());
        static std::once_flag timeouts;
        std::call_once(timeouts, []
        {
            git_libgit2_opts(GIT_OPT_SET_SERVER_CONNECT_TIMEOUT, ConnectTimeoutMs);
            git_libgit2_opts(GIT_OPT_SET_SERVER_TIMEOUT, ServerTimeoutMs);
        });
    }

    Library::~Library()
    {
        if (int result = git_libgit2_shutdown(); result < 0)
        {
            LogError(std::format("git_libgit2_shutdown: {}", result));
        }
    }

    namespace
    {
        int Fail(std::string_view step, int result, bool transfer)
        {
            git_error const* error = git_error_last();
            int klass = error ? error->klass : GIT_ERROR_NONE;
            Failure kind = result == GIT_EAUTH ? Failure::SignIn
                : klass == GIT_ERROR_NET || (transfer && klass == GIT_ERROR_OS) ? Failure::Offline
                : Failure::Other;
            std::string message = std::format("git {}: {} ({})", step,
                error && error->message ? error->message : "no message from libgit2", result);
            LogError(message);
            throw SyncError(message, kind, result, false);
        }
    }

    int Check(std::string_view step, int result)
    {
        return result >= 0 ? result : Fail(step, result, false);
    }

    int CheckTransfer(std::string_view step, int result)
    {
        return result >= 0 ? result : Fail(step, result, true);
    }

    void Throw(std::string const& message, Failure kind)
    {
        LogError(message);
        throw SyncError(message, kind, -1, true);
    }

    void ThrowTechnical(std::string const& message, Failure kind)
    {
        LogError(message);
        throw SyncError(message, kind, -1, false);
    }

    std::string Workdir(git_repository* repo)
    {
        char const* workdir = git_repository_workdir(repo);
        if (!workdir)
        {
            ThrowTechnical("git: the repository has no working directory (bare)");
        }
        return workdir;
    }

    path WorkdirPath(git_repository* repo, char const* relative)
    {
        return path(Workdir(repo) + relative).lexically_normal();
    }

    path Under(path const& root, std::string_view relative)
    {
        return (root / path(relative)).lexically_normal();
    }

    std::string GitPath(git_repository* repo, path const& file)
    {
        return path(file).lexically_normal().lexically_relative(path(Workdir(repo)).lexically_normal()).generic_string();
    }

    Repository Open(path const& root)
    {
        git_repository* repo = nullptr;
        Check(std::format("open repository {}", root.string()), git_repository_open(&repo, root.c_str()));
        return Repository(repo);
    }

    Reference Head(git_repository* repo)
    {
        git_reference* head = nullptr;
        Check("HEAD", git_repository_head(&head, repo));
        return Reference(head);
    }

    Commit LookupCommit(git_repository* repo, git_oid const* id)
    {
        git_commit* commit = nullptr;
        Check("look up commit", git_commit_lookup(&commit, repo, id));
        return Commit(commit);
    }

    Tree TreeOf(git_commit* commit)
    {
        git_tree* tree = nullptr;
        Check("tree of commit", git_commit_tree(&tree, commit));
        return Tree(tree);
    }
}
