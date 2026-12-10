#include "xournal/git/Conflicts.h"

#include "Branch.h"
#include "LibGit2.h"
#include "Rebase.h"
#include "SyncLoop.h"

#include "xournal/base/Log.h"

#include <format>
#include <fstream>
#include <optional>
#include <system_error>

namespace xournal::git
{
    using namespace git2;
    namespace fs = std::filesystem;

    namespace
    {
        // The blob as the working tree has it (git's smudge filters for its path), written to `file`.
        void WriteBlob(git_repository* repo, git_oid const& id, std::string const& gitPath, path const& file)
        {
            git_blob* raw = nullptr;
            Check("look up blob", git_blob_lookup(&raw, repo, &id));
            Blob blob(raw);
            Buffer content;
            git_blob_filter_options options = GIT_BLOB_FILTER_OPTIONS_INIT;
            Check(std::format("filter {}", gitPath), git_blob_filter(&content.buf, blob.get(), gitPath.c_str(), &options));
            fs::create_directories(file.parent_path());
            std::ofstream out(file, std::ios::binary | std::ios::trunc);
            out.write(content.buf.ptr, static_cast<std::streamsize>(content.buf.size));
            out.close();
            if (!out)
            {
                ThrowTechnical(std::format("git: write {}", file.string()));
            }
        }

        // One side for the file: its content in the working tree and the index (nothing: the file goes).
        void Take(git_repository* repo, git_index* index, std::string const& gitPath, std::optional<git_oid> const& side)
        {
            path file = WorkdirPath(repo, gitPath.c_str());
            Check(std::format("resolve {}", gitPath), git_index_conflict_remove(index, gitPath.c_str()));
            if (!side)
            {
                std::error_code ec;
                fs::remove(file, ec);
                return;
            }
            WriteBlob(repo, *side, gitPath, file);
            Check(std::format("stage {}", gitPath), git_index_add_bypath(index, gitPath.c_str()));
        }

        rebase::Resolver ResolverFor(Resolution resolution, std::string const& machineName)
        {
            return [resolution, machineName](git_repository* repo, git_index* index, std::vector<rebase::ConflictEntry> const& conflicts)
            {
                for (rebase::ConflictEntry const& c : conflicts)
                {
                    // In a rebase "ours" is the server's side, "theirs" the local commit being replayed.
                    switch (resolution)
                    {
                    case Resolution::TakeServer:
                        Take(repo, index, c.path, c.ours);
                        break;
                    case Resolution::KeepMine:
                        Take(repo, index, c.path, c.theirs);
                        break;
                    case Resolution::KeepBoth:
                    {
                        Take(repo, index, c.path, c.ours);
                        if (c.theirs)
                        {
                            std::string copy = Conflicts::CopyName(c.path, machineName, [&](std::string const& name)
                            {
                                std::error_code ec;
                                return fs::exists(WorkdirPath(repo, name.c_str()), ec) || git_index_get_bypath(index, name.c_str(), 0);
                            });
                            WriteBlob(repo, *c.theirs, copy, WorkdirPath(repo, copy.c_str()));
                            Check(std::format("stage {}", copy), git_index_add_bypath(index, copy.c_str()));
                            Log(std::format("git: conflict in {}: the server's version kept, mine as {}", c.path, copy));
                        }
                        break;
                    }
                    }
                }
            };
        }
    }

    std::vector<std::string> Conflicts::Find(path const& root)
    {
        if (!GitSync::GetDivergence(root))
        {
            return {};
        }
        Library library;
        Repository repo = Open(root);
        return rebase::PredictConflicts(repo.get(), branch::Track(repo.get()));
    }

    SyncResult Conflicts::Resolve(path const& root, Resolution resolution, CredentialProvider const& credentials,
        std::string const& machineName, Moment now)
    {
        return detail::SyncWith(root, credentials, machineName, now, ResolverFor(resolution, machineName));
    }

    SyncResult Conflicts::ResolveByPulling(path const& root, Resolution resolution, CredentialProvider const& credentials,
        std::string const& machineName, Moment now)
    {
        return detail::PullWith(root, credentials, now, ResolverFor(resolution, machineName));
    }

    std::string Conflicts::CopyName(std::string const& gitPath, std::string const& machineName,
        std::function<bool(std::string const&)> const& taken)
    {
        path p(gitPath);
        std::string folder = p.has_parent_path() ? p.parent_path().generic_string() + "/" : "";
        std::string stem = p.stem().string();
        std::string extension = p.extension().string();
        for (int n = 1;; ++n)
        {
            std::string name = std::format("{}{} (Kopie von {}{}){}", folder, stem, machineName,
                n == 1 ? std::string() : std::format(" {}", n), extension);
            if (!taken(name))
            {
                return name;
            }
        }
    }
}
