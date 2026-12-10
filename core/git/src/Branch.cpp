#include "Branch.h"

#include <format>

namespace xournal::git::branch
{
    using namespace git2;

    StatusList Status(git_repository* repo, unsigned int extraFlags)
    {
        git_status_options options = GIT_STATUS_OPTIONS_INIT;
        options.show = GIT_STATUS_SHOW_INDEX_AND_WORKDIR;
        options.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED | GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS | extraFlags;
        git_status_list* list = nullptr;
        Check("status", git_status_list_new(&list, repo, &options));
        return StatusList(list);
    }

    bool IsDirty(git_repository* repo)
    {
        StatusList list = Status(repo, 0);
        return git_status_list_entrycount(list.get()) > 0;
    }

    bool HasTrackedChanges(git_repository* repo)
    {
        StatusList list = Status(repo, 0);
        for (size_t i = 0, n = git_status_list_entrycount(list.get()); i < n; i++)
        {
            if (git_status_byindex(list.get(), i)->status & ~static_cast<unsigned int>(GIT_STATUS_WT_NEW | GIT_STATUS_IGNORED))
            {
                return true;
            }
        }
        return false;
    }

    Signature MakeSignature(git_repository* repo, Moment now)
    {
        git_config* config = nullptr;
        Check("config", git_repository_config_snapshot(&config, repo));
        Config owned(config);
        char const* name = nullptr;
        char const* email = nullptr;
        if (git_config_get_string(&name, config, "user.name") < 0 || git_config_get_string(&email, config, "user.email") < 0)
        {
            Throw("Git-Name und -E-Mail sind nicht eingestellt (user.name, user.email).");
        }
        git_signature* signature = nullptr;
        Check("signature", git_signature_new(&signature, name, email, now.utc.time_since_epoch().count(),
            static_cast<int>(now.offset.count())));
        return Signature(signature);
    }

    std::string CommitMessage(std::string const& machineName, Moment now)
    {
        return std::format("Sync from {} ({:%Y-%m-%d %H:%M})\n", machineName, now.utc + now.offset);
    }

    void CommitAll(git_repository* repo, git_signature const* signature, std::string const& message)
    {
        git_index* rawIndex = nullptr;
        Check("index", git_repository_index(&rawIndex, repo));
        Index index(rawIndex);
        char star[] = "*";
        char* patterns[] = { star };
        git_strarray all{ patterns, 1 };
        Check("stage all", git_index_add_all(index.get(), &all, GIT_INDEX_ADD_DEFAULT, nullptr, nullptr));
        Check("stage deletions", git_index_update_all(index.get(), &all, nullptr, nullptr));
        Check("write index", git_index_write(index.get()));
        git_oid treeId{};
        Check("write tree", git_index_write_tree(&treeId, index.get()));
        git_tree* rawTree = nullptr;
        Check("look up tree", git_tree_lookup(&rawTree, repo, &treeId));
        Tree tree(rawTree);

        Commit parent;
        git_oid headId{};
        int found = git_reference_name_to_id(&headId, repo, "HEAD");
        if (found != GIT_ENOTFOUND)
        {
            Check("HEAD commit", found);
            parent = LookupCommit(repo, &headId);
        }
        git_commit const* parents[] = { parent.get() };
        git_oid commitId{};
        Check("commit", git_commit_create(&commitId, repo, "HEAD", signature, signature, nullptr, message.c_str(),
            tree.get(), parent ? 1 : 0, parent ? parents : nullptr));
    }

    void RequireBranch(git_repository* repo)
    {
        if (git_repository_head_unborn(repo) == 1)
        {
            Throw("In diesem Ordner gibt es noch keinen Commit.");
        }
        if (git_repository_head_detached(repo) == 1)
        {
            Throw("Dieser Ordner steht auf keinem Zweig (losgelöster HEAD). Mit git einen Zweig auschecken, dann "
                "geht es hier weiter.");
        }
    }

    Tracking Track(git_repository* repo)
    {
        Tracking t;
        RequireBranch(repo);
        t.head = Head(repo);
        git_reference* upstream = nullptr;
        int result = git_branch_upstream(&upstream, t.head.get());
        if (result == GIT_ENOTFOUND)
        {
            Throw(std::format("Der Zweig „{}“ hat keinen Upstream-Zweig.", git_reference_shorthand(t.head.get())));
        }
        Check("upstream branch", result);
        t.upstream.reset(upstream);
        git_oid const* local = git_reference_target(t.head.get());
        git_oid const* remote = git_reference_target(t.upstream.get());
        if (!local || !remote)
        {
            ThrowTechnical("git: HEAD or its upstream branch is not a direct reference");
        }
        t.local = *local;
        t.remote = *remote;
        Check("ahead/behind", git_graph_ahead_behind(&t.ahead, &t.behind, repo, &t.local, &t.remote));
        return t;
    }

    bool IsMidRebase(git_repository* repo)
    {
        int state = git_repository_state(repo);
        return state == GIT_REPOSITORY_STATE_REBASE || state == GIT_REPOSITORY_STATE_REBASE_MERGE ||
            state == GIT_REPOSITORY_STATE_REBASE_INTERACTIVE;
    }

    void FastForward(git_repository* repo, Tracking const& t)
    {
        git_object* raw = nullptr;
        Check("look up upstream commit", git_object_lookup(&raw, repo, &t.remote, GIT_OBJECT_COMMIT));
        Object target(raw);
        git_checkout_options checkout = GIT_CHECKOUT_OPTIONS_INIT;
        checkout.checkout_strategy = GIT_CHECKOUT_SAFE;
        // A file changed here (or new here) that the server changed (or added) too: SAFE refuses to overwrite it -
        // said in words, with the files, instead of libgit2's "conflicts prevent checkout".
        std::vector<std::string> blocked;
        checkout.notify_flags = GIT_CHECKOUT_NOTIFY_CONFLICT;
        checkout.notify_payload = &blocked;
        checkout.notify_cb = [](git_checkout_notify_t, char const* file, git_diff_file const*, git_diff_file const*,
                                 git_diff_file const*, void* payload)
        {
            static_cast<std::vector<std::string>*>(payload)->push_back(file);
            return 0;
        };
        int result = git_checkout_tree(repo, target.get(), &checkout);
        if (result == GIT_ECONFLICT && !blocked.empty())
        {
            std::string files;
            for (size_t i = 0; i < blocked.size() && i < 3; ++i) files += (i ? ", " : "") + blocked[i];
            if (blocked.size() > 3) files += std::format(" und {} weitere", blocked.size() - 3);
            Throw(std::format("Holen geht nicht: {} wurde hier geändert und auf dem Server auch. Zuerst committen "
                "(oder die Änderung verwerfen), dann holen - oder synchronisieren.", files));
        }
        Check("fast-forward checkout", result);
        git_reference* moved = nullptr;
        Check("fast-forward", git_reference_set_target(&moved, t.head.get(), &t.remote, "merge: Fast-forward"));
        Reference owned(moved);
    }

    namespace
    {
        Diff DiffFromBase(git_repository* repo, git_oid const& from, git_oid const& to)
        {
            Tree baseTree;
            git_oid base{};
            int found = git_merge_base(&base, repo, &from, &to);
            if (found != GIT_ENOTFOUND)
            {
                Check("merge base", found);
                baseTree = TreeOf(LookupCommit(repo, &base).get());
            }
            Tree toTree = TreeOf(LookupCommit(repo, &to).get());
            git_diff* raw = nullptr;
            Check("diff", git_diff_tree_to_tree(&raw, repo, baseTree.get(), toTree.get(), nullptr));
            return Diff(raw);
        }
    }

    std::vector<path> ChangedFiles(git_repository* repo, path const& root, git_oid const& from, git_oid const& to)
    {
        Diff diff = DiffFromBase(repo, from, to);
        std::vector<path> files;
        for (size_t i = 0, n = git_diff_num_deltas(diff.get()); i < n; i++)
        {
            files.push_back(Under(root, git_diff_get_delta(diff.get(), i)->new_file.path));
        }
        return files;
    }

    std::set<std::string> ChangedGitPaths(git_repository* repo, git_oid const& from, git_oid const& to)
    {
        std::set<std::string> files;
        if (git_oid_equal(&from, &to))
        {
            return files;
        }
        Diff diff = DiffFromBase(repo, from, to);
        for (size_t i = 0, n = git_diff_num_deltas(diff.get()); i < n; i++)
        {
            git_diff_delta const* delta = git_diff_get_delta(diff.get(), i);
            files.insert(delta->new_file.path);
            files.insert(delta->old_file.path);
        }
        return files;
    }
}
