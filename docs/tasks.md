# Tasks (todo.txt)

A notebook repository's tasks live in a plain `todo.txt` at its root - the file [Xournal Studio for
Windows](https://github.com/robertkleinschuster/xournal-studio-windows) reads and writes in its Aufgaben pane. The
iPad and iPhone show the same list, change it the same way, and git sync carries it between the devices like every
note. todo.txt is only the file's format: the screen never shows `+`, `@`, `(A)` or `due:` - everything is set with
fields and menus.

## Layers

```
app/Tasks/XSTasksViewController   the list: groups, the round button (Erledigt), swipe actions, context menu,
                                  the bar's "Darstellung" menu (+Actions)
app/Tasks/XSTaskEditViewController the form of a task (new or existing)
app/Tasks/XSTaskList              the core for Objective-C: which todo.txt, reading, every change between syncs
app/Editor/…+Tasks                "Aufgabe zu dieser Seite …", the note's task list as a sheet
app/Library/XSLibraryViewController  the "Aufgaben" button (badge: due today or overdue); todo.txt tapped in the grid
core/model/TodoTxt                one line of todo.txt, read and written exactly (ported from Windows, tested)
core/tasks/TaskFile               line edits that keep the file's encoding, line endings and final newline
core/tasks/TaskRows               rows, grouping, filters, counts, sorting (ported from Windows, tested)
core/tasks/TaskEdit               the form's fields and the line they make; "Erledigte archivieren" (iPad's own, tested)
```

## The same file as the Windows app

`TodoTxt`, `TaskFile` and `TaskRows` are ports of the Windows app's `model/TodoTxt` and `services/tasks` at commit
`1594e0ab` ([core-origin.md](core-origin.md)), with their tests (`tests/core/TodoTxtTests.cpp`, `tests/tasks/`). What
keeps the apps compatible is the file, so the rules are the same:

| | |
|---|---|
| Format | the todo.txt rules: `x` + completion date + creation date, or `(A)` + creation date at the start; the description kept verbatim, other apps' tags included |
| The app's tags | `due:YYYY-MM-DD`, `time:HH:MM` (the due time, apart from `due:` so other apps still read the date), `doc:` (a linked page: the path relative to todo.txt's folder, whitespace, `%` and `#` percent-encoded as UTF-8, `#pN` the 1-based page), `pri:` (a done task's priority) |
| Changes | each re-reads the file and replaces only its own line; a line changed meanwhile (a sync, another app) is not overwritten - the change is refused and the list shows the file again |
| Encoding | UTF-8 with or without byte order mark, UTF-16 with one; written back the same way. Anything else (ANSI, UTF-32) is refused, the file unchanged |
| Completing | `x` + today; the priority moves into `pri:` and comes back on reopening |
| Archiving | "Erledigte archivieren": the done tasks appended to `done.txt` next to todo.txt first, then removed |

Platform differences, none in the file: Windows' `MultiByteToWideChar`/`GetDateFormatEx`/`CompareStringEx` are
replaced by strict UTF-8 in `base/Text` (`FromUtf8Strict`), plain calendar arithmetic (days from the civil date) and
Core Foundation's natural order (`CompareNatural`, as Finder sorts). UTF-16 files are joined from surrogate pairs
(`wchar_t` is UTF-32 here). A due date in another year than today's shows its year ("Mo 01.03.2100").

## Which todo.txt

A folder's list is the todo.txt in the nearest folder at or above it that has one - a repository keeps it at its root,
so every folder inside shows the repository's tasks. Without one: the folder's workspace root (git), else the
library's root; the first task creates the file there. In the library's root, which belongs to no workspace, the list
last shown (else the first found) is taken. The "Darstellung" menu switches between the library's lists
("Aufgabenliste") when there are several.

## The list

- Grouped by **Projekt** (the first `+project`; e.g. a course: GET, Mathe), Kontext, Priorität, Fälligkeit
  (Überfällig, Heute, Morgen, Später), Dokument, or not at all; tasks without one follow ("Ohne Projekt"), done ones
  last ("Erledigt", when shown). Headers count the tasks and the overdue ones.
- Each row: the round button (Erledigt / wieder öffnen), the words, then the due date (red when overdue, orange today
  and tomorrow), the priority, projects and contexts (the grouping's own is the header already) and the linked page;
  the arrow on the right opens that page.
- Tap: edit. Swipe right: Erledigt. Swipe left: Löschen (a tap, never a full swipe) and Seite. Long press: Bearbeiten,
  Verknüpfte Seite öffnen, Erledigt, Priorität, Löschen. Deleting says "Aufgabe gelöscht" with "Widerrufen" (the line
  goes back where it was).
- "Darstellung": Gruppieren nach, Filter (by project, context, priority, due group, document - with the open count),
  Erledigte anzeigen, Erledigte archivieren …, Aufgabenliste. A filtered list starts a new task in its project or
  context. Grouping and "Erledigte anzeigen" are remembered.
- The list follows the file: after a sync pulled it, after a change in the editor's sheet, and at midnight ("heute").

## The form

Aufgabe (the words; Scribble writes into it), Projekte and Kontexte (ticked from the names the list uses, or "Neues
Projekt …" - a typed name becomes one todo.txt can hold: "Mathe A" -> `Mathe-A`), Priorität (A-E, Keine), Fällig am
(tomorrow when switched on) with an optional Uhrzeit, the linked page (removable), Löschen. Saved unchanged, the line
stays byte for byte; changed, only what changed is touched (`TaskEdit`: the words, the projects and contexts that came or
went, `due:`/`time:`/`doc:` when they changed - a tag the app cannot read, `due:morgen`, stays unless the date is set).
A swipe down with changes asks first; a failed write keeps the form open with what was typed.

## In the editor

"Mehr" -> **Aufgabe zu dieser Seite …**: a new task linked to the page in sight (`doc:<path>#pN`, as the Windows app
links); the arrow in the list opens the note there again. **Aufgaben**: the note's task list as a sheet; a task of this
note scrolls to its page, a task of another note opens that note in this editor's place.

## Erinnerungen

"Darstellung" -> **Erinnerungen** (off until switched on; switching on asks iOS for the permission, a refusal offers the
Settings app): every open task with a due date of any todo.txt in the library is announced as a notification at its
time (`time:`), or at 8:00 on its day - a task already past that moment is not announced (the list shows it as
overdue). Title: the words; below: the list (when the library has several) and the projects, "Fällig heute 10:00".
Tapping one opens its list. Kept in step with the files after every change in the app, every sync that pulled and
every return to the foreground (`XSTaskReminders`); iOS keeps at most 64 pending notifications, so the 60 nearest are
scheduled. The Windows app has no reminders; nothing of this is in the file.

## Sync

Every change runs on the git queue between syncs (`XSSyncCenter performBetweenSyncs:`), so todo.txt is never written
while git reads or rewrites it; the workspace syncs 5 s after the last change (`syncSoon:`), so ticking off several
tasks makes one commit. A pull that changed todo.txt shows in the list at once (`XSLibraryDidChange`).

A change to todo.txt on two devices between syncs is a conflict like any file's (git-sync.md): the rebase stops and the
three answers apply - "Beide behalten" keeps the iPad's version as a copy next to it.

## To check on the iPad

The list with a real notebook repository's todo.txt written by the Windows app (links into several folders); a task ticked off on the
iPad arriving on Windows and back; "Aufgabe zu dieser Seite" from the editor and the arrow back to the page; Scribble in
the words field; the form sheet on the iPhone (compact width) and in Split View.
