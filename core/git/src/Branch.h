#pragma once

// HEAD's branch and its upstream branch for this module: tracking, the commit of everything, fast-forward, the files a
// range of commits changed. Ported from the Windows app's services/git/src/GitSync.cpp (same steps, same messages).
// Internal.

#include "LibGit2.h"

#include <optional>
#include <set>
#include <string>
#include <vector>

namespace xournal::git::branch
{
    struct Tracking
    {
        git2::Reference head;
        git2::Reference upstream;
        git_oid local{};
        git_oid remote{};
        size_t ahead = 0;
        size_t behind = 0;
    };

    /// HEAD and its upstream branch; no upstream branch is thrown ("Der Zweig „main“ hat keinen Upstream-Zweig.").
    Tracking Track(git_repository* repo);

    git2::StatusList Status(git_repository* repo, unsigned int extraFlags);

    /// Anything to commit (new, modified, deleted files).
    bool IsDirty(git_repository* repo);

    /// Changes to files git knows; new untracked files do not count - they do not stand in the way of a rebase.
    bool HasTrackedChanges(git_repository* repo);

    /// The signature of user.name and user.email (the workspace's config); missing ones are thrown in German.
    git2::Signature MakeSignature(git_repository* repo, Moment now);

    /// "Sync from <machine> (yyyy-MM-dd HH:mm)\n" - the Windows app's commit message.
    std::string CommitMessage(std::string const& machineName, Moment now);

    /// Stages everything (new, modified, deleted) and commits it on HEAD (also onto an unborn branch).
    void CommitAll(git_repository* repo, git_signature const* signature, std::string const& message);

    /// Moves HEAD's branch to the upstream commit, checking out safely (a local change in the way is thrown).
    void FastForward(git_repository* repo, Tracking const& t);

    /// The files the commits from the merge base of `from` and `to` up to `to` changed (full paths below `root`).
    std::vector<path> ChangedFiles(git_repository* repo, path const& root, git_oid const& from, git_oid const& to);

    /// The same as git paths (relative), for status.
    std::set<std::string> ChangedGitPaths(git_repository* repo, git_oid const& from, git_oid const& to);

    /// Throws in words when HEAD is on no branch (detached) or the branch has no commit yet.
    void RequireBranch(git_repository* repo);
    bool IsMidRebase(git_repository* repo);
}
