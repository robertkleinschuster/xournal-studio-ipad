#include "xournal/git/Workspace.h"

#include "Branch.h"
#include "LibGit2.h"
#include "Upstream.h"

#include "xournal/base/Log.h"

#include <algorithm>
#include <format>
#include <system_error>

namespace xournal::git
{
    using namespace git2;
    namespace fs = std::filesystem;

    namespace
    {
        constexpr char const* RemoteName = "origin";
        constexpr char const* NewBranch = "main";
        constexpr char const* AutoSyncKey = "xournalstudio.autosync"; // this device's choice, in .git/config only

        bool HasGit(path const& folder)
        {
            std::error_code ec;
            return fs::exists(folder / ".git", ec);
        }

        bool IsEmpty(path const& folder)
        {
            return fs::directory_iterator(folder) == fs::directory_iterator();
        }

        void RemoveContents(path const& folder) noexcept
        {
            std::error_code ec;
            for (auto const& entry : fs::directory_iterator(folder, ec))
            {
                fs::remove_all(entry.path(), ec);
            }
        }

        // The branch HEAD names, also when it is unborn ("refs/heads/main").
        std::string HeadBranch(git_repository* repo)
        {
            git_reference* raw = nullptr;
            Check("look up HEAD", git_reference_lookup(&raw, repo, "HEAD"));
            Reference head(raw);
            char const* target = git_reference_symbolic_target(head.get());
            if (!target)
            {
                ThrowTechnical("git: HEAD is detached");
            }
            return target;
        }

        // The first commit of everything in the folder (nothing: an empty one), pushed as HEAD's branch, which then
        // tracks the remote's.
        void PushFirstCommit(git_repository* repo, CredentialProvider const& credentials, std::string const& machineName, Moment now)
        {
            Signature signature = branch::MakeSignature(repo, now);
            branch::CommitAll(repo, signature.get(), branch::CommitMessage(machineName, now));
            std::string ref = HeadBranch(repo);
            git_remote* raw = nullptr;
            Check("look up remote", git_remote_lookup(&raw, repo, RemoteName));
            Remote remote(raw);
            if (std::string rejected = upstream::PushRefspec(remote.get(), ref + ":" + ref, credentials); !rejected.empty())
            {
                Throw(std::format("Der Server hat das Hochladen abgelehnt: {}", rejected));
            }
            // From here on the server has the commit: nothing may fail on the network any more, or the rollback would
            // leave the commit on the server and a retry be refused as "not empty". The remote-tracking branch is
            // written here (it is what was pushed) instead of fetched.
            git_reference* rawBranch = nullptr;
            Check("look up branch", git_reference_lookup(&rawBranch, repo, ref.c_str()));
            Reference branchRef(rawBranch);
            std::string name = ref.substr(std::string("refs/heads/").size());
            std::string trackingRef = std::format("refs/remotes/{}/{}", RemoteName, name);
            git_reference* rawTracking = nullptr;
            Check("remote-tracking branch", git_reference_create(&rawTracking, repo, trackingRef.c_str(),
                git_reference_target(branchRef.get()), 1, "connect: pushed"));
            Reference tracking(rawTracking);
            Check("set upstream", git_branch_set_upstream(branchRef.get(), std::format("{}/{}", RemoteName, name).c_str()));
        }

        // The remote's branches as fetched (refs/remotes/origin/..., without origin/HEAD).
        std::vector<std::string> FetchedBranches(git_repository* repo)
        {
            std::vector<std::string> names;
            git_branch_iterator* raw = nullptr;
            Check("branches", git_branch_iterator_new(&raw, repo, GIT_BRANCH_REMOTE));
            std::unique_ptr<git_branch_iterator, Deleter<git_branch_iterator_free>> iterator(raw);
            git_reference* ref = nullptr;
            git_branch_t type{};
            int result = 0;
            while ((result = git_branch_next(&ref, &type, iterator.get())) == 0)
            {
                Reference owned(ref);
                if (git_reference_type(ref) == GIT_REFERENCE_DIRECT) names.push_back(git_reference_shorthand(ref));
            }
            if (result != GIT_ITEROVER) Check("next branch", result);
            return names;
        }

        // The clone's HEAD names a branch the remote does not have (a bare repository whose HEAD still says "master"
        // while "main" was pushed): its only branch is taken; with several, which one is meant is not known.
        void CheckOutOnlyBranch(git_repository* repo, std::string const& remoteBranch)
        {
            git_reference* rawRemote = nullptr;
            Check("look up remote branch", git_branch_lookup(&rawRemote, repo, remoteBranch.c_str(), GIT_BRANCH_REMOTE));
            Reference remoteRef(rawRemote);
            Commit commit = LookupCommit(repo, git_reference_target(remoteRef.get()));
            std::string name = remoteBranch.substr(remoteBranch.find('/') + 1);
            git_reference* rawLocal = nullptr;
            Check("create branch", git_branch_create(&rawLocal, repo, name.c_str(), commit.get(), 0));
            Reference local(rawLocal);
            Check("set upstream", git_branch_set_upstream(local.get(), remoteBranch.c_str()));
            Check("set HEAD", git_repository_set_head(repo, git_reference_name(local.get())));
            git_checkout_options checkout = GIT_CHECKOUT_OPTIONS_INIT;
            checkout.checkout_strategy = GIT_CHECKOUT_SAFE;
            Check("checkout", git_checkout_head(repo, &checkout));
        }

        bool IsUnborn(git_repository* repo)
        {
            int unborn = git_repository_head_unborn(repo);
            Check("HEAD unborn", unborn);
            return unborn == 1;
        }

        void Clone(path const& folder, std::string const& url, Identity const& identity,
            CredentialProvider const& credentials, std::string const& machineName, Moment now)
        {
            upstream::CloneCallbacks callbacks(credentials);
            git_clone_options options = GIT_CLONE_OPTIONS_INIT;
            callbacks.Apply(options.fetch_opts.callbacks);
            git_repository* raw = nullptr;
            callbacks.CheckResult("clone", git_clone(&raw, url.c_str(), folder.c_str(), &options));
            Repository repo(raw);
            Workspace::SetIdentity(folder, identity);
            if (!IsUnborn(repo.get()))
            {
                return;
            }
            std::vector<std::string> branches = FetchedBranches(repo.get());
            if (branches.empty())
            {
                // The remote was empty: its first branch is "main", whatever default the clone's HEAD got.
                Check("set HEAD", git_repository_set_head(repo.get(), (std::string("refs/heads/") + NewBranch).c_str()));
                PushFirstCommit(repo.get(), credentials, machineName, now);
            }
            else if (branches.size() == 1)
            {
                CheckOutOnlyBranch(repo.get(), branches[0]);
            }
            else
            {
                Throw("Der Server nennt keinen Standardzweig (sein HEAD zeigt auf einen Zweig, den es nicht gibt), "
                    "und er hat mehrere Zweige.");
            }
        }

        void Attach(path const& folder, std::string const& url, Identity const& identity,
            CredentialProvider const& credentials, std::string const& machineName, Moment now)
        {
            git_repository_init_options init = GIT_REPOSITORY_INIT_OPTIONS_INIT;
            init.flags = GIT_REPOSITORY_INIT_MKPATH;
            init.initial_head = NewBranch;
            git_repository* raw = nullptr;
            Check("init", git_repository_init_ext(&raw, folder.c_str(), &init));
            Repository repo(raw);
            git_remote* rawRemote = nullptr;
            Check("add remote", git_remote_create(&rawRemote, repo.get(), RemoteName, url.c_str()));
            Remote remote(rawRemote);
            if (!upstream::RemoteBranches(remote.get(), credentials).empty())
            {
                Throw("Das Repository auf dem Server ist nicht leer. Bitte in einen neuen, leeren Ordner klonen "
                    "(„Aus Git klonen…“) statt diesen Ordner zu verbinden.");
            }
            Workspace::SetIdentity(folder, identity);
            PushFirstCommit(repo.get(), credentials, machineName, now);
        }
    }

    void Workspace::Connect(path const& folder, std::string const& url, Identity const& identity,
        CredentialProvider const& credentials, std::string const& machineName, Moment now)
    {
        if (identity.name.empty() || identity.email.empty())
        {
            Throw("Für die Commits fehlen Name und E-Mail.");
        }
        if (HasGit(folder))
        {
            Throw("Dieser Ordner ist schon mit Git verbunden.");
        }
        if (GitSync::FindRoot(folder))
        {
            Throw("Der Ordner liegt in einem Ordner, der schon mit Git verbunden ist.");
        }
        if (!Find(folder).empty())
        {
            Throw("Im Ordner liegt schon ein Ordner, der mit Git verbunden ist.");
        }
        std::lock_guard network(upstream::NetworkLock());
        Library library;
        bool empty = IsEmpty(folder);
        try
        {
            if (empty)
            {
                Clone(folder, url, identity, credentials, machineName, now);
            }
            else
            {
                Attach(folder, url, identity, credentials, machineName, now);
            }
        }
        catch (...)
        {
            // As it was: an empty folder empty again, a folder with notes without the repository just made.
            if (empty)
            {
                RemoveContents(folder);
            }
            else
            {
                std::error_code ec;
                fs::remove_all(folder / ".git", ec);
            }
            throw;
        }
        Log(std::format("git: {} connected to {}", folder.string(), url));
    }

    std::optional<Identity> Workspace::GetIdentity(path const& root)
    {
        Library library;
        Repository repo = Open(root);
        git_config* raw = nullptr;
        Check("config", git_repository_config_snapshot(&raw, repo.get()));
        Config config(raw);
        char const* name = nullptr;
        char const* email = nullptr;
        if (git_config_get_string(&name, config.get(), "user.name") < 0 || git_config_get_string(&email, config.get(), "user.email") < 0)
        {
            return std::nullopt;
        }
        return Identity{ name, email };
    }

    void Workspace::SetIdentity(path const& root, Identity const& identity)
    {
        Library library;
        Repository repo = Open(root);
        git_config* raw = nullptr;
        Check("config", git_repository_config(&raw, repo.get()));
        Config all(raw);
        git_config* rawLocal = nullptr;
        Check("local config", git_config_open_level(&rawLocal, all.get(), GIT_CONFIG_LEVEL_LOCAL));
        Config local(rawLocal);
        Check("set user.name", git_config_set_string(local.get(), "user.name", identity.name.c_str()));
        Check("set user.email", git_config_set_string(local.get(), "user.email", identity.email.c_str()));
    }

    bool Workspace::GetAutoSync(path const& root)
    {
        Library library;
        Repository repo = Open(root);
        git_config* raw = nullptr;
        Check("config", git_repository_config_snapshot(&raw, repo.get()));
        Config config(raw);
        int on = 0;
        return git_config_get_bool(&on, config.get(), AutoSyncKey) == 0 && on != 0;
    }

    void Workspace::SetAutoSync(path const& root, bool on)
    {
        Library library;
        Repository repo = Open(root);
        git_config* raw = nullptr;
        Check("config", git_repository_config(&raw, repo.get()));
        Config all(raw);
        git_config* rawLocal = nullptr;
        Check("local config", git_config_open_level(&rawLocal, all.get(), GIT_CONFIG_LEVEL_LOCAL));
        Config local(rawLocal);
        Check("set autosync", git_config_set_bool(local.get(), AutoSyncKey, on ? 1 : 0));
    }

    std::optional<std::string> Workspace::RemoteUrl(path const& root)
    {
        Library library;
        Repository repo = Open(root);
        std::string name = RemoteName;
        git_reference* rawHead = nullptr;
        if (git_repository_head(&rawHead, repo.get()) == 0)
        {
            Reference head(rawHead);
            Buffer remoteName;
            if (git_branch_upstream_remote(&remoteName.buf, repo.get(), git_reference_name(head.get())) == 0)
            {
                name = remoteName.Text();
            }
        }
        git_remote* raw = nullptr;
        if (git_remote_lookup(&raw, repo.get(), name.c_str()) < 0)
        {
            return std::nullopt;
        }
        Remote remote(raw);
        char const* url = git_remote_url(remote.get());
        return url ? std::optional<std::string>(url) : std::nullopt;
    }

    std::vector<path> Workspace::Find(path const& root)
    {
        std::vector<path> found;
        std::vector<path> folders{ root };
        while (!folders.empty())
        {
            path folder = folders.back();
            folders.pop_back();
            if (HasGit(folder))
            {
                found.push_back(folder);
                continue;
            }
            std::error_code ec;
            for (auto const& entry : fs::directory_iterator(folder, ec))
            {
                std::string name = entry.path().filename().string();
                std::error_code typeError;
                if (!name.starts_with(".") && entry.is_directory(typeError) && !entry.is_symlink(typeError))
                {
                    folders.push_back(entry.path());
                }
            }
            if (ec)
            {
                LogError(std::format("git: list {}: {}", folder.string(), ec.message()));
            }
        }
        std::sort(found.begin(), found.end());
        return found;
    }
}
