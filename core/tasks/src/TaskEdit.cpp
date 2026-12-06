#include "xournal/tasks/TaskEdit.h"

#include "xournal/base/Text.h"

#include <algorithm>
#include <format>

namespace xournal::tasks
{
    namespace
    {
        std::optional<wchar_t> PriorityOf(TodoTask const& task)
        {
            if (!task.done) return task.priority;
            auto pri = task.Tag(L"pri");
            if (pri && pri->size() == 1 && (*pri)[0] >= L'A' && (*pri)[0] <= L'Z') return (*pri)[0];
            return std::nullopt;
        }

        // due:, time: and doc: as the form holds them (time: only with a due date).
        std::wstring WithDates(std::wstring description, TaskValues const& shown, TaskValues const& values)
        {
            std::optional<TimeOfDay> time = values.due ? values.time : std::nullopt;
            if (values.due != shown.due)
            {
                description = TodoTxt::SetTag(description, L"due",
                    values.due ? std::optional(TodoTxt::FormatDate(*values.due)) : std::nullopt);
            }
            if (time != shown.time)
            {
                description = TodoTxt::SetTag(description, L"time", time ? std::optional(FormatTime(*time)) : std::nullopt);
            }
            if (values.doc != shown.doc)
            {
                description = TodoTxt::SetTag(description, L"doc", values.doc);
            }
            return description;
        }
    }

    std::wstring FormatTime(TimeOfDay time) { return std::format(L"{:02}:{:02}", time.hour, time.minute); }

    TaskValues ValuesOf(TodoTask const& task)
    {
        TaskValues values;
        values.words = TodoTxt::Words(task);
        values.priority = PriorityOf(task);
        values.projects = task.Projects();
        values.contexts = task.Contexts();
        values.due = task.Due();
        values.time = values.due ? task.Time() : std::nullopt;
        values.doc = task.Tag(L"doc");
        return values;
    }

    TodoTask Created(TaskValues const& values, Date today)
    {
        // The chosen projects and contexts are added unless the words name them already; typed ones stay.
        std::wstring text = TodoTxt::ReplaceContexts(TodoTxt::ReplaceProjects(Trim(values.words), {}, values.projects), {},
            values.contexts);
        TodoTask task = TodoTxt::Create(text, today, std::nullopt);
        task.description = WithDates(task.description, TaskValues{}, values);
        return TodoTxt::WithPriority(task, values.priority);
    }

    TodoTask Edited(TodoTask const& task, TaskValues const& shown, TaskValues const& values)
    {
        if (values == shown) return task;
        TodoTask changed = TodoTxt::WithWords(task, values.words); // unchanged words: the line as it is
        std::wstring description = TodoTxt::ReplaceProjects(changed.description, shown.projects, values.projects);
        description = TodoTxt::ReplaceContexts(description, shown.contexts, values.contexts);
        changed.description = WithDates(description, shown, values);
        return values.priority == shown.priority ? changed : TodoTxt::WithPriority(changed, values.priority);
    }

    size_t ArchiveDone(TaskFile& todo, TaskFile& done)
    {
        size_t moved = 0;
        for (auto const& line : todo.ReadLines())
        {
            auto task = TodoTxt::Parse(line);
            if (!task || !task->done) continue;
            done.Append(line);              // first into done.txt: a failure leaves the task where it was
            if (todo.Remove(line)) ++moved; // gone meanwhile (another app, a sync): it is in done.txt once, as written
        }
        return moved;
    }
}
