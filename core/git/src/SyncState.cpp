#include "xournal/git/SyncState.h"

#include "xournal/git/Conflicts.h"

#include "Branch.h"
#include "LibGit2.h"

#include <algorithm>
#include <format>

namespace xournal::git
{
    using namespace git2;

    namespace
    {
        // "1 Commit zu senden", "2 Commits zu senden"; `rest` may be empty.
        std::string Count(size_t n, std::string_view one, std::string_view many, std::string_view rest)
        {
            std::string text = std::format("{} {}", n, n == 1 ? one : many);
            return rest.empty() ? text : text + " " + std::string(rest);
        }

        path Normal(path const& p)
        {
            path n = p.lexically_normal();
            return n.has_filename() ? n : n.parent_path();
        }

        bool IsAtOrBelow(path const& p, path const& folder)
        {
            auto [end, _] = std::mismatch(folder.begin(), folder.end(), p.begin(), p.end());
            return end == folder.end();
        }

        template <typename Paths>
        bool AnyAtOrBelow(Paths const& paths, path const& item)
        {
            for (auto const& p : paths)
            {
                if (IsAtOrBelow(path(p), item)) return true;
            }
            return false;
        }
    }

    std::string SyncStatus::CountsText() const
    {
        if (!repository)
        {
            return {};
        }
        std::string pending;
        if (changedFiles > 0)
        {
            pending += std::format("  {}", changedFiles);
        }
        if (divergence && divergence->ahead > 0)
        {
            pending += std::format("  ↑{}", divergence->ahead);
        }
        if (divergence && !remoteKnown)
        {
            pending += "  ↓?";
        }
        else if (divergence && divergence->behind > 0)
        {
            pending += std::format("  ↓{}", divergence->behind);
        }
        return pending.empty() ? pending : pending.substr(2);
    }

    std::string SyncStatus::Details() const
    {
        if (!repository)
        {
            return "Kein Git-Repository: Synchronisieren braucht einen Ordner mit Git.";
        }
        std::string lines;
        auto add = [&lines](std::string const& line) { lines += (lines.empty() ? "" : "\n") + line; };
        if (changedFiles > 0)
        {
            add(Count(changedFiles, "geänderte Datei", "geänderte Dateien", ""));
        }
        if (!divergence)
        {
            add("Kein Upstream-Zweig: es gibt nichts zu senden oder zu holen.");
            return lines;
        }
        if (divergence->ahead > 0)
        {
            add(Count(divergence->ahead, "Commit", "Commits", "zu senden"));
        }
        if (!remoteKnown)
        {
            add("Stand des Servers unbekannt (Abruf fehlgeschlagen).");
        }
        else if (divergence->behind > 0)
        {
            add(Count(divergence->behind, "Commit", "Commits", "zu holen"));
        }
        return lines.empty() ? "Alles synchronisiert." : lines;
    }

    ItemSync WorkspaceState::Of(path const& item) const
    {
        path p = Normal(item);
        if (AnyAtOrBelow(conflicts, p))
        {
            return ItemSync::Conflict;
        }
        bool isRoot = p == Normal(root);
        if ((isRoot && !divergence) || AnyAtOrBelow(outgoing, p) || AnyAtOrBelow(incoming, p))
        {
            return ItemSync::Pending;
        }
        for (auto const& [file, state] : changes)
        {
            if (IsAtOrBelow(path(file), p)) return ItemSync::Pending;
        }
        return ItemSync::Synced;
    }

    SyncStatus WorkspaceState::Status(bool remoteKnown) const
    {
        SyncStatus status;
        status.repository = true;
        status.changedFiles = changes.size();
        status.divergence = divergence;
        status.remoteKnown = remoteKnown;
        return status;
    }

    WorkspaceState ReadState(path const& root)
    {
        WorkspaceState state;
        state.root = Normal(root);
        state.changes = GitSync::GetStatus(root);
        state.divergence = GitSync::GetDivergence(root);
        if (!state.divergence || (state.divergence->ahead == 0 && state.divergence->behind == 0))
        {
            return state;
        }
        Library library;
        Repository repo = Open(root);
        branch::Tracking t = branch::Track(repo.get());
        for (std::string const& p : branch::ChangedGitPaths(repo.get(), t.remote, t.local))
        {
            state.outgoing.insert(Under(state.root, p).string());
        }
        for (std::string const& p : branch::ChangedGitPaths(repo.get(), t.local, t.remote))
        {
            state.incoming.insert(Under(state.root, p).string());
        }
        for (std::string const& p : Conflicts::Find(root))
        {
            state.conflicts.insert(Under(state.root, p).string());
        }
        return state;
    }
}
