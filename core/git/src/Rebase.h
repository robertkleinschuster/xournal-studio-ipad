#pragma once

// Rebasing HEAD's local commits onto its upstream branch (the Windows app's RebaseOntoUpstream), with an optional
// resolver for the conflicts of a step; without one - or when it leaves a conflict - the rebase is aborted and
// SyncConflict thrown, so the repository is never left mid-rebase. And the same rebase in memory, only to learn
// which files a sync would conflict on (no working tree, index or reference changes). Internal.

#include "Branch.h"

#include <functional>
#include <optional>
#include <string>
#include <vector>

namespace xournal::git::rebase
{
    /// One conflicting file of a rebase step. In a rebase "ours" is the upstream side (the commit being built on),
    /// "theirs" the local commit being replayed. Nothing: the side deleted the file. (Copies: entries of the index
    /// itself would not survive the first change to it.)
    struct ConflictEntry
    {
        std::string path; // git's name
        std::optional<git_oid> ancestor;
        std::optional<git_oid> ours;
        std::optional<git_oid> theirs;
    };

    /// Resolves the conflicts of one step in the repository's index and working tree (every one of them, or it throws).
    using Resolver = std::function<void(git_repository* repo, git_index* index, std::vector<ConflictEntry> const& conflicts)>;

    /// The conflicts in `index` (git's names).
    std::vector<ConflictEntry> ConflictsOf(git_index* index);

    /// Rebases the local commits onto the upstream branch; a conflict goes to `resolver` (may be empty: aborted and
    /// thrown as SyncConflict).
    void OntoUpstream(git_repository* repo, branch::Tracking const& t, git_signature const* signature, Resolver const& resolver);

    /// A rebase left behind (the app killed in the middle of one: HEAD detached, the server's files in the working
    /// tree) is aborted, so the branch and the user's files are as before it; a step starts with this. Nothing else.
    void RecoverInterrupted(git_repository* repo);

    /// The files a rebase onto the upstream branch would conflict on, over all its steps (in memory; nothing is
    /// changed). Empty when there is nothing to rebase (not both ahead and behind).
    std::vector<std::string> PredictConflicts(git_repository* repo, branch::Tracking const& t);
}
