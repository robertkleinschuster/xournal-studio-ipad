// GitSync against a local bare repository: setting a workspace up (clone, connect), commit and push, pull, the
// Windows app's commit message and strategy (rebase, no merge commits), offline.

#include "GitTestSupport.h"

#include "xournal/git/GitCredentials.h"
#include "xournal/git/SyncState.h"

#include <gtest/gtest.h>

using namespace xournal;
using namespace xournal::tests;
using git::ItemSync;

namespace
{
    struct Setting
    {
        TempFolder temp;
        Server server{ temp.Path() };
        Device windows{ temp.Path() / "windows" / "Studium", "WINPC", "Robert" };
        Device ipad{ temp.Path() / "ipad" / "Studium", "iPad", "Robert" };

        // The Windows side starts the notebook: a folder with a note and its PDF, connected to the empty server.
        void StartNotebook()
        {
            windows.Write("Mathe/Analysis.xopp", "note v1");
            windows.Write("Mathe/Analysis.pdf", "%PDF");
            windows.Connect(server.url);
        }
    };
}

TEST(GitSync, ConnectingAFolderWithNotesPushesThemAsMain)
{
    Setting s;
    s.StartNotebook();
    EXPECT_EQ(git::GitSync::GetDivergence(s.windows.Root()), (git::Divergence{ 0, 0 }));
    EXPECT_EQ(HeadMessage(s.windows.Root()), "Sync from WINPC (2026-12-06 10:30)\n");
    EXPECT_EQ(HeadAuthor(s.windows.Root()), "Robert");
    EXPECT_EQ(git::Workspace::RemoteUrl(s.windows.Root()), s.server.url);
}

TEST(GitSync, ConnectingAnEmptyFolderClonesTheRemote)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    EXPECT_EQ(s.ipad.Read("Mathe/Analysis.xopp"), "note v1");
    EXPECT_EQ(git::GitSync::GetDivergence(s.ipad.Root()), (git::Divergence{ 0, 0 }));
    ASSERT_TRUE(git::Workspace::GetIdentity(s.ipad.Root()));
    EXPECT_EQ(git::Workspace::GetIdentity(s.ipad.Root())->email, "Robert@example.org");
    git::WorkspaceState state = git::ReadState(s.ipad.Root());
    EXPECT_EQ(state.Of(s.ipad.Root()), ItemSync::Synced);
    EXPECT_EQ(state.Of(s.ipad.File("Mathe/Analysis.xopp")), ItemSync::Synced);
}

TEST(GitSync, AServerWhoseHeadNamesNoBranchGivesItsOnlyBranch)
{
    TempFolder temp;
    Server server(temp.Path(), "refs/heads/master");
    Device windows(temp.Path() / "w", "WINPC", "Robert");
    Device ipad(temp.Path() / "i", "iPad", "Robert");
    windows.Write("a.xopp", "a");
    windows.Connect(server.url); // pushes "main"; the server's HEAD still says "master"
    ipad.Connect(server.url);
    EXPECT_EQ(ipad.Read("a.xopp"), "a");
    EXPECT_EQ(git::GitSync::GetDivergence(ipad.Root()), (git::Divergence{ 0, 0 }));
}

TEST(GitSync, ConnectingAnEmptyFolderToAnEmptyRemoteStartsTheBranch)
{
    Setting s;
    s.ipad.Connect(s.server.url);
    EXPECT_EQ(git::GitSync::GetDivergence(s.ipad.Root()), (git::Divergence{ 0, 0 }));
    s.ipad.Write("Neu.xopp", "x");
    EXPECT_TRUE(s.ipad.Sync().pushed);
    s.windows.Connect(s.server.url);
    EXPECT_EQ(s.windows.Read("Neu.xopp"), "x");
}

TEST(GitSync, AFolderWithNotesIsNotConnectedToARemoteWithBranches)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Write("Eigene.xopp", "mine");
    EXPECT_THROW(s.ipad.Connect(s.server.url), git::SyncError);
    EXPECT_FALSE(std::filesystem::exists(s.ipad.Root() / ".git")); // as it was
    EXPECT_EQ(s.ipad.Read("Eigene.xopp"), "mine");
}

TEST(GitSync, NoWorkspaceInsideAnother)
{
    Setting s;
    s.StartNotebook();
    Device inner(s.windows.Root() / "Mathe" / "Neu", "WINPC", "Robert");
    EXPECT_THROW(inner.Connect(s.server.url), git::SyncError);
    EXPECT_EQ(git::Workspace::Find(s.temp.Path() / "windows"), std::vector<path>{ s.windows.Root() });
}

TEST(GitSync, ChangesArePendingUntilSynced)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    s.ipad.Write("Mathe/Analysis.xopp", "note v2 from the iPad");
    git::WorkspaceState state = git::ReadState(s.ipad.Root());
    EXPECT_EQ(state.Of(s.ipad.File("Mathe/Analysis.xopp")), ItemSync::Pending);
    EXPECT_EQ(state.Of(s.ipad.File("Mathe")), ItemSync::Pending);
    EXPECT_EQ(state.Of(s.ipad.File("Mathe/Analysis.pdf")), ItemSync::Synced);
    EXPECT_EQ(state.Status(true).CountsText(), "1");

    git::SyncResult result = s.ipad.Sync();
    EXPECT_TRUE(result.committed);
    EXPECT_TRUE(result.pushed);
    EXPECT_TRUE(result.pulledFiles.empty());
    EXPECT_EQ(HeadMessage(s.ipad.Root()), "Sync from iPad (2026-12-06 10:30)\n");
    EXPECT_EQ(git::ReadState(s.ipad.Root()).Of(s.ipad.Root()), ItemSync::Synced);
}

TEST(GitSync, CommittedButNotPushedIsPending)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    s.ipad.Write("Mathe/Analysis.xopp", "v2");
    std::string savedUrl = s.server.url;
    std::filesystem::rename(s.server.bare, s.temp.Path() / "away.git"); // the server is gone
    EXPECT_THROW(s.ipad.Sync(), git::SyncError);                         // committed, not pushed
    git::WorkspaceState state = git::ReadState(s.ipad.Root());
    EXPECT_TRUE(state.changes.empty());
    EXPECT_EQ(state.divergence, (git::Divergence{ 1, 0 }));
    EXPECT_EQ(state.Of(s.ipad.File("Mathe/Analysis.xopp")), ItemSync::Pending);
    EXPECT_EQ(state.Of(s.ipad.File("Mathe/Analysis.pdf")), ItemSync::Synced);
    EXPECT_EQ(state.Status(true).CountsText(), "↑1");

    std::filesystem::rename(s.temp.Path() / "away.git", s.server.bare); // back: the next sync uploads it
    git::SyncResult result = s.ipad.Sync();
    EXPECT_FALSE(result.committed);
    EXPECT_TRUE(result.pushed);
}

TEST(GitSync, PullBringsTheOtherDevicesChangeByFastForward)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    s.windows.Write("Mathe/Analysis.xopp", "note v2 from Windows");
    s.windows.Sync();

    git::SyncResult result = s.ipad.Sync();
    EXPECT_FALSE(result.committed);
    EXPECT_FALSE(result.pushed);
    ASSERT_EQ(result.pulledFiles.size(), 1u);
    EXPECT_EQ(result.pulledFiles[0], s.ipad.File("Mathe/Analysis.xopp"));
    EXPECT_EQ(s.ipad.Read("Mathe/Analysis.xopp"), "note v2 from Windows");
}

TEST(GitSync, IncomingChangesArePendingAfterAFetch)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    s.windows.Write("Mathe/Analysis.xopp", "v2");
    s.windows.Sync();
    EXPECT_TRUE(git::GitSync::Fetch(s.ipad.Root(), {}));
    git::WorkspaceState state = git::ReadState(s.ipad.Root());
    EXPECT_EQ(state.Of(s.ipad.File("Mathe/Analysis.xopp")), ItemSync::Pending);
    EXPECT_EQ(state.Status(true).CountsText(), "↓1");
    EXPECT_EQ(state.Status(true).Details(), "1 Commit zu holen");
    EXPECT_EQ(s.ipad.Read("Mathe/Analysis.xopp"), "note v1"); // a fetch never touches the files
}

TEST(GitSync, OwnCommitsAreRebasedOntoTheOthersWithoutMergeCommits)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    s.windows.Write("Mathe/Analysis.xopp", "v2 from Windows");
    s.windows.Sync();
    s.ipad.Write("Physik/Mechanik.xopp", "new on the iPad");

    git::SyncResult result = s.ipad.Sync();
    EXPECT_TRUE(result.committed);
    EXPECT_TRUE(result.pushed);
    ASSERT_EQ(result.pulledFiles.size(), 1u);
    EXPECT_FALSE(HasMergeCommit(s.ipad.Root()));
    EXPECT_EQ(CommitCount(s.ipad.Root()), 3u);
    EXPECT_EQ(s.ipad.Read("Mathe/Analysis.xopp"), "v2 from Windows");

    s.windows.Sync();
    EXPECT_EQ(s.windows.Read("Physik/Mechanik.xopp"), "new on the iPad");
}

TEST(GitSync, PullOnlyNeverCommits)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    s.windows.Write("Mathe/Neu.xopp", "n");
    s.windows.Sync();
    s.ipad.Write("Mathe/Lokal.xopp", "untracked stays");
    git::SyncResult result = git::GitSync::Pull(s.ipad.Root(), {}, TestMoment());
    EXPECT_FALSE(result.committed);
    EXPECT_EQ(s.ipad.Read("Mathe/Neu.xopp"), "n");
    EXPECT_EQ(git::GitSync::GetStatus(s.ipad.Root()).size(), 1u);
}

TEST(GitSync, CommitOnlyCommitsWithTheUsersMessageAndNeverTalksToTheServer)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    EXPECT_FALSE(git::GitSync::Commit(s.ipad.Root(), "Kapitel 3", "iPad", TestMoment())); // nothing to commit
    s.ipad.Write("Mathe/Analysis.xopp", "v2");
    s.ipad.Write("Mathe/Neu.xopp", "n");
    EXPECT_TRUE(git::GitSync::Commit(s.ipad.Root(), "Kapitel 3", "iPad", TestMoment()));
    EXPECT_EQ(HeadMessage(s.ipad.Root()), "Kapitel 3\n");
    EXPECT_TRUE(git::GitSync::GetStatus(s.ipad.Root()).empty());
    EXPECT_EQ(git::GitSync::GetDivergence(s.ipad.Root()), (git::Divergence{ 1, 0 })); // not pushed
    s.ipad.Write("Mathe/Neu.xopp", "n2");
    EXPECT_TRUE(git::GitSync::Commit(s.ipad.Root(), "", "iPad", TestMoment())); // empty: the sync's message
    EXPECT_EQ(HeadMessage(s.ipad.Root()), "Sync from iPad (2026-12-06 10:30)\n");
}

TEST(GitSync, PushUploadsOnlyCommitsAndRefusesWhenTheServerMoved)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    EXPECT_FALSE(git::GitSync::Push(s.ipad.Root(), {})); // nothing to push
    s.ipad.Write("Mathe/Neu.xopp", "n");
    git::GitSync::Commit(s.ipad.Root(), "Neu", "iPad", TestMoment());
    s.ipad.Write("Mathe/Offen.xopp", "not committed");
    EXPECT_TRUE(git::GitSync::Push(s.ipad.Root(), {}));
    EXPECT_EQ(git::GitSync::GetDivergence(s.ipad.Root()), (git::Divergence{ 0, 0 }));
    EXPECT_EQ(git::GitSync::GetStatus(s.ipad.Root()).size(), 1u); // the uncommitted file stays uncommitted
    s.windows.Sync();
    EXPECT_EQ(s.windows.Read("Mathe/Neu.xopp"), "n");
    EXPECT_FALSE(std::filesystem::exists(s.windows.File("Mathe/Offen.xopp")));

    // the other device pushed meanwhile: nothing is uploaded, nothing rebased
    s.windows.Write("Mathe/Windows.xopp", "w");
    s.windows.Sync();
    s.ipad.Write("Mathe/Neu.xopp", "n2");
    git::GitSync::Commit(s.ipad.Root(), "Neu 2", "iPad", TestMoment());
    EXPECT_THROW(git::GitSync::Push(s.ipad.Root(), {}), git::SyncError);
    EXPECT_EQ(git::GitSync::GetDivergence(s.ipad.Root()), (git::Divergence{ 1, 1 }));
    EXPECT_FALSE(std::filesystem::exists(s.ipad.File("Mathe/Windows.xopp")));
}

TEST(GitSync, AutoSyncIsOffUntilTheDeviceTurnsItOn)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    EXPECT_FALSE(git::Workspace::GetAutoSync(s.ipad.Root()));
    git::Workspace::SetAutoSync(s.ipad.Root(), true);
    EXPECT_TRUE(git::Workspace::GetAutoSync(s.ipad.Root()));
    git::Workspace::SetAutoSync(s.ipad.Root(), false);
    EXPECT_FALSE(git::Workspace::GetAutoSync(s.ipad.Root()));
    EXPECT_TRUE(git::GitSync::GetStatus(s.ipad.Root()).empty()); // the setting is not a change to sync
}

TEST(GitSync, DeletionsAreSynced)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    std::filesystem::remove(s.ipad.File("Mathe/Analysis.pdf"));
    EXPECT_EQ(git::GitSync::GetStatus(s.ipad.Root()).begin()->second, git::FileState::Deleted);
    s.ipad.Sync();
    s.windows.Sync();
    EXPECT_FALSE(std::filesystem::exists(s.windows.File("Mathe/Analysis.pdf")));
}

TEST(GitSync, AnUnreachableServerIsOffline)
{
    Setting s;
    s.ipad.Write("Notiz.xopp", "x");
    try
    {
        // Nothing listens on the discard port: the connection is refused, as with no network.
        s.ipad.Connect("http://127.0.0.1:9/notes.git");
        FAIL() << "connected";
    }
    catch (git::SyncError const& e)
    {
        EXPECT_EQ(e.Kind(), git::Failure::Offline) << e.what();
    }
    EXPECT_FALSE(std::filesystem::exists(s.ipad.Root() / ".git"));
}

TEST(GitSync, WithFoldersMarksTheFoldersOfChanges)
{
    git::StatusMap files{ { "/r/A/x.xopp", git::FileState::New }, { "/r/A/B/y.xopp", git::FileState::Deleted } };
    git::StatusMap all = git::GitSync::WithFolders(files, "/r");
    EXPECT_EQ(all.at("/r/A"), git::FileState::Modified);
    EXPECT_EQ(all.at("/r/A/B"), git::FileState::Modified);
    EXPECT_FALSE(all.contains("/r"));
}

TEST(GitCredentials, TargetsAreGitForWindowsNames)
{
    using git::GitCredentials::Targets;
    // the repository's own first (each workspace its own token), then the Windows app's host names
    EXPECT_EQ(Targets("https://github.com/robert/notes.git", ""),
        (std::vector<std::string>{ "git:https://github.com/robert/notes", "git:https://github.com" }));
    EXPECT_EQ(Targets("https://robert@GitHub.com:443/notes.git", "robert"),
        (std::vector<std::string>{ "git:https://github.com/notes", "git:https://robert@github.com", "git:https://github.com" }));
    EXPECT_EQ(Targets("https://git.example.org:8443/x/", ""),
        (std::vector<std::string>{ "git:https://git.example.org:8443/x", "git:https://git.example.org:8443" }));
    EXPECT_EQ(Targets("https://github.com", ""), std::vector<std::string>{ "git:https://github.com" });
    EXPECT_EQ(git::GitCredentials::RepositoryTarget("https://github.com/robert/other.git"), "git:https://github.com/robert/other");
    EXPECT_EQ(git::GitCredentials::Host("https://user:pw@github.com/a/b.git"), "github.com");
    EXPECT_THROW(Targets("github.com/robert/notes", ""), git::SyncError);
}

TEST(SyncStatus, TextsAreTheWindowsAppsTexts)
{
    git::SyncStatus status;
    status.repository = true;
    status.changedFiles = 3;
    status.divergence = git::Divergence{ 1, 2 };
    EXPECT_EQ(status.CountsText(), "3  ↑1  ↓2");
    EXPECT_EQ(status.Details(), "3 geänderte Dateien\n1 Commit zu senden\n2 Commits zu holen");
    status.remoteKnown = false;
    EXPECT_EQ(status.CountsText(), "3  ↑1  ↓?");
    EXPECT_EQ((git::SyncStatus{ true, 0, git::Divergence{} }.Details()), "Alles synchronisiert.");
}

// Pulling by hand with a note changed here that the server changed too: refused in words, naming the note (review
// 2026-12-10: it was only "Git-Aktion fehlgeschlagen").
TEST(GitSync, APullOverALocalChangeSaysWhichFile)
{
    Setting s;
    s.StartNotebook();
    s.ipad.Connect(s.server.url);
    s.windows.Write("Mathe/Analysis.xopp", "from Windows");
    s.windows.Sync();
    s.ipad.Write("Mathe/Analysis.xopp", "edited here");
    try
    {
        git::GitSync::Pull(s.ipad.Root(), {}, TestMoment());
        FAIL() << "pulled over the local change";
    }
    catch (git::SyncError const& e)
    {
        EXPECT_TRUE(e.ForUser());
        EXPECT_NE(std::string(e.what()).find("Mathe/Analysis.xopp"), std::string::npos) << e.what();
    }
    EXPECT_EQ(s.ipad.Read("Mathe/Analysis.xopp"), "edited here");
}
