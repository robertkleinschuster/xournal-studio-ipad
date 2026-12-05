#pragma once

// Base64 as Xournal++ stores pictures in .xopp files (RFC 4648, no line breaks when writing; whitespace ignored when
// reading). Windows: CryptBinaryToString / CryptStringToBinary.

#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace xournal
{
    std::wstring Base64Encode(std::span<std::uint8_t const> data);

    /// The decoded bytes; nothing when the text is not base64.
    std::optional<std::vector<std::uint8_t>> Base64Decode(std::wstring_view text);
}
