#pragma once

// Errors carry their code (errno or the platform's status, OSStatus) and the system's text, so
// whoever catches one can log what really happened (rule: never swallow an error). Throwing logs the error at once as
// well: a caller that only shows a message still leaves the cause in the log.

#include <cstdint>
#include <stdexcept>
#include <string>
#include <string_view>

namespace xournal
{
    using ErrorCode = std::int32_t; // errno or the platform's status (OSStatus)

    class Error : public std::runtime_error
    {
    public:
        /// `message`: UTF-8, e.g. "write /a/x.xopp~: Permission denied (errno 13)".
        Error(std::string const& message, ErrorCode code);

        ErrorCode Code() const noexcept { return code; }

    private:
        ErrorCode code;
    };

    /// Logs and throws a content error (a file that is not what it claims to be): EINVAL.
    [[noreturn]] void ThrowInvalidData(std::string_view what);

}
