#pragma once

// What the library shows about a workspace and each item in it (docs/git-sync.md "Status"): synchronisiert,
// ausstehend or Konflikt - read from the repository alone (no network; the server's side is as of the last fetch).
// Plus the Windows app's sync button texts (SyncStatus: "3  ↑1  ↓2" and the same in words).

#include "xournal/git/GitSync.h"

#include <optional>
#include <set>
#include <string>

namespace xournal::git
{
    enum class ItemSync
    {
        Synced,   // nothing to commit, send or fetch
        Pending,  // changed here and not yet uploaded, or changed on the server and not yet here
        Conflict, // a sync would conflict on it (Conflicts::Find)
    };

    /// The sync button's texts, as the Windows app's SyncStatus (German).
    struct SyncStatus
    {
        bool repository = false;               // false: not a git repository or not readable
        size_t changedFiles = 0;               // files a sync would commit (new, modified, deleted, renamed)
        std::optional<Divergence> divergence;  // nothing: no upstream branch
        bool remoteKnown = true;               // false: the last fetch failed - what the server has is unknown

        /// Pending changes, outgoing and incoming commits ("3  ↑1  ↓2"). Empty when there is nothing pending.
        std::string CountsText() const;

        /// The same in words, one fact per line ("3 geänderte Dateien", "1 Commit zu senden", "2 Commits zu holen",
        /// "Stand des Servers unbekannt (Abruf fehlgeschlagen).") or "Alles synchronisiert.".
        std::string Details() const;
    };

    struct WorkspaceState
    {
        path root;
        std::optional<Divergence> divergence; // nothing: no upstream branch
        StatusMap changes;                    // uncommitted files (GetStatus), full paths
        std::set<std::string> outgoing;       // files of the commits to send, full paths
        std::set<std::string> incoming;       // files of the commits to fetch (as of the last fetch), full paths
        std::set<std::string> conflicts;      // files a sync would conflict on, full paths

        /// A file's or folder's state (a folder: the strongest of the files in it; the root: also pending without an
        /// upstream branch).
        ItemSync Of(path const& item) const;

        SyncStatus Status(bool remoteKnown) const;
    };

    /// Reads a workspace's state (no network).
    WorkspaceState ReadState(path const& root);
}
