// GitCredentials: the target names (portable); the Keychain itself is in GitCredentialsKeychain.mm.

#include "xournal/git/GitCredentials.h"

#include "LibGit2.h"

#include <cctype>
#include <format>

namespace xournal::git::GitCredentials
{
    namespace
    {
        struct Remote
        {
            std::string scheme;
            std::string host;
            std::string hostAndPort; // the port only when it is not the scheme's default
            std::string path;        // "/owner/repo" (no ".git", no trailing "/"); may be empty
        };

        std::string Lower(std::string text)
        {
            for (char& c : text) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            return text;
        }

        // scheme://[user[:password]@]host[:port][/path] - the parts git's credential names use.
        Remote Crack(std::string const& url)
        {
            size_t schemeEnd = url.find("://");
            if (schemeEnd == std::string::npos || schemeEnd == 0)
            {
                git2::Throw(std::format("Die Adresse „{}“ ist keine gültige URL (https://…).", url));
            }
            Remote remote;
            remote.scheme = Lower(url.substr(0, schemeEnd));
            size_t start = schemeEnd + 3;
            size_t end = url.find_first_of("/?#", start);
            std::string authority = url.substr(start, end == std::string::npos ? std::string::npos : end - start);
            if (end != std::string::npos && url[end] == '/')
            {
                size_t pathEnd = url.find_first_of("?#", end);
                remote.path = url.substr(end, pathEnd == std::string::npos ? std::string::npos : pathEnd - end);
                while (remote.path.ends_with("/")) remote.path.pop_back();
                if (remote.path.ends_with(".git")) remote.path.resize(remote.path.size() - 4);
            }
            if (size_t at = authority.rfind('@'); at != std::string::npos)
            {
                authority = authority.substr(at + 1);
            }
            std::string port;
            if (authority.starts_with("["))
            {
                size_t close = authority.find(']');
                remote.host = authority.substr(0, close == std::string::npos ? std::string::npos : close + 1);
                if (close != std::string::npos && close + 1 < authority.size() && authority[close + 1] == ':')
                {
                    port = authority.substr(close + 2);
                }
            }
            else if (size_t colon = authority.find(':'); colon != std::string::npos)
            {
                remote.host = authority.substr(0, colon);
                port = authority.substr(colon + 1);
            }
            else
            {
                remote.host = authority;
            }
            if (remote.host.empty())
            {
                git2::Throw(std::format("Die Adresse „{}“ nennt keinen Server.", url));
            }
            remote.host = Lower(remote.host);
            std::string defaultPort = remote.scheme == "https" ? "443" : remote.scheme == "http" ? "80" : "";
            remote.hostAndPort = remote.host + (port.empty() || port == defaultPort ? "" : ":" + port);
            return remote;
        }
    }

    std::vector<std::string> Targets(std::string const& url, std::string const& userNameFromUrl)
    {
        Remote remote = Crack(url);
        std::vector<std::string> targets;
        if (!remote.path.empty())
        {
            targets.push_back(RepositoryTarget(url));
        }
        if (!userNameFromUrl.empty())
        {
            targets.push_back(std::format("git:{}://{}@{}", remote.scheme, userNameFromUrl, remote.hostAndPort));
        }
        targets.push_back(std::format("git:{}://{}", remote.scheme, remote.hostAndPort));
        return targets;
    }

    std::string RepositoryTarget(std::string const& url)
    {
        Remote remote = Crack(url);
        return std::format("git:{}://{}{}", remote.scheme, remote.hostAndPort, remote.path);
    }

    std::string Host(std::string const& url)
    {
        return Crack(url).host;
    }

    CredentialProvider FromKeychain()
    {
        return [](std::string const& url, std::string const& userNameFromUrl) { return Get(url, userNameFromUrl); };
    }
}
