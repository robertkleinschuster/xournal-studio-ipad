// Conflicts: the rebase is aborted and the local commit stays (as on Windows), the library shows the conflict, and
// the three answers resolve it.

#include "GitTestSupport.h"

#include "xournal/git/Conflicts.h"
#include "xournal/git/SyncState.h"

#include <gtest/gtest.h>

using namespace xournal;
using namespace xournal::tests;
using git::ItemSync;
using git::Resolution;

namespace
{
    // Both devices changed Analysis.xopp; Windows synced first.
    struct Conflicting
    {
        TempFolder temp;
        Server server{ temp.Path() };
        Device windows{ temp.Path() / "windows" / "Studium", "WINPC", "Robert" };
        Device ipad{ temp.Path() / "ipad" / "Studium", "iPad", "Robert" };

        Conflicting()
        {
            windows.Write("Mathe/Analysis.xopp", "v1");
            windows.Write("Mathe/Andere.xopp", "a");
            windows.Connect(server.url);
            ipad.Connect(server.url);
            windows.Write("Mathe/Analysis.xopp", "v2 from Windows");
            windows.Sync();
            ipad.Write("Mathe/Analysis.xopp", "v2 from the iPad");
        }

        git::SyncResult Resolve(Resolution resolution)
        {
            return git::Conflicts::Resolve(ipad.Root(), resolution, {}, "iPad", TestMoment());
        }
    };
}

TEST(GitConflict, ASyncThatConflictsIsAbortedAndKeepsTheLocalCommit)
{
    Conflicting c;
    try
    {
        c.ipad.Sync();
        FAIL() << "no conflict";
    }
    catch (git::SyncConflict const& conflict)
    {
        EXPECT_EQ(conflict.Paths(), std::vector<std::string>{ "Mathe/Analysis.xopp" });
        EXPECT_STREQ(conflict.what(), "Konflikt in Mathe/Analysis.xopp");
    }
    EXPECT_FALSE(IsMidOperation(c.ipad.Root()));
    EXPECT_EQ(git::GitSync::GetDivergence(c.ipad.Root()), (git::Divergence{ 1, 1 }));
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from the iPad");
    EXPECT_TRUE(git::GitSync::GetStatus(c.ipad.Root()).empty());
}

TEST(GitConflict, TheLibraryShowsTheConflictOnlyWhereItIs)
{
    Conflicting c;
    EXPECT_THROW(c.ipad.Sync(), git::SyncConflict);
    EXPECT_EQ(git::Conflicts::Find(c.ipad.Root()), std::vector<std::string>{ "Mathe/Analysis.xopp" });
    git::WorkspaceState state = git::ReadState(c.ipad.Root());
    EXPECT_EQ(state.Of(c.ipad.File("Mathe/Analysis.xopp")), ItemSync::Conflict);
    EXPECT_EQ(state.Of(c.ipad.File("Mathe")), ItemSync::Conflict);
    EXPECT_EQ(state.Of(c.ipad.Root()), ItemSync::Conflict);
    EXPECT_EQ(state.Of(c.ipad.File("Mathe/Andere.xopp")), ItemSync::Synced);
    EXPECT_FALSE(IsMidOperation(c.ipad.Root())); // finding it changed nothing
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from the iPad");
}

TEST(GitConflict, ChangesToOtherFilesDoNotConflict)
{
    Conflicting c;
    c.ipad.Write("Mathe/Analysis.xopp", "v1"); // back to the common version: only another file changes here
    c.ipad.Write("Mathe/Andere.xopp", "b");
    EXPECT_TRUE(c.ipad.Sync().pushed);
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from Windows");
}

TEST(GitConflict, KeepBothKeepsMineAsACopyNextToTheServersVersion)
{
    Conflicting c;
    EXPECT_THROW(c.ipad.Sync(), git::SyncConflict);
    git::SyncResult result = c.Resolve(Resolution::KeepBoth);
    EXPECT_TRUE(result.pushed);
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from Windows");
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis (Kopie von iPad).xopp"), "v2 from the iPad");
    EXPECT_FALSE(HasMergeCommit(c.ipad.Root()));
    EXPECT_EQ(git::ReadState(c.ipad.Root()).Of(c.ipad.Root()), ItemSync::Synced);

    c.windows.Sync();
    EXPECT_EQ(c.windows.Read("Mathe/Analysis (Kopie von iPad).xopp"), "v2 from the iPad");
}

TEST(GitConflict, KeepMineOverwritesTheServersVersion)
{
    Conflicting c;
    EXPECT_TRUE(c.Resolve(Resolution::KeepMine).pushed);
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from the iPad");
    c.windows.Sync();
    EXPECT_EQ(c.windows.Read("Mathe/Analysis.xopp"), "v2 from the iPad");
}

TEST(GitConflict, TakeServerDropsMine)
{
    Conflicting c;
    c.Resolve(Resolution::TakeServer);
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from Windows");
    EXPECT_FALSE(std::filesystem::exists(c.ipad.File("Mathe/Analysis (Kopie von iPad).xopp")));
    EXPECT_EQ(git::GitSync::GetDivergence(c.ipad.Root()), (git::Divergence{ 0, 0 }));
}

TEST(GitConflict, ADeletionAgainstAChangeKeepsTheChangeWithKeepBoth)
{
    Conflicting c;
    std::filesystem::remove(c.ipad.File("Mathe/Analysis.xopp")); // deleted here, changed on Windows
    EXPECT_THROW(c.ipad.Sync(), git::SyncConflict);
    c.Resolve(Resolution::KeepBoth);
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from Windows");
}

TEST(GitConflict, CopyNamesAreFree)
{
    std::vector<std::string> used{ "A/n (Kopie von iPad).xopp" };
    auto taken = [&](std::string const& name) { return std::ranges::find(used, name) != used.end(); };
    EXPECT_EQ(git::Conflicts::CopyName("A/n.xopp", "iPad", taken), "A/n (Kopie von iPad 2).xopp");
    EXPECT_EQ(git::Conflicts::CopyName("n.xopp", "iPad", taken), "n (Kopie von iPad).xopp");
}

// A workspace synced by hand: resolving a pull's conflict pulls only - the uncommitted work stays uncommitted, nothing
// is uploaded (review 2026-12-10: Resolve committed and pushed even by hand).
TEST(GitConflict, ResolvingByPullingCommitsAndUploadsNothing)
{
    Conflicting c;
    git::GitSync::Commit(c.ipad.Root(), "Meine Fassung", "iPad", TestMoment());
    c.ipad.Write("Mathe/Offen.xopp", "not committed");
    EXPECT_THROW(git::GitSync::Pull(c.ipad.Root(), {}, TestMoment()), git::SyncConflict);
    git::SyncResult result = git::Conflicts::ResolveByPulling(c.ipad.Root(), Resolution::KeepMine, {}, "iPad", TestMoment());
    EXPECT_FALSE(result.committed);
    EXPECT_FALSE(result.pushed);
    EXPECT_FALSE(IsMidOperation(c.ipad.Root()));
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from the iPad");
    EXPECT_EQ(git::GitSync::GetDivergence(c.ipad.Root()), (git::Divergence{ 1, 0 })); // mine on top, not uploaded
    EXPECT_EQ(git::GitSync::GetStatus(c.ipad.Root()).size(), 1u);                     // Offen.xopp still uncommitted
    c.windows.Sync();
    EXPECT_EQ(c.windows.Read("Mathe/Analysis.xopp"), "v2 from Windows");
}

// The app stopped in the middle of a rebase (HEAD detached, the rebase's state on disk): the next step aborts it first,
// so the branch and the files are as before and the step works.
TEST(GitConflict, ARebaseLeftBehindIsAbortedByTheNextStep)
{
    Conflicting c;
    git::GitSync::Commit(c.ipad.Root(), "Meine Fassung", "iPad", TestMoment());
    git::GitSync::Fetch(c.ipad.Root(), {});
    {
        git_libgit2_init();
        git_repository* repo = nullptr;
        ASSERT_EQ(0, git_repository_open(&repo, c.ipad.Root().c_str()));
        git_reference *head = nullptr, *upstream = nullptr;
        ASSERT_EQ(0, git_repository_head(&head, repo));
        ASSERT_EQ(0, git_branch_upstream(&upstream, head));
        git_annotated_commit *branch = nullptr, *onto = nullptr;
        git_annotated_commit_from_ref(&branch, repo, head);
        git_annotated_commit_from_ref(&onto, repo, upstream);
        git_rebase* rebase = nullptr;
        ASSERT_EQ(0, git_rebase_init(&rebase, repo, branch, onto, nullptr, nullptr));
        git_rebase_operation* op = nullptr;
        git_rebase_next(&op, rebase); // conflicts; then the "app" is gone
        git_rebase_free(rebase);
        git_annotated_commit_free(branch);
        git_annotated_commit_free(onto);
        git_reference_free(upstream);
        git_reference_free(head);
        git_repository_free(repo);
        git_libgit2_shutdown();
    }
    ASSERT_TRUE(IsMidOperation(c.ipad.Root()));
    EXPECT_FALSE(git::GitSync::Commit(c.ipad.Root(), "", "iPad", TestMoment())); // recovered: nothing to commit
    EXPECT_FALSE(IsMidOperation(c.ipad.Root()));
    EXPECT_EQ(c.ipad.Read("Mathe/Analysis.xopp"), "v2 from the iPad");
    EXPECT_EQ(git::GitSync::GetDivergence(c.ipad.Root()), (git::Divergence{ 1, 1 }));
}
