// base/Error.h on Apple's platforms: the code is errno or an OSStatus (core-sharing.md).
#include "xournal/base/Error.h"

#include "Errors.h"
#include "xournal/base/Log.h"

#include <cerrno>
#include <cstring>
#include <format>

namespace xournal
{
    Error::Error(std::string const& message, ErrorCode c) : std::runtime_error(message), code(c) {}

    void ThrowInvalidData(std::string_view what)
    {
        std::string message = std::format("{} (invalid data)", what);
        LogError(message);
        throw Error(message, EINVAL);
    }

    namespace apple
    {
        void ThrowErrno(std::string_view step)
        {
            int e = errno;
            std::string message = std::format("{}: {} (errno {})", step, std::strerror(e), e);
            LogError(message);
            throw Error(message, e);
        }
    }
}
