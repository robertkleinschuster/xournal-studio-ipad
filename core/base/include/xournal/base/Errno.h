#pragma once

// Errors from POSIX calls.

#include <string_view>

namespace xournal
{
    /// Logs and throws xournal::Error with errno and strerror's text: "<step>: <text> (errno n)".
    [[noreturn]] void ThrowErrno(std::string_view step);
}
