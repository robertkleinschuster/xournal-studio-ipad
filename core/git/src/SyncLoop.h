#pragma once

// GitSync::Sync and Pull with a resolver for rebase conflicts (Conflicts::Resolve / ResolveByPulling use them; Sync and
// Pull pass none). Internal.

#include "Rebase.h"

namespace xournal::git::detail
{
    SyncResult SyncWith(path const& root, CredentialProvider const& credentials, std::string const& machineName, Moment now,
        rebase::Resolver const& resolver);
    /// GitSync::Pull with a resolver (Conflicts::ResolveByPulling).
    SyncResult PullWith(path const& root, CredentialProvider const& credentials, Moment now, rebase::Resolver const& resolver);
}
