// GitSync on libgit2: the Windows app's services/git/src/GitSync.cpp, step for step (docs/git-sync.md).

#include "xournal/git/GitSync.h"

#include "Branch.h"
#include "LibGit2.h"
#include "Rebase.h"
#include "SyncLoop.h"
#include "Upstream.h"

#include "xournal/base/Log.h"

#include <ctime>
#include <format>

namespace xournal::git
{
    using namespace git2;

    namespace
    {
        FileState StateOf(unsigned int s)
        {
            if (s & (GIT_STATUS_WT_NEW | GIT_STATUS_INDEX_NEW))
            {
                return FileState::New;
            }
            if (s & (GIT_STATUS_WT_RENAMED | GIT_STATUS_INDEX_RENAMED))
            {
                return FileState::Renamed;
            }
            if (s & (GIT_STATUS_WT_MODIFIED | GIT_STATUS_INDEX_MODIFIED | GIT_STATUS_WT_TYPECHANGE |
                GIT_STATUS_INDEX_TYPECHANGE))
            {
                return FileState::Modified;
            }
            if (s & (GIT_STATUS_WT_DELETED | GIT_STATUS_INDEX_DELETED))
            {
                return FileState::Deleted;
            }
            return FileState::Unchanged;
        }

        bool IsAtOrBelow(path const& p, path const& folder)
        {
            auto [end, _] = std::mismatch(folder.begin(), folder.end(), p.begin(), p.end());
            return end == folder.end();
        }
    }

    SyncError::SyncError(std::string const& message, Failure k, ErrorCode code, bool user)
        : Error(message, code), kind(k), forUser(user)
    {
    }

    SyncConflict::SyncConflict(std::string const& message, std::vector<std::string> conflictPaths)
        : Error(message, ECANCELED), paths(std::move(conflictPaths))
    {
    }

    Moment Moment::Now()
    {
        std::time_t t = std::time(nullptr);
        std::tm local{};
        localtime_r(&t, &local);
        Moment now;
        now.utc = std::chrono::sys_seconds(std::chrono::seconds(t));
        now.offset = std::chrono::minutes(local.tm_gmtoff / 60);
        return now;
    }

    std::optional<path> GitSync::FindRoot(path const& p)
    {
        Library library;
        Buffer gitDir;
        int found = git_repository_discover(&gitDir.buf, p.c_str(), 0, nullptr);
        if (found == GIT_ENOTFOUND)
        {
            return std::nullopt;
        }
        Check(std::format("find repository of {}", p.string()), found);
        Repository repo = Open(gitDir.Text());
        char const* workdir = git_repository_workdir(repo.get());
        if (!workdir)
        {
            return std::nullopt;
        }
        path root = path(workdir).lexically_normal();
        return root.has_filename() ? root : root.parent_path();
    }

    StatusMap GitSync::GetStatus(path const& root)
    {
        Library library;
        Repository repo = Open(root);
        StatusList list = branch::Status(repo.get(), GIT_STATUS_OPT_RENAMES_HEAD_TO_INDEX);
        StatusMap states;
        for (size_t i = 0, n = git_status_list_entrycount(list.get()); i < n; i++)
        {
            git_status_entry const* entry = git_status_byindex(list.get(), i);
            FileState state = StateOf(entry->status);
            git_diff_delta const* delta = entry->head_to_index ? entry->head_to_index : entry->index_to_workdir;
            if (state != FileState::Unchanged && delta)
            {
                states[Under(root, delta->new_file.path).string()] = state;
            }
        }
        return states;
    }

    StatusMap GitSync::WithFolders(StatusMap const& status, path const& root)
    {
        StatusMap all = status;
        path top = root.lexically_normal();
        if (!top.has_filename()) top = top.parent_path();
        for (auto const& [file, fileState] : status)
        {
            // Folders: modified > new; a rename or deletion in them shows as modified.
            FileState state = fileState == FileState::Renamed || fileState == FileState::Deleted ? FileState::Modified : fileState;
            for (path dir = path(file).parent_path(); dir != top && IsAtOrBelow(dir, top); dir = dir.parent_path())
            {
                auto [it, added] = all.try_emplace(dir.string(), state);
                if (!added && it->second < state)
                {
                    it->second = state;
                }
            }
        }
        return all;
    }

    SyncResult GitSync::Pull(path const& root, CredentialProvider const& credentials, Moment now)
    {
        return detail::PullWith(root, credentials, now, {});
    }

    SyncResult detail::PullWith(path const& root, CredentialProvider const& credentials, Moment now,
        rebase::Resolver const& resolver)
    {
        std::lock_guard network(upstream::NetworkLock());
        Library library;
        Repository repo = Open(root);
        rebase::RecoverInterrupted(repo.get());
        branch::Track(repo.get()); // no upstream branch: nothing to pull
        Remote remote = upstream::RemoteOf(repo.get(), Head(repo.get()).get());
        upstream::Fetch(remote.get(), credentials);

        SyncResult result;
        branch::Tracking tracking = branch::Track(repo.get());
        if (tracking.behind == 0)
        {
            return result; // the server has nothing new
        }
        git_oid before = tracking.local;
        if (tracking.ahead > 0)
        {
            if (branch::HasTrackedChanges(repo.get()))
            {
                Throw("Es gibt ungesicherte Änderungen: Synchronisieren committet sie zuerst und holt dann; "
                    "Holen allein ändert nur, was auf dem Server neu ist.");
            }
            Signature signature = branch::MakeSignature(repo.get(), now);
            rebase::OntoUpstream(repo.get(), tracking, signature.get(), resolver);
        }
        else
        {
            branch::FastForward(repo.get(), tracking);
        }
        tracking = branch::Track(repo.get());
        result.pulledFiles = branch::ChangedFiles(repo.get(), root, before, tracking.remote);
        return result;
    }

    bool GitSync::Commit(path const& root, std::string const& message, std::string const& machineName, Moment now)
    {
        Library library;
        Repository repo = Open(root);
        rebase::RecoverInterrupted(repo.get());
        branch::RequireBranch(repo.get()); // never a commit on a detached HEAD (it would be lost)
        if (!branch::IsDirty(repo.get()))
        {
            return false;
        }
        Signature signature = branch::MakeSignature(repo.get(), now);
        std::string text = message.empty() ? branch::CommitMessage(machineName, now) : message;
        if (text.back() != '\n')
        {
            text += '\n'; // as git commit writes it
        }
        branch::CommitAll(repo.get(), signature.get(), text);
        return true;
    }

    bool GitSync::Push(path const& root, CredentialProvider const& credentials)
    {
        std::lock_guard network(upstream::NetworkLock());
        Library library;
        Repository repo = Open(root);
        rebase::RecoverInterrupted(repo.get());
        branch::Track(repo.get()); // no upstream branch: nowhere to push
        Remote remote = upstream::RemoteOf(repo.get(), Head(repo.get()).get());
        upstream::Fetch(remote.get(), credentials);
        branch::Tracking tracking = branch::Track(repo.get());
        if (tracking.behind > 0)
        {
            Throw(std::format("Auf dem Server gibt es {} neue Commits. Zuerst holen (oder synchronisieren), dann hochladen.",
                tracking.behind));
        }
        if (tracking.ahead == 0)
        {
            return false;
        }
        std::string rejected = upstream::Push(repo.get(), remote.get(), tracking.head.get(), credentials);
        if (!rejected.empty())
        {
            Throw(std::format("Der Server hat das Hochladen abgelehnt: {}", rejected));
        }
        return true;
    }

    SyncResult GitSync::Sync(path const& root, CredentialProvider const& credentials, std::string const& machineName, Moment now)
    {
        return detail::SyncWith(root, credentials, machineName, now, {});
    }

    SyncResult detail::SyncWith(path const& root, CredentialProvider const& credentials, std::string const& machineName,
        Moment now, rebase::Resolver const& resolver)
    {
        std::lock_guard network(upstream::NetworkLock());
        Library library;
        Repository repo = Open(root);
        rebase::RecoverInterrupted(repo.get());
        branch::Track(repo.get()); // no upstream branch: nothing is committed
        Signature signature = branch::MakeSignature(repo.get(), now);

        SyncResult result;
        if (branch::IsDirty(repo.get()))
        {
            branch::CommitAll(repo.get(), signature.get(), branch::CommitMessage(machineName, now));
            result.committed = true;
        }

        Remote remote = upstream::RemoteOf(repo.get(), Head(repo.get()).get());

        // Other clients push while we work: fetch, bring their commits in (rebase or fast-forward), push. A push the
        // server refuses because it moved since our fetch starts over (a few times); a refusal with nothing new on the
        // server is a real one (a hook, permissions) and is thrown.
        constexpr int MaxAttempts = 4;
        std::optional<git_oid> before; // our tip before the first pull: what the pulled files are measured from
        std::string rejected;
        for (int attempt = 1;; ++attempt)
        {
            upstream::Fetch(remote.get(), credentials);

            branch::Tracking tracking = branch::Track(repo.get());
            if (!rejected.empty() && tracking.behind == 0)
            {
                Throw(std::format("Der Server hat das Hochladen abgelehnt: {}", rejected));
            }
            if (!before) before = tracking.local;
            if (tracking.behind > 0 && tracking.ahead > 0)
            {
                rebase::OntoUpstream(repo.get(), tracking, signature.get(), resolver);
            }
            else if (tracking.behind > 0)
            {
                branch::FastForward(repo.get(), tracking);
            }

            tracking = branch::Track(repo.get());
            if (!git_oid_equal(&tracking.local, &*before))
            {
                result.pulledFiles = branch::ChangedFiles(repo.get(), root, *before, tracking.remote);
            }
            if (tracking.ahead == 0)
            {
                return result;
            }
            rejected = upstream::Push(repo.get(), remote.get(), tracking.head.get(), credentials);
            if (rejected.empty())
            {
                result.pushed = true;
                return result;
            }
            if (attempt == MaxAttempts)
            {
                Throw(std::format("Der Server hat das Hochladen {}-mal abgelehnt, weil er sich ständig ändert: {}", attempt, rejected));
            }
            Log(std::format("git: the server moved during the sync, fetching again (attempt {})", attempt + 1));
        }
    }
}
