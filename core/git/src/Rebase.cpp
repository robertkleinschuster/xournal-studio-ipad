#include "Rebase.h"

#include "xournal/base/Log.h"

#include <algorithm>
#include <cerrno>
#include <format>
#include <optional>

namespace xournal::git::rebase
{
    using namespace git2;

    namespace
    {
        // Never leave the repository mid-rebase (detached HEAD): called when anything went wrong during a rebase.
        void Abort(git_repository* repo, git_rebase* rebase) noexcept
        {
            try
            {
                if (rebase)
                {
                    Check("abort rebase", git_rebase_abort(rebase));
                }
                else if (branch::IsMidRebase(repo))
                {
                    git_rebase* opened = nullptr;
                    Check("open rebase", git_rebase_open(&opened, repo, nullptr));
                    Rebase owned(opened);
                    Check("abort rebase", git_rebase_abort(opened));
                }
            }
            catch (...)
            {
                LogException("git: the rebase could not be aborted - the repository needs \"git rebase --abort\"");
            }
        }

        [[noreturn]] void ThrowConflict(std::vector<std::string> const& paths)
        {
            std::string message;
            for (std::string const& p : paths)
            {
                message += (message.empty() ? "Konflikt in " : ", ") + p;
            }
            if (message.empty())
            {
                message = "Die eigenen Änderungen ließen sich nicht auf den neuen Stand setzen.";
            }
            LogError(message);
            throw SyncConflict(message, paths);
        }

        std::vector<std::string> Names(std::vector<ConflictEntry> const& conflicts)
        {
            std::vector<std::string> names;
            for (auto const& c : conflicts) names.push_back(c.path);
            return names;
        }

        struct Started
        {
            AnnotatedCommit branch;
            AnnotatedCommit upstream;
        };

        Started Annotate(git_repository* repo, branch::Tracking const& t)
        {
            git_annotated_commit* rawBranch = nullptr;
            git_annotated_commit* rawUpstream = nullptr;
            Check("annotated HEAD", git_annotated_commit_from_ref(&rawBranch, repo, t.head.get()));
            Started s{ AnnotatedCommit(rawBranch), {} };
            Check("annotated upstream", git_annotated_commit_from_ref(&rawUpstream, repo, t.upstream.get()));
            s.upstream.reset(rawUpstream);
            return s;
        }
    }

    std::vector<ConflictEntry> ConflictsOf(git_index* index)
    {
        std::vector<ConflictEntry> conflicts;
        git_index_conflict_iterator* raw = nullptr;
        Check("conflicts", git_index_conflict_iterator_new(&raw, index));
        ConflictIterator iterator(raw);
        git_index_entry const* ancestor = nullptr;
        git_index_entry const* ours = nullptr;
        git_index_entry const* theirs = nullptr;
        auto id = [](git_index_entry const* e) { return e ? std::optional<git_oid>(e->id) : std::nullopt; };
        int result = 0;
        while ((result = git_index_conflict_next(&ancestor, &ours, &theirs, iterator.get())) == 0)
        {
            git_index_entry const* any = ours ? ours : theirs ? theirs : ancestor;
            conflicts.push_back({ any->path, id(ancestor), id(ours), id(theirs) });
        }
        if (result != GIT_ITEROVER)
        {
            Check("next conflict", result);
        }
        return conflicts;
    }

    void OntoUpstream(git_repository* repo, branch::Tracking const& t, git_signature const* signature, Resolver const& resolver)
    {
        Started s = Annotate(repo, t);
        git_rebase_options options = GIT_REBASE_OPTIONS_INIT;
        git_rebase* raw = nullptr;
        if (int result = git_rebase_init(&raw, repo, s.branch.get(), s.upstream.get(), nullptr, &options); result < 0)
        {
            Abort(repo, nullptr);
            Check("start rebase", result);
        }
        Rebase rebase(raw);
        std::optional<std::vector<std::string>> conflicts;
        try
        {
            git_index* rawIndex = nullptr;
            Check("index", git_repository_index(&rawIndex, repo));
            Index index(rawIndex);
            git_rebase_operation* operation = nullptr;
            int result = 0;
            while ((result = git_rebase_next(&operation, rebase.get())) == 0)
            {
                if (git_index_has_conflicts(index.get()))
                {
                    std::vector<ConflictEntry> found = ConflictsOf(index.get());
                    if (resolver)
                    {
                        resolver(repo, index.get(), found);
                    }
                    if (git_index_has_conflicts(index.get()))
                    {
                        conflicts = Names(found);
                        break;
                    }
                    Check("write index", git_index_write(index.get()));
                }
                git_oid id{};
                result = git_rebase_commit(&id, rebase.get(), nullptr, signature, nullptr, nullptr);
                if (result != GIT_EAPPLIED) // already upstream: nothing to commit
                {
                    Check("rebase commit", result);
                }
            }
            if (!conflicts)
            {
                if (result == GIT_ECONFLICT || result == GIT_EMERGECONFLICT)
                {
                    Log(std::format("git: rebase stopped ({})", git_error_last() ? git_error_last()->message : "conflict"));
                    conflicts = std::vector<std::string>{};
                }
                else if (result != GIT_ITEROVER)
                {
                    Check("rebase next", result);
                }
            }
            if (!conflicts)
            {
                Check("finish rebase", git_rebase_finish(rebase.get(), signature));
            }
        }
        catch (...)
        {
            Abort(repo, rebase.get());
            throw;
        }
        if (conflicts)
        {
            Check("abort rebase", git_rebase_abort(rebase.get()));
            ThrowConflict(*conflicts);
        }
    }

    void RecoverInterrupted(git_repository* repo)
    {
        if (!branch::IsMidRebase(repo))
        {
            return;
        }
        Log("git: a rebase was left behind (the app was stopped during a sync), aborting it");
        Abort(repo, nullptr);
    }

    std::vector<std::string> PredictConflicts(git_repository* repo, branch::Tracking const& t)
    {
        std::vector<std::string> paths;
        if (t.ahead == 0 || t.behind == 0)
        {
            return paths;
        }
        Started s = Annotate(repo, t);
        git_rebase_options options = GIT_REBASE_OPTIONS_INIT;
        options.inmemory = 1;
        git_rebase* raw = nullptr;
        Check("start rebase in memory", git_rebase_init(&raw, repo, s.branch.get(), s.upstream.get(), nullptr, &options));
        Rebase rebase(raw);
        git_signature* rawSignature = nullptr;
        Check("signature", git_signature_now(&rawSignature, "conflict check", "conflict.check@localhost"));
        Signature signature(rawSignature);
        git_rebase_operation* operation = nullptr;
        int result = 0;
        while ((result = git_rebase_next(&operation, rebase.get())) == 0)
        {
            git_index* rawIndex = nullptr;
            Check("index in memory", git_rebase_inmemory_index(&rawIndex, rebase.get()));
            Index index(rawIndex);
            if (git_index_has_conflicts(index.get()))
            {
                for (auto const& c : ConflictsOf(index.get()))
                {
                    if (std::ranges::find(paths, c.path) == paths.end()) paths.push_back(c.path);
                }
                // Only to go on to the next step: the conflicting files are left out of this step's tree.
                git_index_conflict_cleanup(index.get());
            }
            git_oid id{};
            result = git_rebase_commit(&id, rebase.get(), nullptr, signature.get(), nullptr, nullptr);
            if (result != GIT_EAPPLIED)
            {
                Check("rebase commit in memory", result);
            }
        }
        if (result != GIT_ITEROVER && result != GIT_ECONFLICT && result != GIT_EMERGECONFLICT)
        {
            Check("rebase next in memory", result);
        }
        git_rebase_abort(rebase.get()); // in memory: only frees what the rebase holds
        return paths;
    }
}
