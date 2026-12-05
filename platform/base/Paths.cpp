// base/Paths.h on Apple's platforms. Paths are POSIX paths, compared exactly (iOS's file system is case-sensitive).
// References written on Windows may hold backslashes or drive letters: a backslash counts as a separator and "X:" as a
// root, so a reference from a Windows machine still finds a file next to the document (References' fallback).
#include "xournal/base/Paths.h"

#include "Errors.h"
#include "xournal/base/Text.h"

#include <sys/stat.h>

#include <cerrno>
#include <format>

namespace xournal::Paths
{
    namespace
    {
        std::wstring Slashes(std::wstring text)
        {
            for (auto& c : text)
            {
                if (c == L'\\')
                {
                    c = L'/';
                }
            }
            return text;
        }
    }

    path Full(path const& p)
    {
        path q(Slashes(p.wstring()));
        if (q.is_relative())
        {
            std::error_code ec;
            path cwd = std::filesystem::current_path(ec);
            if (ec)
            {
                errno = ec.value();
                apple::ThrowErrno("current directory");
            }
            q = cwd / q;
        }
        return q.lexically_normal();
    }

    bool Same(path const& a, path const& b) { return WithoutTrailingSeparator(a) == WithoutTrailingSeparator(b); }

    path WithoutTrailingSeparator(path const& p)
    {
        std::string full = Full(p).native();
        while (full.size() > 1 && full.back() == '/')
        {
            full.pop_back();
        }
        return full;
    }

    bool IsAtOrBelow(path const& p, path const& item)
    {
        std::string full = WithoutTrailingSeparator(p).native(), at = WithoutTrailingSeparator(item).native();
        if (full == at)
        {
            return true;
        }
        if (at == "/")
        {
            return true;
        }
        return full.size() > at.size() && full.compare(0, at.size(), at) == 0 && full[at.size()] == '/';
    }

    path DirectoryOf(path const& file) { return Full(file).parent_path(); }

    path Relative(path const& base, path const& target)
    {
        path from = WithoutTrailingSeparator(base), to = WithoutTrailingSeparator(target);
        if (from == to)
        {
            return ".";
        }
        path r = to.lexically_relative(from);
        return r.empty() ? to : r;
    }

    bool IsRooted(std::wstring const& p)
    {
        if (p.empty())
        {
            return false;
        }
        if (p[0] == L'/' || p[0] == L'\\')
        {
            return true;
        }
        // a Windows drive ("C:\x", "C:/x") from a file written there
        return p.size() >= 2 && p[1] == L':' && ((p[0] >= L'A' && p[0] <= L'Z') || (p[0] >= L'a' && p[0] <= L'z'));
    }

    std::wstring WithForwardSlashes(path const& p) { return Slashes(p.wstring()); }

    bool FileExists(path const& p)
    {
        struct stat st{};
        if (::stat(p.c_str(), &st) == 0)
        {
            return S_ISREG(st.st_mode);
        }
        if (errno == ENOENT || errno == ENOTDIR)
        {
            return false;
        }
        apple::ThrowErrno(std::format("stat {}", p.string()));
    }
}
