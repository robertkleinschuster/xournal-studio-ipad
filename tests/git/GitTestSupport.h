#pragma once

// The git tests' setting: a bare repository as the server (a file:// remote) and "devices" - workspaces connected to
// it with their own identity and machine name - that sync against it, so every test runs offline and on its own.

#include "TestSupport.h"

#include "xournal/git/GitSync.h"
#include "xournal/git/Workspace.h"

#include <git2.h>

#include <filesystem>
#include <string>

namespace xournal::tests
{
    using std::filesystem::path;

    /// 2026-12-06 10:30 at UTC+1 (as Vienna in winter): "Sync from iPad (2026-12-06 10:30)".
    git::Moment TestMoment();

    /// A bare repository below `folder` (the server), and its file:// URL. Its HEAD names "main", as GitHub's;
    /// `head` other than that: a server made with "git init --bare" before main was the default.
    struct Server
    {
        explicit Server(path const& folder, std::string const& head = "refs/heads/main");
        path bare;
        std::string url;
    };

    class Device
    {
    public:
        Device(path folder, std::string machine, std::string userName);

        path const& Root() const { return root; }
        path File(std::string const& name) const { return root / name; }
        void Write(std::string const& name, std::string const& content) const;
        std::string Read(std::string const& name) const;

        /// Workspace::Connect with this device's identity (no credentials: a file:// remote).
        void Connect(std::string const& url) const;
        git::SyncResult Sync() const;

    private:
        path root;
        std::string machine;
        git::Identity identity;
    };

    /// The message of HEAD's commit in `root`, and its author's name.
    std::string HeadMessage(path const& root);
    std::string HeadAuthor(path const& root);
    /// Commits on HEAD (first-parent walk) and whether any of them is a merge.
    size_t CommitCount(path const& root);
    bool HasMergeCommit(path const& root);
    /// The repository is in the middle of a rebase or merge.
    bool IsMidOperation(path const& root);
}
