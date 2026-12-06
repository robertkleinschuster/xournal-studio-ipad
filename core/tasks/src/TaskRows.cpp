#include "xournal/tasks/TaskRows.h"

#include "xournal/base/Clock.h"
#include "xournal/base/Log.h"
#include "xournal/base/Text.h"

#include <algorithm>
#include <format>
#include <iterator>
#include <string_view>
#include <tuple>

namespace xournal::tasks
{
    namespace
    {
        auto Key(Date d) { return std::tuple(d.year, d.month, d.day); }

        // Days since 1970-01-01 of a date of the proleptic Gregorian calendar (H. Hinnant's days_from_civil): plain
        // arithmetic, valid for every year todo.txt can write.
        long long DayNumber(Date d)
        {
            long long y = d.year - (d.month <= 2 ? 1 : 0);
            long long era = (y >= 0 ? y : y - 399) / 400;
            long long yoe = y - era * 400;
            long long doy = (153 * (d.month + (d.month > 2 ? -3 : 9)) + 2) / 5 + d.day - 1;
            long long doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
            return era * 146097 + doe - 719468;
        }

        int DaysBetween(Date from, Date to) { return static_cast<int>(DayNumber(to) - DayNumber(from)); }

        // "Mo 24.11." (German, as the Windows app shows it); a day in another year than today with its year.
        std::wstring DayText(Date d, Date today)
        {
            static constexpr wchar_t const* Days[] = { L"Do", L"Fr", L"Sa", L"So", L"Mo", L"Di", L"Mi" }; // 1970-01-01: Do
            long long n = DayNumber(d) % 7;
            std::wstring text = std::format(L"{} {:02}.{:02}.", Days[n < 0 ? n + 7 : n], d.day, d.month);
            return d.year == today.year ? text : text + std::format(L"{}", d.year);
        }

        void Describe(TaskRow& row, Date today, TimeOfDay now)
        {
            auto due = row.task.Due();
            if (!due)
            {
                return;
            }
            auto time = row.task.Time();
            row.overdue = !row.task.done && (Key(*due) < Key(today) ||
                (*due == today && time && std::tuple(time->hour, time->minute) < std::tuple(now.hour, now.minute)));
            row.dueDays = DaysBetween(today, *due);
            row.dueSoon = row.dueDays <= 1;
            std::wstring day = row.dueDays == 0 ? L"heute" : row.dueDays == 1 ? L"morgen" : DayText(*due, today);
            std::wstring at = time ? std::format(L" {:02}:{:02}", time->hour, time->minute) : L"";
            row.dueText = day + at;
        }

        void AddNames(std::vector<std::wstring>& into, std::vector<std::wstring> const& names)
        {
            for (auto const& name : names)
            {
                if (std::ranges::find(into, name) == into.end()) into.push_back(name);
            }
        }

        // A linked document as the lists name it: its path below todo.txt's folder (the folder is the project), one
        // elsewhere by its file name - with the extension: Blatt 3.pdf and Blatt 3.xopp lie side by side.
        std::wstring DocumentName(std::filesystem::path const& taskFile, std::filesystem::path const& document)
        {
            std::filesystem::path relative = document.lexically_relative(taskFile.parent_path());
            if (relative.empty() || *relative.begin() == "..") relative = document.filename();
            return relative.wstring();
        }

        // A priority as the app names it (todo.txt's "(A)" is the file's notation only).
        std::wstring PriorityName(wchar_t priority) { return std::format(L"Priorität {}", priority); }

        // The group names of an open row under a grouping, in the order the groups are shown; empty: the "Ohne ..." group.
        std::optional<std::wstring> GroupName(TaskRow const& row, TaskGrouping grouping)
        {
            switch (grouping)
            {
            case TaskGrouping::Project: return row.projects.empty() ? std::nullopt : std::optional(row.projects.front());
            case TaskGrouping::Context: return row.contexts.empty() ? std::nullopt : std::optional(row.contexts.front());
            case TaskGrouping::Priority:
                return row.task.priority ? std::optional(PriorityName(*row.task.priority)) : std::nullopt;
            case TaskGrouping::Due:
                if (!row.task.Due()) return std::nullopt;
                return std::wstring(row.overdue ? L"Überfällig" : row.dueDays <= 0 ? L"Heute" : row.dueDays == 1 ? L"Morgen" : L"Später");
            case TaskGrouping::Document: return row.document.empty() ? std::nullopt : std::optional(row.document);
            case TaskGrouping::None: return std::wstring(L"Offen");
            }
            return std::nullopt;
        }

        wchar_t const* WithoutName(TaskGrouping grouping)
        {
            switch (grouping)
            {
            case TaskGrouping::Project: return L"Ohne Projekt";
            case TaskGrouping::Context: return L"Ohne Kontext";
            case TaskGrouping::Priority: return L"Ohne Priorität";
            case TaskGrouping::Due: return L"Ohne Fälligkeit";
            case TaskGrouping::Document: return L"Ohne Dokument";
            case TaskGrouping::None: return L"Offen";
            }
            return L"Offen";
        }
    }

    bool TaskRows::NameBefore(std::wstring const& a, std::wstring const& b)
    {
        int order = CompareNatural(a, b);
        return order == 0 ? a < b : order < 0;
    }

    Date Today()
    {
        LocalTime now = LocalNow();
        return { now.year, now.month, now.day };
    }

    TaskRows TaskRows::From(std::vector<std::wstring> const& lines, std::filesystem::path const& taskFile, bool withDone)
    {
        LocalTime clock = LocalNow();
        Date today{ clock.year, clock.month, clock.day };
        TimeOfDay now{ clock.hour, clock.minute };
        TaskRows result;
        std::vector<TaskRow> open, done;
        for (auto const& line : lines)
        {
            auto task = TodoTxt::Parse(line);
            if (!task)
            {
                continue;
            }
            TaskRow row;
            row.line = line;
            row.task = *task;
            row.projects = task->Projects();
            row.contexts = task->Contexts();
            row.title = TodoTxt::SetProject(task->Title(), std::nullopt);
            if (row.title.empty()) row.title = task->Title().empty() ? task->description : task->Title();
            row.words = TodoTxt::Words(row.task);
            if (row.words.empty())
            {
                // Nothing but projects and contexts: their names (never todo.txt's notation), else the line's title.
                for (auto const* names : { &row.projects, &row.contexts })
                {
                    for (auto const& name : *names) row.words += (row.words.empty() ? L"" : L", ") + name;
                }
                if (row.words.empty()) row.words = row.title;
            }
            AddNames(result.projects, row.projects);
            AddNames(result.contexts, row.contexts);
            if (auto doc = task->Tag(L"doc"))
            {
                row.link = TodoTxt::ResolveDocumentLink(taskFile, *doc);
                if (row.link)
                {
                    row.linkText = row.link->first.filename().wstring() +
                        (row.link->second >= 0 ? std::format(L", Seite {}", row.link->second + 1) : L"");
                    row.document = DocumentName(taskFile, row.link->first);
                    AddNames(result.documents, { row.document });
                }
                else
                {
                    Log(std::format("tasks: doc: link '{}' is no path (shown without link)", ToUtf8(*doc)));
                }
            }
            Describe(row, today, now);
            (task->done ? done : open).push_back(std::move(row));
        }
        auto dueKey = [](TaskRow const& r)
        {
            auto due = r.task.Due();
            auto time = r.task.Time();
            return std::tuple(due ? Key(*due) : std::tuple(9999, 99, 99), time ? std::tuple(time->hour, time->minute) : std::tuple(99, 99));
        };
        std::ranges::stable_sort(open, [&](TaskRow const& a, TaskRow const& b) { return dueKey(a) < dueKey(b); });
        std::ranges::stable_sort(done, [](TaskRow const& a, TaskRow const& b)
        {
            auto ka = a.task.completed ? Key(*a.task.completed) : std::tuple(0, 0, 0);
            auto kb = b.task.completed ? Key(*b.task.completed) : std::tuple(0, 0, 0);
            return ka > kb;
        });
        std::ranges::sort(result.projects, NameBefore);
        std::ranges::sort(result.contexts, NameBefore);
        std::ranges::sort(result.documents, NameBefore);
        result.rows = std::move(open);
        if (withDone)
        {
            std::ranges::move(done, std::back_inserter(result.rows));
        }
        return result;
    }

    std::vector<TaskGroup> TaskRows::Groups(TaskGrouping grouping) const
    {
        // The named groups in their order: projects/contexts as sorted, priorities A-Z, due dates by nearness.
        std::vector<std::wstring> names;
        switch (grouping)
        {
        case TaskGrouping::Project: for (auto const& p : projects) names.push_back(p); break;
        case TaskGrouping::Context: for (auto const& c : contexts) names.push_back(c); break;
        case TaskGrouping::Priority: for (wchar_t p = L'A'; p <= L'Z'; ++p) names.push_back(PriorityName(p)); break;
        case TaskGrouping::Due: names = { L"Überfällig", L"Heute", L"Morgen", L"Später" }; break;
        case TaskGrouping::Document: names = documents; break;
        case TaskGrouping::None: names = { L"Offen" }; break;
        }
        std::vector<TaskGroup> groups;
        auto named = [](std::wstring name) { TaskGroup g; g.name = std::move(name); return g; };
        for (auto const& name : names) groups.push_back(named(name));
        TaskGroup without = named(WithoutName(grouping)), finished = named(L"Erledigt");
        for (size_t i = 0; i < rows.size(); ++i)
        {
            TaskRow const& row = rows[i];
            TaskGroup* group = &without;
            if (row.task.done)
            {
                group = &finished;
            }
            else if (auto name = GroupName(row, grouping))
            {
                auto found = std::ranges::find(groups, *name, &TaskGroup::name);
                if (found != groups.end()) group = &*found;
            }
            group->rows.push_back(i);
            if (row.overdue) ++group->overdue;
        }
        if (grouping != TaskGrouping::None) groups.push_back(std::move(without));
        groups.push_back(std::move(finished));
        std::erase_if(groups, [](TaskGroup const& g) { return g.rows.empty(); });
        return groups;
    }

    namespace
    {
        bool Passes(TaskRow const& row, TaskFilter const& filter)
        {
            auto has = [&](std::vector<std::wstring> const& names)
            {
                if (filter.value == WithoutName(filter.by)) return names.empty();
                return std::ranges::find(names, filter.value) != names.end();
            };
            switch (filter.by)
            {
            case TaskGrouping::None: return true;
            case TaskGrouping::Project: return has(row.projects);
            case TaskGrouping::Context: return has(row.contexts);
            case TaskGrouping::Document: return has(row.document.empty() ? std::vector<std::wstring>() : std::vector{ row.document });
            case TaskGrouping::Priority:
            case TaskGrouping::Due:
                if (row.task.done) return false;
                return GroupName(row, filter.by).value_or(WithoutName(filter.by)) == filter.value;
            }
            return true;
        }

        std::optional<std::tuple<int, int, int>> SortDate(TaskRow const& row, TaskSort by)
        {
            std::optional<Date> date = by == TaskSort::Due ? row.task.Due() : by == TaskSort::Created ? row.task.created : row.task.completed;
            return date ? std::optional(Key(*date)) : std::nullopt;
        }

        std::wstring const* SortName(TaskRow const& row, TaskSort by)
        {
            auto const& names = by == TaskSort::Projects ? row.projects : row.contexts;
            return names.empty() ? nullptr : &names.front();
        }

        bool IsEmpty(TaskRow const& row, TaskSort by)
        {
            switch (by)
            {
            case TaskSort::Title: return row.title.empty();
            case TaskSort::Priority: return !row.task.priority;
            case TaskSort::Projects:
            case TaskSort::Contexts: return !SortName(row, by);
            case TaskSort::Document: return !row.link;
            case TaskSort::Due:
            case TaskSort::Created:
            case TaskSort::Completed: return !SortDate(row, by);
            }
            return true;
        }

        // Both values present: -1, 0 or 1.
        int Compare(TaskRow const& a, TaskRow const& b, TaskSort by)
        {
            auto order = [](auto const& x, auto const& y) { return x < y ? -1 : y < x ? 1 : 0; };
            auto names = [](std::wstring const& x, std::wstring const& y)
            {
                return x == y ? 0 : TaskRows::NameBefore(x, y) ? -1 : 1;
            };
            switch (by)
            {
            case TaskSort::Title: return names(a.title, b.title);
            case TaskSort::Priority: return order(*a.task.priority, *b.task.priority);
            case TaskSort::Projects:
            case TaskSort::Contexts: return names(*SortName(a, by), *SortName(b, by));
            case TaskSort::Document:
            {
                int file = names(a.document, b.document);
                return file ? file : order(a.link->second, b.link->second);
            }
            case TaskSort::Due:
            case TaskSort::Created:
            case TaskSort::Completed: return order(*SortDate(a, by), *SortDate(b, by));
            }
            return 0;
        }
    }

    TaskRows TaskRows::Filtered(TaskFilter const& filter) const
    {
        TaskRows result;
        result.projects = projects;
        result.contexts = contexts;
        result.documents = documents;
        for (auto const& row : rows)
        {
            if (Passes(row, filter)) result.rows.push_back(row);
        }
        return result;
    }

    TaskRows TaskRows::Sorted(TaskSort by, bool ascending) const
    {
        auto before = [&](TaskRow const& a, TaskRow const& b)
        {
            if (a.task.done != b.task.done) return !a.task.done; // open first
            bool emptyA = IsEmpty(a, by), emptyB = IsEmpty(b, by);
            if (emptyA || emptyB) return !emptyA && emptyB;    // empty values last, in both directions
            int order = Compare(a, b, by);
            return ascending ? order < 0 : order > 0;
        };
        TaskRows result = *this;
        std::ranges::stable_sort(result.rows, before);
        return result;
    }

    std::vector<std::pair<TaskFilter, size_t>> TaskRows::FilterCounts() const
    {
        std::vector<std::pair<TaskFilter, size_t>> counts;
        auto add = [&](TaskGrouping by, std::wstring const& name)
        {
            TaskFilter filter{ by, name };
            size_t count = static_cast<size_t>(std::ranges::count_if(rows, [&](TaskRow const& r) { return !r.task.done && Passes(r, filter); }));
            if (count > 0) counts.push_back({ filter, count });
        };
        for (auto const& p : projects) add(TaskGrouping::Project, p);
        add(TaskGrouping::Project, WithoutName(TaskGrouping::Project));
        for (auto const& c : contexts) add(TaskGrouping::Context, c);
        add(TaskGrouping::Context, WithoutName(TaskGrouping::Context));
        for (wchar_t p = L'A'; p <= L'Z'; ++p) add(TaskGrouping::Priority, PriorityName(p));
        add(TaskGrouping::Priority, WithoutName(TaskGrouping::Priority));
        for (auto name : { L"Überfällig", L"Heute", L"Morgen", L"Später" }) add(TaskGrouping::Due, name);
        add(TaskGrouping::Due, WithoutName(TaskGrouping::Due));
        for (auto const& d : documents) add(TaskGrouping::Document, d);
        add(TaskGrouping::Document, WithoutName(TaskGrouping::Document));
        return counts;
    }

    wchar_t const* GroupingKey(TaskGrouping grouping)
    {
        switch (grouping)
        {
        case TaskGrouping::Project: return L"project";
        case TaskGrouping::Context: return L"context";
        case TaskGrouping::Priority: return L"priority";
        case TaskGrouping::Due: return L"due";
        case TaskGrouping::Document: return L"document";
        case TaskGrouping::None: return L"none";
        }
        return L"project";
    }

    TaskGrouping GroupingFromKey(std::wstring_view key)
    {
        for (auto grouping : { TaskGrouping::Project, TaskGrouping::Context, TaskGrouping::Priority, TaskGrouping::Due, TaskGrouping::Document,
            TaskGrouping::None })
        {
            if (key == GroupingKey(grouping)) return grouping;
        }
        return TaskGrouping::Project;
    }
}
