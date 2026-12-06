// Ported from Xournal Studio for Windows' tests/services/TaskFileTests.cpp: line edits keep the file's format.

#include "TestSupport.h"

#include "xournal/base/Error.h"
#include "xournal/tasks/TaskFile.h"

#include <gtest/gtest.h>

#include <cerrno>

namespace xournal::tests
{
    using xournal::tasks::TaskFile;

    TEST(TaskFile, ChangesTouchOnlyTheirLineAndKeepTheFormat)
    {
        TempFolder temp;
        auto path = temp / L"todo.txt";
        WriteBytes(path, "a\r\nb\r\nc"); // CRLF, no final newline
        TaskFile file(path);

        EXPECT_TRUE(file.Replace(L"b", L"x 2026-11-15 b"));
        EXPECT_FALSE(file.Replace(L"b", L"never")); // already changed (e.g. by another app)
        file.Append(L"d");
        EXPECT_TRUE(file.Remove(L"a"));
        EXPECT_FALSE(file.Remove(L"a"));
        EXPECT_EQ("x 2026-11-15 b\r\nc\r\nd", ReadText(path));
        EXPECT_FALSE(std::filesystem::exists(path.wstring() + L"~"));

        auto fresh = temp / L"neu" / L"todo.txt";
        std::filesystem::create_directories(fresh.parent_path());
        EXPECT_FALSE(TaskFile(fresh).Exists());
        EXPECT_TRUE(TaskFile(fresh).ReadLines().empty());
        TaskFile(fresh).Append(L"2026-11-15 erste");
        EXPECT_EQ("2026-11-15 erste\n", ReadText(fresh));
        EXPECT_EQ(std::vector<std::wstring>{ L"2026-11-15 erste" }, TaskFile(fresh).ReadLines());
    }

    TEST(TaskFile, EachChangeReadsTheFileAgain)
    {
        TempFolder temp;
        auto path = temp / L"todo.txt";
        WriteBytes(path, "a\n");
        TaskFile file(path);
        WriteBytes(path, "a\nvon woanders\n"); // a git pull or another app wrote meanwhile

        file.Append(L"b");

        EXPECT_EQ("a\nvon woanders\nb\n", ReadText(path));
    }

    TEST(TaskFile, ByteOrderMarkStays)
    {
        TempFolder temp;
        auto path = temp / L"bom.txt";
        WriteBytes(path, "\xEF\xBB\xBF" "a\n");
        TaskFile(path).Replace(L"a", L"ä");
        EXPECT_EQ("\xEF\xBB\xBF" "\xC3\xA4\n", ReadText(path));
    }

    TEST(TaskFile, Utf16StaysAndAnsiIsRefusedUnchanged)
    {
        TempFolder temp;
        auto utf16 = temp / L"u16.txt";
        // UTF-16 LE with its mark, as Windows' Notepad writes "Unicode" (wchar_t is UTF-32 here: the bytes spelled out)
        WriteBytes(utf16, std::string("\xFF\xFE" "G\0E\0T\0 \0H\0\xDC\0\r\0\n\0", 18));
        EXPECT_TRUE(TaskFile(utf16).Replace(L"GET HÜ", L"x GET HÜ"));
        EXPECT_EQ(std::string("\xFF\xFE" "x\0 \0G\0E\0T\0 \0H\0\xDC\0\r\0\n\0", 22), ReadText(utf16));

        // beyond the basic plane: a surrogate pair in the file, one character in the line, a pair again when written
        auto pair = temp / L"pair.txt";
        WriteBytes(pair, std::string("\xFE\xFF" "\xD8\x3D\xDE\x00\0\n", 8)); // big-endian U+1F600
        ASSERT_EQ(std::vector<std::wstring>{ std::wstring(1, static_cast<wchar_t>(0x1F600)) }, TaskFile(pair).ReadLines());
        TaskFile(pair).Append(L"a");
        EXPECT_EQ(std::string("\xFE\xFF" "\xD8\x3D\xDE\x00\0\n\0a\0\n", 12), ReadText(pair));

        auto ansi = temp / L"ansi.txt";
        std::string latin1 = "H\xDC\n"; // "HÜ" in Windows-1252
        WriteBytes(ansi, latin1);
        try
        {
            TaskFile(ansi).Replace(L"x", L"y");
            FAIL() << "an ANSI file was accepted";
        }
        catch (Error const& e)
        {
            EXPECT_EQ(EINVAL, e.Code());
        }
        EXPECT_EQ(latin1, ReadText(ansi));
    }

    TEST(TaskFile, EmptyAndSingleLineFiles)
    {
        TempFolder temp;
        auto empty = temp / L"empty.txt";
        WriteBytes(empty, "");
        EXPECT_TRUE(TaskFile(empty).ReadLines().empty());
        TaskFile(empty).Append(L"a");
        EXPECT_EQ("a\n", ReadText(empty));

        auto blank = temp / L"blank.txt";
        WriteBytes(blank, "\n");
        EXPECT_EQ(std::vector<std::wstring>{ L"" }, TaskFile(blank).ReadLines());
    }

    // A deletion undone puts the line back where it was (the iPad's "Widerrufen"); past the end it goes last.
    TEST(TaskFile, InsertPutsALineBackAtItsPlace)
    {
        TempFolder temp;
        auto path = temp / L"todo.txt";
        WriteBytes(path, "a\r\nc\r\n");
        TaskFile(path).Insert(1, L"b");
        TaskFile(path).Insert(99, L"d");
        EXPECT_EQ("a\r\nb\r\nc\r\nd\r\n", ReadText(path));
    }
}
