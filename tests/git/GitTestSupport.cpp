#include "GitTestSupport.h"

#include <gtest/gtest.h>

#include <fstream>
#include <memory>
#include <sstream>

namespace xournal::tests
{
    namespace
    {
        struct Repo
        {
            explicit Repo(path const& root)
            {
                git_libgit2_init();
                EXPECT_EQ(git_repository_open(&repo, root.c_str()), 0);
            }
            ~Repo()
            {
                git_repository_free(repo);
                git_libgit2_shutdown();
            }
            git_commit* Head() const
            {
                git_oid id{};
                EXPECT_EQ(git_reference_name_to_id(&id, repo, "HEAD"), 0);
                git_commit* commit = nullptr;
                EXPECT_EQ(git_commit_lookup(&commit, repo, &id), 0);
                return commit;
            }
            git_repository* repo = nullptr;
        };

        template <typename F>
        void Walk(path const& root, F visit)
        {
            Repo r(root);
            git_revwalk* walk = nullptr;
            ASSERT_EQ(git_revwalk_new(&walk, r.repo), 0);
            git_revwalk_push_head(walk);
            git_oid id{};
            while (git_revwalk_next(&id, walk) == 0)
            {
                git_commit* c = nullptr;
                git_commit_lookup(&c, r.repo, &id);
                visit(c);
                git_commit_free(c);
            }
            git_revwalk_free(walk);
        }
    }

    git::Moment TestMoment()
    {
        // 2026-12-06 09:30 UTC
        return { std::chrono::sys_days(std::chrono::year(2026) / 12 / 6) + std::chrono::hours(9) + std::chrono::minutes(30),
            std::chrono::minutes(60) };
    }

    Server::Server(path const& folder, std::string const& head) : bare(folder / "server.git")
    {
        git_libgit2_init();
        git_repository* repo = nullptr;
        EXPECT_EQ(git_repository_init(&repo, bare.c_str(), 1), 0);
        EXPECT_EQ(git_repository_set_head(repo, head.c_str()), 0);
        git_repository_free(repo);
        git_libgit2_shutdown();
        url = "file://" + bare.string();
    }

    Device::Device(path folder, std::string machineName, std::string userName)
        : root(std::move(folder)), machine(std::move(machineName)), identity{ userName, userName + "@example.org" }
    {
        std::filesystem::create_directories(root);
    }

    void Device::Write(std::string const& name, std::string const& content) const
    {
        std::filesystem::create_directories(File(name).parent_path());
        std::ofstream(File(name), std::ios::binary) << content;
    }

    std::string Device::Read(std::string const& name) const
    {
        std::ifstream in(File(name), std::ios::binary);
        std::stringstream s;
        s << in.rdbuf();
        return s.str();
    }

    void Device::Connect(std::string const& url) const
    {
        git::Workspace::Connect(root, url, identity, {}, machine, TestMoment());
    }

    git::SyncResult Device::Sync() const
    {
        return git::GitSync::Sync(root, {}, machine, TestMoment());
    }

    std::string HeadMessage(path const& root)
    {
        Repo r(root);
        git_commit* c = r.Head();
        std::string message = git_commit_message(c);
        git_commit_free(c);
        return message;
    }

    std::string HeadAuthor(path const& root)
    {
        Repo r(root);
        git_commit* c = r.Head();
        std::string name = git_commit_author(c)->name;
        git_commit_free(c);
        return name;
    }

    size_t CommitCount(path const& root)
    {
        size_t n = 0;
        Walk(root, [&](git_commit*) { n++; });
        return n;
    }

    bool HasMergeCommit(path const& root)
    {
        bool merge = false;
        Walk(root, [&](git_commit* c) { merge = merge || git_commit_parentcount(c) > 1; });
        return merge;
    }

    bool IsMidOperation(path const& root)
    {
        Repo r(root);
        return git_repository_state(r.repo) != GIT_REPOSITORY_STATE_NONE;
    }
}
