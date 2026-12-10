#pragma once

// The git repository of a workspace (a library folder that is a git repository) on libgit2, with the semantics of the
// Windows app's services/git (docs/git-sync.md): commit everything, pull with rebase (fast-forward when there is
// nothing local), push; a rebase conflict is aborted - the repository is never left mid-rebase - and thrown as
// SyncConflict. Paths are full paths (UTF-8); maps keyed by them are case-sensitive, as the iOS file system.
//
// Threads: every call opens the repository itself; run them off the main thread (sync talks to the network).

#include "xournal/base/Error.h"

#include <chrono>
#include <filesystem>
#include <functional>
#include <map>
#include <optional>
#include <string>
#include <vector>

namespace xournal::git
{
    using std::filesystem::path;

    /// Ordered for folders: Modified > New (WithFolders).
    enum class FileState
    {
        Unchanged,
        New,
        Modified,
        /// Shown as modified, but its path is new (a rename): there is no committed content to go back to.
        Renamed,
        /// In the last commit, but deleted (on disk or in the index). Folders show it as modified.
        Deleted,
    };

    using StatusMap = std::map<std::string, FileState>;

    /// A user name and password (or token) for an HTTPS remote.
    struct Credential
    {
        std::string userName; // UTF-8, as libgit2 takes it
        std::string password;
    };

    /// Asked when a remote wants a sign-in: the remote's URL and the user name in it (may be empty). Throwing ends the
    /// fetch or push with that error.
    using CredentialProvider = std::function<Credential(std::string const& url, std::string const& userNameFromUrl)>;

    /// What "Änderungen verwerfen" does for a file or folder (full paths below the caller's root). A rename (in the
    /// index) is its old path restored and its new path removed. The Windows app's DiscardPlan.
    struct DiscardPlan
    {
        /// Files of the last commit: they get its content back (modified ones) or come back (deleted ones).
        std::vector<path> restore;
        /// Of those, the ones on disk now: their current content is overwritten (the app keeps a copy in its trash).
        std::vector<path> overwritten;
        /// New files on disk - not in the last commit: nothing to go back to, they go to the app's trash (the app's
        /// part; Discard takes them out of the index).
        std::vector<path> remove;
        /// New files that are only in the index (deleted on disk): Discard takes them out of the index, nothing else.
        std::vector<path> unstage;

        bool Empty() const { return restore.empty() && remove.empty() && unstage.empty(); }
    };

    /// When the sync happens: the commit's time and the time zone offset its message and signature use.
    struct Moment
    {
        std::chrono::sys_seconds utc;
        std::chrono::minutes offset{ 0 };

        static Moment Now(); // the system clock and the current time zone
    };

    /// Outcome of a sync: documents the pull changed (full paths) and whether commits were made and pushed.
    struct SyncResult
    {
        std::vector<path> pulledFiles;
        bool committed = false;
        bool pushed = false;
    };

    /// How the branch and its upstream branch differ, as of the last fetch: commits to push and commits to pull.
    struct Divergence
    {
        size_t ahead = 0;
        size_t behind = 0;

        bool operator==(Divergence const&) const = default;
    };

    /// Why a git step failed, for what the app does next: Offline is retried when the network is back (and with a
    /// growing delay), SignIn waits for new credentials, Other is shown and retried with the delay.
    enum class Failure
    {
        Other,
        Offline,  // libgit2's network errors (no connection, name not resolved, TLS connection broken)
        SignIn,   // the server refused the credentials (or none are stored)
    };

    /// A failed git step: the kind, libgit2's code and either a German message for the user ("Dieser Ordner ist schon
    /// mit Git verbunden.") or a technical one for the log ("git fetch: ... (-1)") - ForUser() says which.
    class SyncError : public Error
    {
    public:
        SyncError(std::string const& message, Failure kind, ErrorCode code, bool forUser);
        Failure Kind() const noexcept { return kind; }
        bool ForUser() const noexcept { return forUser; }

    private:
        Failure kind;
        bool forUser;
    };

    /// The rebase onto the remote's commits conflicted and was aborted (the local commits stay). `paths`: the files
    /// that conflicted, relative to the working directory (git's names); may be empty when libgit2 did not say.
    class SyncConflict : public Error
    {
    public:
        SyncConflict(std::string const& message, std::vector<std::string> paths);
        std::vector<std::string> const& Paths() const noexcept { return paths; }

    private:
        std::vector<std::string> paths;
    };

    namespace GitSync
    {
        /// The working directory of the repository containing `p` (without a trailing separator), or nothing.
        std::optional<path> FindRoot(path const& p);

        /// New, modified, renamed and deleted files of the repository by full path.
        StatusMap GetStatus(path const& root);

        /// Adds the folders below `root` that contain changes: modified when anything in them is modified, renamed or
        /// deleted, otherwise new (only new files in them).
        StatusMap WithFolders(StatusMap const& status, path const& root);

        /// Commits all changes of the working directory ("Sync from <machine> (yyyy-MM-dd HH:mm)"), fetches, rebases
        /// local commits onto the upstream branch (fast-forward when there are none) and pushes; a push the server
        /// refuses because it moved meanwhile starts over (up to four attempts). `credentials` may be empty.
        SyncResult Sync(path const& root, CredentialProvider const& credentials, std::string const& machineName, Moment now);

        /// Only commits (the "Committen" action, the Windows command line's `git add -A && git commit`): everything of
        /// the working directory with `message` (empty: the sync's "Sync from <machine> (...)"); no network. False when
        /// there was nothing to commit. Works without an upstream branch.
        bool Commit(path const& root, std::string const& message, std::string const& machineName, Moment now);

        /// Only uploads (the "Hochladen" action): fetches first; when the server has commits this branch does not, it
        /// pushes nothing and throws (German: pull first) - it never rebases or commits. False when there was nothing to
        /// push.
        bool Push(path const& root, CredentialProvider const& credentials);

        /// Only brings the server's commits in, never uploads and never commits (fast-forward, or rebase of own commits
        /// with a clean working tree).
        SyncResult Pull(path const& root, CredentialProvider const& credentials, Moment now);

        /// Commits ahead of and behind the upstream branch from the local references (no network: "behind" is as of the
        /// last fetch). Nothing when HEAD is unborn, detached or has no upstream branch.
        std::optional<Divergence> GetDivergence(path const& root);

        /// Fetches the remote of HEAD's upstream branch (only remote-tracking references change). False when there is
        /// no upstream branch. `cancelled` is asked during the transfer; yes stops it (SyncError, ECANCELED).
        bool Fetch(path const& root, CredentialProvider const& credentials, std::function<bool()> const& cancelled = {});

        /// What discarding the changes of `item` - a file, or a folder with everything in it (the root: the whole
        /// workspace) - would do. Empty when it has no changes. No network.
        DiscardPlan PlanDiscard(path const& root, path const& item);

        /// Carries out the git part of a plan: the `restore` files get their content of the last commit (HEAD) back, in
        /// the index too (git checkout HEAD -- files; deleted ones come back); the `remove` and `unstage` files are taken
        /// out of the index if they were added there (files on disk stay - moving them to the trash first is the
        /// caller's, as are the copies of the `overwritten` ones).
        void Discard(path const& root, DiscardPlan const& plan);
    }
}
