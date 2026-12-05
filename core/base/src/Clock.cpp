#include "xournal/base/Clock.h"

#include "xournal/base/Errno.h"

#include <ctime>

namespace xournal
{
    LocalTime LocalNow()
    {
        std::time_t t = std::time(nullptr);
        std::tm local{};
        if (!localtime_r(&t, &local))
        {
            ThrowErrno("localtime_r");
        }
        return { local.tm_year + 1900, local.tm_mon + 1, local.tm_mday, local.tm_hour, local.tm_min };
    }
}
