// "Änderungen verwerfen" (GitSync::PlanDiscard / Discard): the Windows app's tests (tests/services/GitTests.cpp,
// Discard*), on the iPad's case-sensitive paths.

#include "GitTestSupport.h"

#include <gtest/gtest.h>

#include <algorithm>

using namespace xournal;
using namespace xournal::tests;
using git::DiscardPlan;
using git::FileState;
using git::GitSync::Discard;
using git::GitSync::GetStatus;
using git::GitSync::PlanDiscard;

namespace
{
    struct Setting
    {
        TempFolder temp;
        Server server{ temp.Path() };
        Device ipad{ temp.Path() / "ipad" / "Studium", "iPad", "Robert" };

        // A workspace with start.xopp committed and pushed.
        Setting()
        {
            ipad.Write("start.xopp", "start");
            ipad.Connect(server.url);
        }
        path const& Root() const { return ipad.Root(); }
        path File(std::string const& name) const { return ipad.File(name); }
    };

    void WithIndex(path const& root, std::function<void(git_index*)> const& change)
    {
        git_repository* repo = nullptr;
        ASSERT_EQ(0, git_repository_open(&repo, root.c_str()));
        git_index* index = nullptr;
        ASSERT_EQ(0, git_repository_index(&index, repo));
        change(index);
        ASSERT_EQ(0, git_index_write(index));
        git_index_free(index);
        git_repository_free(repo);
    }

    void Stage(path const& root, char const* relative)
    {
        WithIndex(root, [&](git_index* index) { ASSERT_EQ(0, git_index_add_bypath(index, relative)); });
    }

    std::vector<path> Sorted(std::vector<path> v)
    {
        std::ranges::sort(v);
        return v;
    }
}

TEST(GitDiscard, OneFileGetsItsCommittedContentBack)
{
    Setting s;
    s.ipad.Write("start.xopp", "changed");
    s.ipad.Write("other.xopp", "new");
    Stage(s.Root(), "start.xopp"); // staged changes go too

    DiscardPlan plan = PlanDiscard(s.Root(), s.File("start.xopp"));
    EXPECT_EQ(std::vector<path>{ s.File("start.xopp") }, plan.restore);
    EXPECT_EQ(std::vector<path>{ s.File("start.xopp") }, plan.overwritten);
    EXPECT_TRUE(plan.remove.empty());
    Discard(s.Root(), plan);

    EXPECT_EQ("start", s.ipad.Read("start.xopp"));
    EXPECT_EQ("new", s.ipad.Read("other.xopp")); // nothing else touched
    EXPECT_FALSE(GetStatus(s.Root()).contains(s.File("start.xopp").string()));
    // A file the last commit does not have has nothing to go back to: it is to be removed (by the app).
    plan = PlanDiscard(s.Root(), s.File("other.xopp"));
    EXPECT_TRUE(plan.restore.empty());
    EXPECT_EQ(std::vector<path>{ s.File("other.xopp") }, plan.remove);
    Discard(s.Root(), plan);
    EXPECT_TRUE(std::filesystem::exists(s.File("other.xopp"))); // the git part leaves the file alone
    EXPECT_TRUE(PlanDiscard(s.Root(), s.File("nothing.xopp")).Empty());
}

TEST(GitDiscard, DeletedFilesComeBack)
{
    Setting s;
    s.ipad.Write("UE/blatt.xopp", "blatt");
    s.ipad.Write("UE/weg.xopp", "weg");
    s.ipad.Sync();
    std::filesystem::remove(s.File("UE/weg.xopp"));   // deleted in the working tree
    std::filesystem::remove(s.File("start.xopp"));    // and one staged as deleted
    WithIndex(s.Root(), [](git_index* index) { ASSERT_EQ(0, git_index_remove_bypath(index, "start.xopp")); });
    EXPECT_EQ(FileState::Deleted, GetStatus(s.Root()).at(s.File("UE/weg.xopp").string()));

    DiscardPlan plan = PlanDiscard(s.Root(), s.File("UE/weg.xopp"));
    EXPECT_TRUE(plan.overwritten.empty()); // not on disk: nothing to keep a copy of
    Discard(s.Root(), plan);
    Discard(s.Root(), PlanDiscard(s.Root(), s.File("start.xopp")));

    EXPECT_EQ("weg", s.ipad.Read("UE/weg.xopp"));
    EXPECT_EQ("start", s.ipad.Read("start.xopp"));
    EXPECT_TRUE(GetStatus(s.Root()).empty());
}

TEST(GitDiscard, AFolderCoversEverythingInItAndNothingBeside)
{
    Setting s;
    s.ipad.Write("UE/blatt.xopp", "blatt");
    s.ipad.Write("UE/Teil/weg.xopp", "weg");
    s.ipad.Sync();
    s.ipad.Write("UE/blatt.xopp", "changed");
    std::filesystem::remove(s.File("UE/Teil/weg.xopp"));
    s.ipad.Write("UE/neu.xopp", "new");
    s.ipad.Write("UE/added.xopp", "added");
    Stage(s.Root(), "UE/added.xopp");
    s.ipad.Write("start.xopp", "outside");                   // not in the folder
    s.ipad.Write("UEbung.xopp", "a sibling whose name starts like the folder");

    DiscardPlan plan = PlanDiscard(s.Root(), s.File("UE"));
    EXPECT_EQ(Sorted({ s.File("UE/Teil/weg.xopp"), s.File("UE/blatt.xopp") }), Sorted(plan.restore));
    EXPECT_EQ(Sorted({ s.File("UE/added.xopp"), s.File("UE/neu.xopp") }), Sorted(plan.remove));
    EXPECT_EQ(std::vector<path>{ s.File("UE/blatt.xopp") }, plan.overwritten); // the deleted one is not on disk
    EXPECT_TRUE(plan.unstage.empty());
    EXPECT_TRUE(PlanDiscard(s.Root(), s.File("ue")).Empty()); // the iPad's names are case-sensitive

    Discard(s.Root(), plan);

    EXPECT_EQ("blatt", s.ipad.Read("UE/blatt.xopp"));
    EXPECT_EQ("weg", s.ipad.Read("UE/Teil/weg.xopp"));
    EXPECT_EQ("outside", s.ipad.Read("start.xopp"));
    git::StatusMap status = GetStatus(s.Root());
    EXPECT_EQ(FileState::New, status.at(s.File("UE/added.xopp").string())); // unstaged: untracked now
    EXPECT_EQ(FileState::New, status.at(s.File("UE/neu.xopp").string()));
    EXPECT_EQ(4u, status.size());
}

TEST(GitDiscard, TheWholeWorkspace)
{
    Setting s;
    s.ipad.Write("start.xopp", "changed");
    s.ipad.Write("Mathe/neu.xopp", "new");

    DiscardPlan plan = PlanDiscard(s.Root(), s.Root());
    EXPECT_EQ(std::vector<path>{ s.File("start.xopp") }, plan.restore);
    EXPECT_EQ(std::vector<path>{ s.File("Mathe/neu.xopp") }, plan.remove);
    Discard(s.Root(), plan);
    std::filesystem::remove(s.File("Mathe/neu.xopp")); // the app's part: into its trash
    EXPECT_EQ("start", s.ipad.Read("start.xopp"));
    EXPECT_TRUE(GetStatus(s.Root()).empty());
    EXPECT_TRUE(PlanDiscard(s.Root(), s.Root()).Empty());
}

TEST(GitDiscard, AStagedFileDeletedOnDiskIsOnlyUnstaged)
{
    Setting s;
    s.ipad.Write("added.xopp", "added");
    Stage(s.Root(), "added.xopp");
    std::filesystem::remove(s.File("added.xopp"));

    DiscardPlan plan = PlanDiscard(s.Root(), s.Root());
    EXPECT_TRUE(plan.remove.empty()); // nothing on disk to move to the trash
    EXPECT_EQ(std::vector<path>{ s.File("added.xopp") }, plan.unstage);
    Discard(s.Root(), plan);

    EXPECT_TRUE(GetStatus(s.Root()).empty());
}

TEST(GitDiscard, ARenameRestoresTheOldPath)
{
    Setting s;
    std::filesystem::rename(s.File("start.xopp"), s.File("neu.xopp")); // renamed and staged, as git mv does
    WithIndex(s.Root(), [](git_index* index) {
        ASSERT_EQ(0, git_index_remove_bypath(index, "start.xopp"));
        ASSERT_EQ(0, git_index_add_bypath(index, "neu.xopp"));
    });
    ASSERT_EQ(FileState::Renamed, GetStatus(s.Root()).at(s.File("neu.xopp").string()));

    DiscardPlan plan = PlanDiscard(s.Root(), s.File("neu.xopp"));
    EXPECT_EQ(std::vector<path>{ s.File("start.xopp") }, plan.restore);
    EXPECT_TRUE(plan.overwritten.empty());
    EXPECT_EQ(std::vector<path>{ s.File("neu.xopp") }, plan.remove);
    Discard(s.Root(), plan);

    EXPECT_EQ("start", s.ipad.Read("start.xopp"));
    git::StatusMap status = GetStatus(s.Root());
    EXPECT_EQ(1u, status.size()); // the new name is untracked now; the app moves it to its trash
    EXPECT_EQ(FileState::New, status.at(s.File("neu.xopp").string()));
}
