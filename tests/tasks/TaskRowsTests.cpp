// TaskRows: the task lists' rows and their grouping by todo.txt's axes (project, context, priority, due date).

#include "xournal/tasks/TaskRows.h"

#include <gtest/gtest.h>

#include "xournal/base/Clock.h"

#include <ctime>
#include <format>

namespace xournal::tests
{
    using tasks::TaskGroup;
    using tasks::TaskGrouping;
    using tasks::TaskRows;
    using tasks::TaskFilter;
    using tasks::TaskSort;

    namespace
    {
        std::vector<std::wstring> Summary(TaskRows const& rows, TaskGrouping grouping)
        {
            std::vector<std::wstring> lines;
            for (TaskGroup const& group : rows.Groups(grouping))
            {
                std::wstring line = group.name + L":";
                for (size_t i : group.rows) line += L" " + rows.rows[i].title;
                lines.push_back(line);
            }
            return lines;
        }

        // due: `days` from today - through the C library's calendar (mktime normalizes the day), not the code under test.
        std::wstring Due(int days)
        {
            Date today = tasks::Today();
            std::tm t{};
            t.tm_year = today.year - 1900;
            t.tm_mon = today.month - 1;
            t.tm_mday = today.day + days;
            t.tm_hour = 12; // away from daylight saving's changes
            std::mktime(&t);
            return std::format(L"due:{:04}-{:02}-{:02}", t.tm_year + 1900, t.tm_mon + 1, t.tm_mday);
        }
    }

    TEST(TaskRows, GroupsByTheFirstProjectContextPriorityAndDueDate)
    {
        std::vector<std::wstring> lines = {
            L"(B) 2026-11-01 Blatt 3 +Mathe @uni " + Due(1),
            L"2026-11-01 HÜ +GET +Mathe @home " + Due(-2),
            L"(A) 2026-11-01 Anrufen @phone",
            L"2026-11-01 Später " + Due(30),
            L"x 2026-11-10 2026-11-01 Fertig +GET pri:C",
        };
        TaskRows rows = TaskRows::From(lines, L"/work/todo.txt", true);
        EXPECT_EQ((std::vector<std::wstring>{ L"GET", L"Mathe" }), rows.projects);
        EXPECT_EQ((std::vector<std::wstring>{ L"home", L"phone", L"uni" }), rows.contexts);
        // Open tasks by due date (none last); the first project only is left out of the title.
        EXPECT_EQ((std::vector<std::wstring>{ L"GET: HÜ +Mathe @home", L"Mathe: Blatt 3 @uni", L"Ohne Projekt: Später Anrufen @phone",
            L"Erledigt: Fertig" }), Summary(rows, TaskGrouping::Project));
        EXPECT_EQ((std::vector<std::wstring>{ L"home: HÜ +Mathe @home", L"phone: Anrufen @phone", L"uni: Blatt 3 @uni",
            L"Ohne Kontext: Später", L"Erledigt: Fertig" }), Summary(rows, TaskGrouping::Context));
        EXPECT_EQ((std::vector<std::wstring>{ L"Priorität A: Anrufen @phone", L"Priorität B: Blatt 3 @uni", L"Ohne Priorität: HÜ +Mathe @home Später",
            L"Erledigt: Fertig" }), Summary(rows, TaskGrouping::Priority));
        EXPECT_EQ((std::vector<std::wstring>{ L"Überfällig: HÜ +Mathe @home", L"Morgen: Blatt 3 @uni", L"Später: Später",
            L"Ohne Fälligkeit: Anrufen @phone", L"Erledigt: Fertig" }), Summary(rows, TaskGrouping::Due));
        EXPECT_EQ((std::vector<std::wstring>{ L"Offen: HÜ +Mathe @home Blatt 3 @uni Später Anrufen @phone", L"Erledigt: Fertig" }),
            Summary(rows, TaskGrouping::None));
        auto groups = rows.Groups(TaskGrouping::Project);
        EXPECT_EQ(1u, groups[0].overdue);
        // The words of a title, for the full list (projects and contexts are its columns).
        for (auto const& row : rows.rows)
        {
            if (row.title == L"HÜ +Mathe @home") EXPECT_EQ(L"HÜ", row.words);
            if (row.title == L"Anrufen @phone") EXPECT_EQ(L"Anrufen", row.words);
        }
        // Linked documents by their path below todo.txt's folder, with the extension (a PDF and its .xopp side by side).
        TaskRows docs = TaskRows::From({ L"A doc:Blatt%203.pdf", L"B doc:Blatt%203.xopp#p2", L"C doc:Analysis/X.xopp" },
            L"/work/todo.txt", false);
        EXPECT_EQ((std::vector<std::wstring>{ L"Analysis/X.xopp", L"Blatt 3.pdf", L"Blatt 3.xopp" }), docs.documents);
        TaskRows only = TaskRows::From({ L"+GET @uni", L"Rechne 2+2 und schreib an a@b.at" }, L"/work/todo.txt", false);
        ASSERT_EQ(2u, only.rows.size());
        for (auto const& row : only.rows)
        {
            // Nothing but projects and contexts: their names (an empty row would say nothing; no todo.txt notation).
            if (row.line == L"+GET @uni") EXPECT_EQ(L"GET, uni", row.words);
            else EXPECT_EQ(L"Rechne 2+2 und schreib an a@b.at", row.words);
        }
    }

    // The todo.txt tab's filter, sorting and the counts its tree shows.
    TEST(TaskRows, FiltersSortsAndCounts)
    {
        std::vector<std::wstring> lines = {
            L"(B) 2026-11-01 Blatt 3 +Mathe @uni " + Due(1),
            L"2026-11-02 HÜ +GET +Mathe @home " + Due(-2),
            L"(A) 2026-11-03 Anrufen @phone",
            L"x 2026-11-10 2026-11-01 Fertig +Mathe",
        };
        TaskRows rows = TaskRows::From(lines, L"/work/todo.txt", true);
        auto titles = [](TaskRows const& r)
        {
            std::vector<std::wstring> t;
            for (auto const& row : r.rows) t.push_back(row.title);
            return t;
        };
        // A project filter takes every task that has it (not only as its first), done ones too.
        EXPECT_EQ((std::vector<std::wstring>{ L"HÜ +Mathe @home", L"Blatt 3 @uni", L"Fertig" }),
            titles(rows.Filtered({ TaskGrouping::Project, L"Mathe" })));
        EXPECT_EQ((std::vector<std::wstring>{ L"Anrufen @phone" }), titles(rows.Filtered({ TaskGrouping::Project, L"Ohne Projekt" })));
        EXPECT_EQ((std::vector<std::wstring>{ L"Blatt 3 @uni" }), titles(rows.Filtered({ TaskGrouping::Priority, L"Priorität B" })));
        EXPECT_EQ((std::vector<std::wstring>{ L"HÜ +Mathe @home" }), titles(rows.Filtered({ TaskGrouping::Due, L"Überfällig" })));
        // Sorting: empty values last in both directions, done tasks after the open ones.
        EXPECT_EQ((std::vector<std::wstring>{ L"Anrufen @phone", L"Blatt 3 @uni", L"HÜ +Mathe @home", L"Fertig" }),
            titles(rows.Sorted(TaskSort::Priority, true)));
        EXPECT_EQ((std::vector<std::wstring>{ L"Blatt 3 @uni", L"Anrufen @phone", L"HÜ +Mathe @home", L"Fertig" }),
            titles(rows.Sorted(TaskSort::Priority, false)));
        EXPECT_EQ((std::vector<std::wstring>{ L"Anrufen @phone", L"HÜ +Mathe @home", L"Blatt 3 @uni", L"Fertig" }),
            titles(rows.Sorted(TaskSort::Created, false)));
        // Counts of open tasks per filter.
        auto counts = rows.FilterCounts();
        auto count = [&](TaskFilter const& f) -> size_t
        {
            auto found = std::ranges::find(counts, f, &std::pair<TaskFilter, size_t>::first);
            return found == counts.end() ? 0 : found->second;
        };
        EXPECT_EQ(2u, count({ TaskGrouping::Project, L"Mathe" }));
        EXPECT_EQ(1u, count({ TaskGrouping::Project, L"GET" }));
        EXPECT_EQ(1u, count({ TaskGrouping::Project, L"Ohne Projekt" }));
        EXPECT_EQ(1u, count({ TaskGrouping::Context, L"phone" }));
        EXPECT_EQ(1u, count({ TaskGrouping::Due, L"Morgen" }));
        EXPECT_EQ(0u, count({ TaskGrouping::Priority, L"Priorität C" }));
    }

    // Due dates of any year are valid todo.txt: a past one is overdue; another year than today's is named with it.
    TEST(TaskRows, DueDatesOfAnyYearAreShown)
    {
        TaskRows rows = TaskRows::From({ L"Alt due:1500-01-01", L"Neu" }, L"/work/todo.txt", false);
        ASSERT_EQ(2u, rows.rows.size());
        EXPECT_EQ(L"Mo 01.01.1500", rows.rows[0].dueText);
        EXPECT_TRUE(rows.rows[0].overdue);
        TaskRows future = TaskRows::From({ L"Mars due:2100-03-01" }, L"/work/todo.txt", false);
        EXPECT_EQ(L"Mo 01.03.2100", future.rows[0].dueText);
        EXPECT_FALSE(future.rows[0].overdue);
    }

    // The days of the week, as the lists name a due date beyond tomorrow.
    TEST(TaskRows, NamesTheDayOfTheWeek)
    {
        Date today = tasks::Today();
        TaskRows rows = TaskRows::From({ L"a due:2026-11-24", L"b due:2026-11-29", L"c due:2024-02-29" }, L"/work/todo.txt", false);
        auto text = [&](wchar_t const* title)
        {
            for (auto const& row : rows.rows) if (row.title == title) return row.dueText;
            return std::wstring();
        };
        auto year = [&](int y) { return y == today.year ? std::wstring() : std::format(L"{}", y); };
        EXPECT_EQ(L"Di 24.11." + year(2026), text(L"a"));
        EXPECT_EQ(L"So 29.11." + year(2026), text(L"b"));
        EXPECT_EQ(L"Do 29.02." + year(2024), text(L"c"));
    }

    TEST(TaskRows, GroupingKeysRoundTrip)
    {
        for (auto grouping : { TaskGrouping::Project, TaskGrouping::Context, TaskGrouping::Priority, TaskGrouping::Due, TaskGrouping::None })
        {
            EXPECT_EQ(grouping, tasks::GroupingFromKey(tasks::GroupingKey(grouping)));
        }
        EXPECT_EQ(TaskGrouping::Project, tasks::GroupingFromKey(L"unknown"));
    }
}
