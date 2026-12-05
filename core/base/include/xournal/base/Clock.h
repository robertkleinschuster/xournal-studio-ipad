#pragma once

// The local wall-clock time, to the minute (new documents are named after it). Windows: GetLocalTime.

namespace xournal
{
    struct LocalTime
    {
        int year = 0, month = 0, day = 0, hour = 0, minute = 0;
    };

    LocalTime LocalNow();
}
