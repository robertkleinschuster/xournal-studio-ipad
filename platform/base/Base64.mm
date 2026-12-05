// base/Base64.h on Apple's platforms: Foundation's NSData base64 (whitespace and line breaks ignored when reading, as
// CryptStringToBinary's CRYPT_STRING_BASE64 does).
#include "xournal/base/Base64.h"

#include "xournal/base/Text.h"

#import <Foundation/Foundation.h>

namespace xournal
{
    std::wstring Base64Encode(std::span<std::uint8_t const> data)
    {
        @autoreleasepool
        {
            NSData* d = [NSData dataWithBytesNoCopy:const_cast<std::uint8_t*>(data.data()) length:data.size() freeWhenDone:NO];
            NSString* s = [d base64EncodedStringWithOptions:0];
            return FromUtf8(std::string_view(s.UTF8String));
        }
    }

    std::optional<std::vector<std::uint8_t>> Base64Decode(std::wstring_view text)
    {
        @autoreleasepool
        {
            std::string ascii = ToUtf8(text);
            NSString* s = [[NSString alloc] initWithBytes:ascii.data() length:ascii.size() encoding:NSUTF8StringEncoding];
            NSData* d = s ? [[NSData alloc] initWithBase64EncodedString:s options:NSDataBase64DecodingIgnoreUnknownCharacters] : nil;
            if (!d)
            {
                return std::nullopt;
            }
            auto const* bytes = static_cast<std::uint8_t const*>(d.bytes);
            return std::vector<std::uint8_t>(bytes, bytes + d.length);
        }
    }
}
