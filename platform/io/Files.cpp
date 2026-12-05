// io/Files.h on Apple's platforms (POSIX): write "<file>~" completely (fsync), then rename it over the file.
#include "xournal/io/Files.h"

#include "../base/Errors.h"
#include "xournal/base/Log.h"

#include <copyfile.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cerrno>
#include <format>

namespace xournal::io::Files
{
    namespace
    {
        std::string Name(std::filesystem::path const& p) { return p.string(); }

        struct Fd
        {
            int fd = -1;
            ~Fd()
            {
                if (fd >= 0 && ::close(fd) != 0)
                {
                    LogError(std::format("close: errno {}", errno));
                }
            }
        };

        void WriteAll(std::filesystem::path const& p, std::span<std::uint8_t const> data)
        {
            Fd f{ ::open(p.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644) };
            if (f.fd < 0)
            {
                apple::ThrowErrno(std::format("open {}", Name(p)));
            }
            size_t done = 0;
            while (done < data.size())
            {
                ssize_t n = ::write(f.fd, data.data() + done, data.size() - done);
                if (n < 0 && errno == EINTR)
                {
                    continue;
                }
                if (n < 0)
                {
                    apple::ThrowErrno(std::format("write {}", Name(p)));
                }
                done += static_cast<size_t>(n);
            }
            if (::fsync(f.fd) != 0)
            {
                apple::ThrowErrno(std::format("flush {}", Name(p)));
            }
            int fd = f.fd;
            f.fd = -1;
            if (::close(fd) != 0)
            {
                apple::ThrowErrno(std::format("close {}", Name(p)));
            }
        }
    }

    std::vector<std::uint8_t> ReadAll(std::filesystem::path const& file)
    {
        Fd f{ ::open(file.c_str(), O_RDONLY | O_CLOEXEC) };
        if (f.fd < 0)
        {
            apple::ThrowErrno(std::format("open {}", Name(file)));
        }
        struct stat st{};
        if (::fstat(f.fd, &st) != 0)
        {
            apple::ThrowErrno(std::format("size of {}", Name(file)));
        }
        std::vector<std::uint8_t> data(static_cast<size_t>(st.st_size));
        size_t done = 0;
        while (done < data.size())
        {
            ssize_t n = ::read(f.fd, data.data() + done, data.size() - done);
            if (n < 0 && errno == EINTR)
            {
                continue;
            }
            if (n < 0)
            {
                apple::ThrowErrno(std::format("read {}", Name(file)));
            }
            if (n == 0)
            {
                break; // shrank while reading
            }
            done += static_cast<size_t>(n);
        }
        data.resize(done);
        return data;
    }

    void WriteReplacing(std::filesystem::path const& file, std::span<std::uint8_t const> data)
    {
        std::filesystem::path temp = file;
        temp += "~";
        try
        {
            WriteAll(temp, data);
            if (::rename(temp.c_str(), file.c_str()) != 0)
            {
                apple::ThrowErrno(std::format("replace {} with {}", Name(file), Name(temp)));
            }
        }
        catch (...)
        {
            if (::unlink(temp.c_str()) != 0 && errno != ENOENT)
            {
                LogError(std::format("{} was left behind: errno {}", Name(temp), errno));
            }
            throw;
        }
    }

    void CopyNew(std::filesystem::path const& from, std::filesystem::path const& to)
    {
        if (::copyfile(from.c_str(), to.c_str(), nullptr, COPYFILE_DATA | COPYFILE_EXCL) != 0)
        {
            apple::ThrowErrno(std::format("copy {} to {}", Name(from), Name(to)));
        }
    }

    void Delete(std::filesystem::path const& file)
    {
        if (::unlink(file.c_str()) != 0)
        {
            apple::ThrowErrno(std::format("delete {}", Name(file)));
        }
    }
}
