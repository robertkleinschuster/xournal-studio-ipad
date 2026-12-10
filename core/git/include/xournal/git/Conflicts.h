#pragma once

// Conflicts of a workspace and their resolution (docs/git-sync.md "Conflicts"). The sync is the Windows app's: a
// rebase that conflicts is aborted, the local commits stay, nothing is pushed. On Windows the user then resolves with
// git; the iPad has no git at hand, so the app offers the Windows app's three answers to "the document was changed on
// another device" (SyncController::ResolvePulledDocument) for the conflicting files:
//   TakeServer - "Neu laden (meine verwerfen)": the server's version; mine stays in the history,
//   KeepBoth   - "Meine als Kopie speichern": the server's version, mine next to it as a copy,
//   KeepMine   - "Meine behalten": mine over the server's; the server's stays in the history.
// The resolution is a sync whose rebase answers each conflict that way; then it pushes as usual. In a workspace synced
// by hand it is a pull that answers them so (ResolveByPulling): nothing is committed or pushed along.

#include "xournal/git/GitSync.h"

#include <functional>
#include <string>
#include <vector>

namespace xournal::git
{
    enum class Resolution
    {
        TakeServer,
        KeepBoth,
        KeepMine,
    };

    namespace Conflicts
    {
        /// The files (git's names) a sync would conflict on, as of the last fetch: the rebase of the local commits onto
        /// the upstream branch, done in memory - nothing changes. Empty without an upstream branch or when not both
        /// ahead and behind.
        std::vector<std::string> Find(path const& root);

        /// Syncs, answering every rebase conflict with `resolution` (GitSync::Sync otherwise).
        SyncResult Resolve(path const& root, Resolution resolution, CredentialProvider const& credentials,
            std::string const& machineName, Moment now);

        /// Pulls (GitSync::Pull: nothing committed, nothing pushed - a workspace synced by hand), answering every
        /// rebase conflict with `resolution`; uncommitted changes refuse as Pull does.
        SyncResult ResolveByPulling(path const& root, Resolution resolution, CredentialProvider const& credentials,
            std::string const& machineName, Moment now);

        /// The name of the copy KeepBoth keeps mine under, next to the file (git's names): "Mappe/Mathe.xopp" ->
        /// "Mappe/Mathe (Kopie von iPad).xopp", then "... (Kopie von iPad 2).xopp" while `taken` says the name is used.
        std::string CopyName(std::string const& gitPath, std::string const& machineName,
            std::function<bool(std::string const&)> const& taken);
    }
}
