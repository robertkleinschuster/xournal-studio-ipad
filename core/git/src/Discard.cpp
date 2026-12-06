// "Änderungen verwerfen": which files of a file or folder go back to the last commit and which are new, and the git part
// of it (checkout from HEAD, new files out of the index) - the Windows app's services/git/src/Discard.cpp, step for
// step, with the iPad's case-sensitive paths (docs/git-sync.md "Änderungen verwerfen").

#include "xournal/git/GitSync.h"

#include "Branch.h"
#include "LibGit2.h"

#include <algorithm>
#include <format>
#include <system_error>

namespace xournal::git
{
    using namespace git2;

    namespace
    {
        bool AtOrBelow(path const& p, path const& item)
        {
            path a = p.lexically_normal(), b = item.lexically_normal();
            if (!b.has_filename()) b = b.parent_path();
            auto [end, _] = std::mismatch(b.begin(), b.end(), a.begin(), a.end());
            return end == b.end();
        }

        void AddOnce(std::vector<path>& list, path const& file)
        {
            if (std::ranges::find(list, file) == list.end())
            {
                list.push_back(file);
            }
        }

        // git's name of a file below the caller's root (relative to it: libgit2's working directory may name the same
        // folder differently - "/private/var/..." for "/var/...").
        std::string RelativeName(path const& root, path const& file)
        {
            return file.lexically_normal().lexically_relative(root.lexically_normal()).generic_string();
        }

        bool IsFile(path const& p)
        {
            std::error_code ec;
            return std::filesystem::is_regular_file(p, ec);
        }
    }

    DiscardPlan GitSync::PlanDiscard(path const& root, path const& item)
    {
        Library library;
        Repository repo = Open(root);
        // Renames in the index as GetStatus shows them: one entry with the old and the new path.
        StatusList list = branch::Status(repo.get(), GIT_STATUS_OPT_RENAMES_HEAD_TO_INDEX);
        DiscardPlan plan;
        for (size_t i = 0, n = git_status_list_entrycount(list.get()); i < n; i++)
        {
            git_status_entry const* entry = git_status_byindex(list.get(), i);
            unsigned int s = entry->status;
            git_diff_delta const* delta = entry->head_to_index ? entry->head_to_index : entry->index_to_workdir;
            if (!delta || s == GIT_STATUS_CURRENT || (s & GIT_STATUS_IGNORED))
            {
                continue;
            }
            path file = Under(root, delta->new_file.path);
            bool onDisk = (s & GIT_STATUS_WT_DELETED) == 0;
            if (s & GIT_STATUS_INDEX_RENAMED)
            {
                // The old path comes back, the new one goes - also when only one of them lies in `item`.
                path old = Under(root, entry->head_to_index->old_file.path);
                if (!AtOrBelow(file, item) && !AtOrBelow(old, item))
                {
                    continue;
                }
                AddOnce(plan.restore, old);
                if (IsFile(old)) AddOnce(plan.overwritten, old); // e.g. a new file written at the old name
                AddOnce(onDisk ? plan.remove : plan.unstage, file);
                continue;
            }
            if (!AtOrBelow(file, item))
            {
                continue;
            }
            // Not in HEAD: added to the index only, or untracked (unless it is a file the index has as deleted).
            bool inHead = (s & GIT_STATUS_INDEX_NEW) == 0 && ((s & GIT_STATUS_WT_NEW) == 0 || (s & GIT_STATUS_INDEX_DELETED) != 0);
            if (inHead)
            {
                AddOnce(plan.restore, file);
                if (onDisk && IsFile(file)) AddOnce(plan.overwritten, file);
            }
            else
            {
                AddOnce(onDisk ? plan.remove : plan.unstage, file);
            }
        }
        return plan;
    }

    void GitSync::Discard(path const& root, DiscardPlan const& plan)
    {
        Library library;
        Repository repo = Open(root);
        if (!plan.remove.empty() || !plan.unstage.empty())
        {
            git_index* rawIndex = nullptr;
            Check("index", git_repository_index(&rawIndex, repo.get()));
            Index index(rawIndex);
            for (auto const* files : { &plan.remove, &plan.unstage })
            {
                for (path const& file : *files)
                {
                    std::string relative = RelativeName(root, file);
                    if (git_index_get_bypath(index.get(), relative.c_str(), 0))
                    {
                        Check(std::format("unstage {}", relative), git_index_remove_bypath(index.get(), relative.c_str()));
                    }
                }
            }
            Check("write index", git_index_write(index.get()));
        }
        if (plan.restore.empty())
        {
            return;
        }
        std::vector<std::string> relatives;
        for (path const& file : plan.restore)
        {
            relatives.push_back(RelativeName(root, file));
        }
        std::vector<char*> paths;
        for (std::string& relative : relatives)
        {
            paths.push_back(relative.data());
        }
        git_object* head = nullptr;
        Check("HEAD commit", git_revparse_single(&head, repo.get(), "HEAD^{commit}"));
        Object owned(head);
        git_checkout_options checkout = GIT_CHECKOUT_OPTIONS_INIT;
        checkout.checkout_strategy = GIT_CHECKOUT_FORCE | GIT_CHECKOUT_DISABLE_PATHSPEC_MATCH;
        checkout.paths = { paths.data(), paths.size() };
        Check(std::format("discard {} file(s)", relatives.size()), git_checkout_tree(repo.get(), head, &checkout));
    }
}
