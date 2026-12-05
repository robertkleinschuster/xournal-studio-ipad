#pragma once

// The Apple platform layer's own helpers for errors from POSIX calls (not part of the shared headers).

#include <string_view>

namespace xournal::apple
{
    /// Logs and throws xournal::Error with errno and strerror's text: "<step>: <text> (errno n)".
    [[noreturn]] void ThrowErrno(std::string_view step);
}
