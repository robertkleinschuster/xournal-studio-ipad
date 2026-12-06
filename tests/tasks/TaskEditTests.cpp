// TaskEdit: the form's fields and the lines they make - a new task, an edit that touches only what changed, archiving.

#include "TestSupport.h"

#include "xournal/tasks/TaskEdit.h"

#include <gtest/gtest.h>

namespace xournal::tests
{
    using namespace xournal::tasks;

    namespace
    {
        constexpr Date Today{ 2026, 12, 6 };

        TodoTask Line(wchar_t const* line) { return *TodoTxt::Parse(line); }
    }

    TEST(TaskEdit, ANewTaskHasItsFieldsInTodoTxtNotation)
    {
        TaskValues values;
        values.words = L" Zeigerdiagramme üben ";
        values.projects = { L"GET" };
        values.contexts = { L"VO-Prüfung" };
        values.priority = L'B';
        values.due = Date{ 2026, 12, 10 };
        values.time = TimeOfDay{ 9, 5 };
        values.doc = L"GET/UE/09_Komplex_Rechnen_II_Angabe.xopp#p13";
        EXPECT_EQ(L"(B) 2026-12-06 Zeigerdiagramme üben +GET @VO-Prüfung due:2026-12-10 time:09:05 "
                  L"doc:GET/UE/09_Komplex_Rechnen_II_Angabe.xopp#p13",
            Created(values, Today).ToString());

        // Typed projects stay where they were typed and are not added twice; a time without a date is not written.
        TaskValues typed;
        typed.words = L"Blatt 3 +Mathe";
        typed.projects = { L"Mathe" };
        typed.time = TimeOfDay{ 10, 0 };
        EXPECT_EQ(L"2026-12-06 Blatt 3 +Mathe", Created(typed, Today).ToString());
    }

    TEST(TaskEdit, FieldsAreReadFromTheLine)
    {
        auto values = ValuesOf(Line(L"x 2026-11-30 2026-11-04 Polynomdivision +Mathe @uni due:2026-11-14 time:8:15 pri:A doc:a.xopp#p2"));
        EXPECT_EQ(L"Polynomdivision", values.words);
        EXPECT_EQ(std::optional<wchar_t>(L'A'), values.priority); // a done task's priority from pri:
        EXPECT_EQ(std::vector<std::wstring>{ L"Mathe" }, values.projects);
        EXPECT_EQ(std::vector<std::wstring>{ L"uni" }, values.contexts);
        EXPECT_EQ((Date{ 2026, 11, 14 }), values.due);
        EXPECT_EQ((TimeOfDay{ 8, 15 }), values.time);
        EXPECT_EQ(L"a.xopp#p2", values.doc);
        EXPECT_FALSE(ValuesOf(Line(L"a time:10:00")).time); // a time without a due date is no field
    }

    TEST(TaskEdit, AnUnchangedFormKeepsTheLine)
    {
        for (auto line : { L"2026-11-05 GET Alt Klausuren anschauen +GET",
                 L"(A) 2026-11-06 Polynomdivision  +Mathe @uni due:morgen kapitel:3",
                 L"x 2026-11-30 2026-11-04 Trigonometrie wiederholen pri:C time:9:05 due:2026-11-30" })
        {
            TodoTask task = Line(line);
            TaskValues shown = ValuesOf(task);
            EXPECT_EQ(line, Edited(task, shown, shown).ToString());
        }
    }

    TEST(TaskEdit, AnEditTouchesOnlyWhatChanged)
    {
        TodoTask task = Line(L"2026-12-02 Wichtige Zusammenhänge +GET @VO-Prüfung doc:GET/VO/GET_EEE_WS2627_VO18_pre.xopp#p14 kapitel:3");
        TaskValues shown = ValuesOf(task);

        TaskValues values = shown;
        values.due = Date{ 2026, 12, 18 };
        values.time = TimeOfDay{ 14, 0 };
        EXPECT_EQ(L"2026-12-02 Wichtige Zusammenhänge +GET @VO-Prüfung doc:GET/VO/GET_EEE_WS2627_VO18_pre.xopp#p14 kapitel:3 "
                  L"due:2026-12-18 time:14:00",
            Edited(task, shown, values).ToString());

        values = shown;
        values.projects = { L"GET", L"Mathe" };
        values.contexts = {};
        values.doc.reset();
        values.priority = L'A';
        EXPECT_EQ(L"(A) 2026-12-02 Wichtige Zusammenhänge +GET +Mathe kapitel:3", Edited(task, shown, values).ToString());

        values = shown;
        values.words = L"Zusammenhänge lernen kapitel:3"; // other apps' tags are words the person sees and edits
        EXPECT_EQ(L"2026-12-02 Zusammenhänge lernen kapitel:3 +GET @VO-Prüfung doc:GET/VO/GET_EEE_WS2627_VO18_pre.xopp#p14",
            Edited(task, shown, values).ToString());
    }

    TEST(TaskEdit, RemovingTheDueDateRemovesItsTime)
    {
        TodoTask task = Line(L"2026-11-01 GET HÜ Abgabe due:2026-11-05 time:18:00");
        TaskValues shown = ValuesOf(task);
        TaskValues values = shown;
        values.due.reset();
        EXPECT_EQ(L"2026-11-01 GET HÜ Abgabe", Edited(task, shown, values).ToString());

        // A due tag the app cannot read is kept while the date field is left alone.
        TodoTask unreadable = Line(L"a due:morgen");
        TaskValues kept = ValuesOf(unreadable);
        kept.priority = L'C';
        EXPECT_EQ(L"(C) a due:morgen", Edited(unreadable, ValuesOf(unreadable), kept).ToString());
    }

    TEST(TaskEdit, ArchivingMovesTheDoneTasks)
    {
        TempFolder temp;
        WriteBytes(temp / L"todo.txt", "x 2026-11-01 a\r\nb\r\nx 2026-11-02 c\r\n");
        WriteBytes(temp / L"done.txt", "x 2026-10-01 alt\n");
        TaskFile todo(temp / L"todo.txt"), done(temp / L"done.txt");
        EXPECT_EQ(2u, ArchiveDone(todo, done));
        EXPECT_EQ("b\r\n", ReadText(temp / L"todo.txt"));
        EXPECT_EQ("x 2026-10-01 alt\nx 2026-11-01 a\nx 2026-11-02 c\n", ReadText(temp / L"done.txt"));
        EXPECT_EQ(0u, ArchiveDone(todo, done));
    }
}
