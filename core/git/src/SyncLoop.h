#pragma once

// GitSync::Sync with a resolver for rebase conflicts (Conflicts::Resolve uses it; Sync passes none). Internal.

#include "Rebase.h"

namespace xournal::git::detail
{
    SyncResult SyncWith(path const& root, CredentialProvider const& credentials, std::string const& machineName, Moment now,
        rebase::Resolver const& resolver);
}
