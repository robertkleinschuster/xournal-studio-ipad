#include "xournal/model/DocumentNames.h"

#include "xournal/base/Clock.h"

#include <format>

namespace xournal
{
    DateTime DateTime::Now()
    {
        LocalTime t = LocalNow();
        return { t.year, t.month, t.day, t.hour, t.minute };
    }

    namespace DocumentNames
    {
        std::wstring DefaultName(DateTime c)
        {
            return std::format(L"{:04}-{:02}-{:02}-Notiz-{:02}-{:02}", c.year, c.month, c.day, c.hour, c.minute);
        }

        std::wstring NameFor(std::optional<std::filesystem::path> const& file, std::optional<std::filesystem::path> const& pdf,
            DateTime created)
        {
            if (file)
            {
                return file->stem().wstring();
            }
            if (pdf)
            {
                return pdf->stem().wstring();
            }
            return DefaultName(created);
        }
    }
}
