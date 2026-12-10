#pragma once

// Workspaces: library folders that are git repositories (docs/git-sync.md). The Windows app opens a project folder
// that git already manages; on the iPad the app sets that up itself - by cloning a remote into an empty folder or by
// connecting a folder with notes to an empty remote - so the result is the same repository layout: one branch with
// an upstream branch on "origin", the notes and PDFs as plain files, no .gitattributes or LFS of the app's own.

#include "xournal/git/GitSync.h"

#include <optional>
#include <string>
#include <vector>

namespace xournal::git
{
    /// Who the commits are by (user.name, user.email in the workspace's config - the Windows app reads them from git's
    /// config the same way).
    struct Identity
    {
        std::string name;
        std::string email;
    };

    namespace Workspace
    {
        /// Makes `folder` a workspace of `url`:
        /// - an empty folder gets a clone of the remote (an empty remote: a first, empty commit on "main", pushed);
        /// - a folder with files: only when the remote has no branches yet - its files are committed and pushed as
        ///   "main"; a remote with branches is refused (German message: clone it into an empty folder instead).
        /// Either way the branch tracks origin's and the identity is written to the workspace's config. A failure
        /// leaves the folder as it was. Refused (German) inside or around another workspace.
        void Connect(path const& folder, std::string const& url, Identity const& identity,
            CredentialProvider const& credentials, std::string const& machineName, Moment now);

        /// user.name and user.email of the workspace (its own config, else git's global one); nothing when unset.
        std::optional<Identity> GetIdentity(path const& root);
        void SetIdentity(path const& root, Identity const& identity);

        /// Whether the app syncs the workspace on its own (launch, foreground, closing a note, background): this
        /// device's choice, kept in the workspace's own config (`xournalstudio.autosync`, never pushed). Off unless set:
        /// then nothing is committed without the user.
        bool GetAutoSync(path const& root);
        void SetAutoSync(path const& root, bool on);

        /// The URL of the remote HEAD's branch tracks (else "origin"'s); nothing when there is none.
        std::optional<std::string> RemoteUrl(path const& root);

        /// The workspaces in a folder tree: every folder with a ".git" in it (not looking inside them, nor into hidden
        /// folders), sorted. `root` itself counts.
        std::vector<path> Find(path const& root);
    }
}
