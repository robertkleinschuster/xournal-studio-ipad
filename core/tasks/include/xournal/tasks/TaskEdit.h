#pragma once

// A task as the form shows it (its fields; todo.txt stays the file's notation) and the line a changed form makes - the
// rules of Xournal Studio for Windows' TaskCommands::Add / Edit, here in the core so they are unit-tested:
// - a new task: the words, the chosen projects and contexts (unless the words name them already), today as its
//   creation date, then due:, time:, doc: and the priority;
// - an edited task: only what changed is touched - the words (TodoTxt::WithWords), the projects and contexts that came
//   or went, due:/time:/doc: when they changed (a tag the app cannot read, "due:morgen", stays unless it is changed),
//   the priority (a done task's in pri:). A form saved unchanged gives the line back as it was.
//
// And "Erledigte archivieren": the done tasks moved to done.txt next to todo.txt, as todo.txt tools archive.

#include "xournal/model/TodoTxt.h"
#include "xournal/tasks/TaskFile.h"

#include <optional>
#include <string>
#include <vector>

namespace xournal::tasks
{
    struct TaskValues
    {
        std::wstring words;                    // TodoTxt::Words
        std::optional<wchar_t> priority;       // A-Z (a done task's from pri:)
        std::vector<std::wstring> projects;    // without '+', in the line's order
        std::vector<std::wstring> contexts;    // without '@'
        std::optional<Date> due;
        std::optional<TimeOfDay> time;         // only with a due date
        std::optional<std::wstring> doc;       // the doc: tag's value as written (TodoTxt::DocumentLink); none: no link

        bool operator==(TaskValues const&) const = default;
    };

    /// The fields of a task.
    TaskValues ValuesOf(TodoTask const& task);

    /// A new task from the form, created `today`. The words must not be empty (nothing to show otherwise).
    TodoTask Created(TaskValues const& values, Date today);

    /// The task with the form's changes: `shown` is what the form showed (ValuesOf), `values` what it holds now.
    TodoTask Edited(TodoTask const& task, TaskValues const& shown, TaskValues const& values);

    /// time:'s value as the app writes it ("09:05").
    std::wstring FormatTime(TimeOfDay time);

    /// Moves the done tasks of `todo` to the end of `done` (each appended there first, then removed from todo.txt, so
    /// nothing is lost when a step fails; a line changed meanwhile stays). The number moved.
    size_t ArchiveDone(TaskFile& todo, TaskFile& done);
}
