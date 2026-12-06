// GitCredentials in the Keychain (Security framework): generic passwords, service = the target name
// ("git:https://github.com"), account = the user name, data = the password or token (UTF-8). Available after the first
// unlock - a sync in the background (the app's final push) must read it - and only on this device (not in backups).

#include "xournal/git/GitCredentials.h"

#include "LibGit2.h"

#include "xournal/base/Log.h"

#import <Foundation/Foundation.h>
#import <Security/Security.h>

#include <format>

namespace xournal::git::GitCredentials
{
    namespace
    {
        NSString* String(std::string const& text) { return [[NSString alloc] initWithUTF8String:text.c_str()] ?: @""; }

        [[noreturn]] void ThrowStatus(std::string const& step, OSStatus status)
        {
            std::string message = std::format("keychain {}: OSStatus {}", step, static_cast<int>(status));
            LogError(message);
            throw SyncError(message, Failure::Other, status, false);
        }

        // The stored credential under one target name; nothing when there is none.
        std::optional<Credential> Read(std::string const& target)
        {
            NSDictionary* query = @{
                (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                (__bridge id)kSecAttrService: String(target),
                (__bridge id)kSecReturnAttributes: @YES,
                (__bridge id)kSecReturnData: @YES,
                (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
            };
            CFTypeRef result = nullptr;
            OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
            if (status == errSecItemNotFound)
            {
                return std::nullopt;
            }
            if (status != errSecSuccess)
            {
                ThrowStatus("read " + target, status);
            }
            NSDictionary* item = (__bridge_transfer NSDictionary*)result;
            NSString* account = item[(__bridge id)kSecAttrAccount];
            NSData* secret = item[(__bridge id)kSecValueData];
            Credential credential;
            credential.userName = account ? account.UTF8String : "";
            credential.password = secret ? std::string(static_cast<char const*>(secret.bytes), secret.length) : "";
            return credential;
        }

        void Delete(std::string const& target)
        {
            NSDictionary* query = @{
                (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                (__bridge id)kSecAttrService: String(target),
            };
            OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query);
            if (status != errSecSuccess && status != errSecItemNotFound)
            {
                ThrowStatus("delete " + target, status);
            }
        }
    }

    Credential Get(std::string const& url, std::string const& userNameFromUrl)
    {
        for (std::string const& target : Targets(url, userNameFromUrl))
        {
            if (std::optional<Credential> found = Read(target))
            {
                if (found->userName.empty()) found->userName = userNameFromUrl;
                return *found;
            }
        }
        git2::Throw(std::format("Keine Git-Anmeldung für {} gespeichert. Unter Synchronisierung → Details → "
            "„Anmeldung ändern …“ Benutzername und Token eingeben.", Host(url)), Failure::SignIn);
    }

    void Store(std::string const& url, Credential const& credential)
    {
        std::string target = Targets(url, "").back();
        Delete(target);
        NSData* secret = [NSData dataWithBytes:credential.password.data() length:credential.password.size()];
        NSDictionary* item = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: String(target),
            (__bridge id)kSecAttrAccount: String(credential.userName),
            (__bridge id)kSecAttrLabel: String(target),
            (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            (__bridge id)kSecValueData: secret,
        };
        OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, nullptr);
        if (status != errSecSuccess)
        {
            ThrowStatus("store " + target, status);
        }
        Log(std::format("git: sign-in stored for {}", target));
    }

    void Remove(std::string const& url)
    {
        Delete(Targets(url, "").back());
    }
}
