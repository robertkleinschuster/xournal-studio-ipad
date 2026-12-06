#pragma once

// libgit2 for this module: owning pointers for its objects, the library's init/shutdown scope and its errors as
// SyncError (as the Windows app's services/git/src/LibGit2.h, with the error kind the iPad's retry needs). Internal.

#include "xournal/git/GitSync.h"

#include <git2.h>

// libgit2's GIT_*_OPTIONS_INIT macros set only the version field and leave the rest zero, by design; so do this
// module's aggregate initializations of its callback payloads.
#pragma clang diagnostic ignored "-Wmissing-field-initializers"

#include <filesystem>
#include <memory>
#include <string>
#include <string_view>

namespace xournal::git::git2
{
    template <auto Free>
    struct Deleter
    {
        template <typename T>
        void operator()(T* p) const { Free(p); }
    };

    using Repository = std::unique_ptr<git_repository, Deleter<git_repository_free>>;
    using Reference = std::unique_ptr<git_reference, Deleter<git_reference_free>>;
    using Commit = std::unique_ptr<git_commit, Deleter<git_commit_free>>;
    using Tree = std::unique_ptr<git_tree, Deleter<git_tree_free>>;
    using Object = std::unique_ptr<git_object, Deleter<git_object_free>>;
    using Index = std::unique_ptr<git_index, Deleter<git_index_free>>;
    using Remote = std::unique_ptr<git_remote, Deleter<git_remote_free>>;
    using Signature = std::unique_ptr<git_signature, Deleter<git_signature_free>>;
    using StatusList = std::unique_ptr<git_status_list, Deleter<git_status_list_free>>;
    using Diff = std::unique_ptr<git_diff, Deleter<git_diff_free>>;
    using Config = std::unique_ptr<git_config, Deleter<git_config_free>>;
    using AnnotatedCommit = std::unique_ptr<git_annotated_commit, Deleter<git_annotated_commit_free>>;
    using Rebase = std::unique_ptr<git_rebase, Deleter<git_rebase_free>>;
    using ConflictIterator = std::unique_ptr<git_index_conflict_iterator, Deleter<git_index_conflict_iterator_free>>;
    using Blob = std::unique_ptr<git_blob, Deleter<git_blob_free>>;

    struct Buffer
    {
        git_buf buf = GIT_BUF_INIT;
        Buffer() = default;
        Buffer(Buffer const&) = delete;
        Buffer& operator=(Buffer const&) = delete;
        ~Buffer() { git_buf_dispose(&buf); }
        std::string Text() const { return buf.ptr ? std::string(buf.ptr, buf.size) : std::string(); }
    };

    /// git_libgit2_init for the scope (reference counted by libgit2); a failure is thrown.
    class Library
    {
    public:
        Library();
        ~Library();
        Library(Library const&) = delete;
        Library& operator=(Library const&) = delete;
    };

    /// Logs and throws SyncError "git <step>: <libgit2's message> (<code>)" for a negative result; returns the result
    /// otherwise. The kind: GIT_EAUTH is SignIn, libgit2's network errors (GIT_ERROR_NET) Offline, the rest Other.
    int Check(std::string_view step, int result);

    /// Check for a transfer step (fetch, push, clone, connect): libgit2 reports a refused or unreachable connection
    /// as GIT_ERROR_OS ("failed to connect to <host>"), so there that class is Offline too.
    int CheckTransfer(std::string_view step, int result);

    /// Logs and throws SyncError with a German `message` for the user.
    [[noreturn]] void Throw(std::string const& message, Failure kind = Failure::Other);

    /// Logs and throws SyncError with a technical (English) `message`: a state the app never makes itself.
    [[noreturn]] void ThrowTechnical(std::string const& message, Failure kind = Failure::Other);

    Repository Open(path const& root);

    /// The working directory (with a '/' at its end, as libgit2 gives it); a bare repository is thrown.
    std::string Workdir(git_repository* repo);

    /// The full path of a path relative to the working directory, as libgit2 names the working directory (resolved:
    /// "/private/var/..." for "/var/..."): for reading and writing files only.
    path WorkdirPath(git_repository* repo, char const* relative);

    /// The full path of git's name of a file below the caller's `root` - what results report, so they compare equal
    /// to the paths the caller has (libgit2 resolves symbolic links in the working directory's path).
    path Under(path const& root, std::string_view relative);

    /// git's name of `file` (relative to the working directory, '/' separators).
    std::string GitPath(git_repository* repo, path const& file);

    Reference Head(git_repository* repo);
    Commit LookupCommit(git_repository* repo, git_oid const* id);
    Tree TreeOf(git_commit* commit);
}
