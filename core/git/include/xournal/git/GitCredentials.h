#pragma once

// Git sign-in on the device: a user name and a password or personal access token per remote host, kept in the iOS
// Keychain (docs/git-sync.md "Sign-in"). The Windows app reads what Git for Windows stored in the Credential Manager
// under "git:https://host"; the iPad keeps its own under the same names (Keychain generic passwords, service
// "git:https://host" or "git:https://user@host"), so the lookup rules are the same. The app asks for them when a
// workspace is set up; the sync never asks.

#include "xournal/git/GitSync.h"

#include <string>
#include <vector>

namespace xournal::git::GitCredentials
{
    /// The names a credential for a URL is looked up under: the repository's own "git:https://host/owner/repo" (git's
    /// name with credential.useHttpPath; ".git" and a trailing "/" left out), then "git:https://user@host" (when the URL
    /// names a user), then "git:https://host" - the Windows app's names, which a token for the whole host (stored
    /// before 2026-12-10) is still found under. The port is part of the host only when it is not the scheme's default.
    std::vector<std::string> Targets(std::string const& url, std::string const& userNameFromUrl);

    /// The repository's own target (the first of Targets): where the app stores a sign-in, so that each workspace
    /// keeps its own token - GitHub's fine-grained tokens are per repository.
    std::string RepositoryTarget(std::string const& url);

    /// The host of a URL, for messages ("github.com").
    std::string Host(std::string const& url);

    /// The stored credential for a remote URL (first target found wins). Throws SyncError (SignIn, German message)
    /// when none is stored.
    Credential Get(std::string const& url, std::string const& userNameFromUrl);

    /// Stores the credential for the URL's repository (RepositoryTarget), replacing one stored before; other
    /// repositories on the same host keep theirs.
    void Store(std::string const& url, Credential const& credential);

    /// Forgets the credential of the URL's repository (RepositoryTarget).
    void Remove(std::string const& url);

    /// A CredentialProvider reading the Keychain (Get).
    CredentialProvider FromKeychain();
}
