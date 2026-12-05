// base/Log.h on Apple's platforms: lines with time and thread to the chosen file (UTF-8, appended) and, for errors,
// the error sink; with no file, lines go to stderr (the system log of an app).
#include "xournal/base/Log.h"

#include "xournal/base/Error.h"
#include "xournal/base/Text.h"

#include <pthread.h>

#include <chrono>
#include <cstdio>
#include <ctime>
#include <format>
#include <mutex>

namespace xournal
{
    namespace
    {
        std::mutex lock;
        std::string file;                                   // UTF-8; empty: stderr
        std::function<void(std::string_view)> errorSink;

        void Write(std::string_view level, std::string_view text)
        {
            auto now = std::chrono::system_clock::now();
            std::time_t t = std::chrono::system_clock::to_time_t(now);
            std::tm local{};
            localtime_r(&t, &local);
            auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count() % 1000;
            std::uint64_t thread = 0;
            pthread_threadid_np(nullptr, &thread);
            std::string line = std::format("{:04}-{:02}-{:02} {:02}:{:02}:{:02}.{:03} [{}] {}{}\n", local.tm_year + 1900,
                local.tm_mon + 1, local.tm_mday, local.tm_hour, local.tm_min, local.tm_sec, ms, thread, level, text);
            std::lock_guard guard(lock);
            if (FILE* f = file.empty() ? nullptr : std::fopen(file.c_str(), "a"))
            {
                std::fwrite(line.data(), 1, line.size(), f);
                std::fclose(f);
            }
            else
            {
                std::fwrite(line.data(), 1, line.size(), stderr);
            }
        }
    }

    void SetLogFile(std::wstring path)
    {
        std::lock_guard guard(lock);
        file = ToUtf8(path);
    }

    void SetErrorSink(std::function<void(std::string_view line)> sink)
    {
        std::lock_guard guard(lock);
        errorSink = std::move(sink);
    }

    void Log(std::string_view text) { Write("", text); }

    void LogError(std::string_view text)
    {
        Write("ERROR ", text);
        std::function<void(std::string_view)> sink;
        {
            std::lock_guard guard(lock);
            sink = errorSink;
        }
        if (sink)
        {
            sink(text);
        }
    }

    void LogException(std::string_view context, std::exception_ptr error)
    {
        try
        {
            if (error)
            {
                std::rethrow_exception(error);
            }
            LogError(std::format("{}: no exception", context));
        }
        catch (Error const& e)
        {
            LogError(std::format("{}: xournal::Error {}: {}", context, e.Code(), e.what()));
        }
        catch (std::exception const& e)
        {
            LogError(std::format("{}: {}", context, e.what()));
        }
        catch (...)
        {
            LogError(std::format("{}: unknown exception", context));
        }
    }
}
