// base/Text.h's platform part on Apple's platforms. wchar_t is UTF-32 here (UTF-16 on Windows): the core
// treats a wstring as text, never as UTF-16 code units, so only these functions differ.
#include "xournal/base/Text.h"

#include <CoreFoundation/CoreFoundation.h>

#include <memory>
#include <utility>

namespace xournal
{
    namespace
    {
        constexpr char32_t Replacement = 0xFFFD; // invalid input becomes U+FFFD, as Windows' conversions do

        bool Valid(char32_t c) { return c < 0x110000 && !(c >= 0xD800 && c <= 0xDFFF); }

        struct CFRelease_
        {
            void operator()(CFTypeRef r) const { CFRelease(r); }
        };
        using CFStr = std::unique_ptr<std::remove_pointer_t<CFStringRef>, CFRelease_>;

        CFStr ToCF(std::wstring_view text)
        {
            static_assert(sizeof(wchar_t) == 4);
            CFStringRef s = CFStringCreateWithBytes(nullptr, reinterpret_cast<UInt8 const*>(text.data()),
                static_cast<CFIndex>(text.size() * 4), kCFStringEncodingUTF32LE, false);
            if (!s) // unpaired surrogates or values beyond Unicode: compare what is valid
            {
                std::wstring clean(text);
                for (auto& c : clean)
                {
                    if (!Valid(static_cast<char32_t>(c)))
                    {
                        c = static_cast<wchar_t>(Replacement);
                    }
                }
                s = CFStringCreateWithBytes(nullptr, reinterpret_cast<UInt8 const*>(clean.data()),
                    static_cast<CFIndex>(clean.size() * 4), kCFStringEncodingUTF32LE, false);
            }
            return CFStr(s);
        }
    }

    std::string ToUtf8(std::wstring_view text)
    {
        std::string out;
        out.reserve(text.size());
        for (wchar_t w : text)
        {
            char32_t c = static_cast<char32_t>(w);
            if (!Valid(c))
            {
                c = Replacement;
            }
            if (c < 0x80)
            {
                out += static_cast<char>(c);
            }
            else if (c < 0x800)
            {
                out += static_cast<char>(0xC0 | (c >> 6));
                out += static_cast<char>(0x80 | (c & 0x3F));
            }
            else if (c < 0x10000)
            {
                out += static_cast<char>(0xE0 | (c >> 12));
                out += static_cast<char>(0x80 | ((c >> 6) & 0x3F));
                out += static_cast<char>(0x80 | (c & 0x3F));
            }
            else
            {
                out += static_cast<char>(0xF0 | (c >> 18));
                out += static_cast<char>(0x80 | ((c >> 12) & 0x3F));
                out += static_cast<char>(0x80 | ((c >> 6) & 0x3F));
                out += static_cast<char>(0x80 | (c & 0x3F));
            }
        }
        return out;
    }

    namespace
    {
        // One UTF-8 sequence at text[i]: its character and length, or length 0 (not UTF-8: a bad lead or continuation
        // byte, truncated, overlong, a surrogate or beyond U+10FFFF).
        std::pair<char32_t, int> Decode(std::string_view text, size_t i)
        {
            auto b = static_cast<unsigned char>(text[i]);
            int length = b < 0x80 ? 1 : (b >> 5) == 0x6 ? 2 : (b >> 4) == 0xE ? 3 : (b >> 3) == 0x1E ? 4 : 0;
            char32_t c = length == 1 ? b : length == 2 ? b & 0x1F : length == 3 ? b & 0x0F : b & 0x07;
            bool ok = length > 0 && i + length <= text.size();
            for (int k = 1; ok && k < length; ++k)
            {
                auto n = static_cast<unsigned char>(text[i + k]);
                ok = (n & 0xC0) == 0x80;
                c = (c << 6) | (n & 0x3F);
            }
            ok = ok && Valid(c) && !(length == 2 && c < 0x80) && !(length == 3 && c < 0x800) && !(length == 4 && c < 0x10000);
            return { c, ok ? length : 0 };
        }
    }

    std::optional<std::wstring> FromUtf8Strict(std::string_view text)
    {
        std::wstring out;
        out.reserve(text.size());
        for (size_t i = 0; i < text.size();)
        {
            auto [c, length] = Decode(text, i);
            if (length == 0)
            {
                return std::nullopt;
            }
            out += static_cast<wchar_t>(c);
            i += length;
        }
        return out;
    }

    std::wstring FromUtf8(std::string_view text)
    {
        std::wstring out;
        out.reserve(text.size());
        for (size_t i = 0; i < text.size();)
        {
            auto [c, length] = Decode(text, i);
            out += static_cast<wchar_t>(length ? c : Replacement);
            i += length ? length : 1;
        }
        return out;
    }

    int CompareIgnoreCase(std::wstring_view a, std::wstring_view b)
    {
        CFStr x = ToCF(a), y = ToCF(b);
        if (!x || !y)
        {
            return a.compare(b) < 0 ? -1 : a.compare(b) > 0 ? 1 : 0;
        }
        // ordinal (no normalization, no locale), case folded - as CompareStringOrdinal with bIgnoreCase
        CFComparisonResult r = CFStringCompare(x.get(), y.get(), kCFCompareCaseInsensitive);
        return r == kCFCompareLessThan ? -1 : r == kCFCompareGreaterThan ? 1 : 0;
    }

    bool EqualsIgnoreCase(std::wstring_view a, std::wstring_view b) { return CompareIgnoreCase(a, b) == 0; }

    int CompareNatural(std::wstring_view a, std::wstring_view b)
    {
        CFStr x = ToCF(a), y = ToCF(b);
        if (!x || !y)
        {
            return a.compare(b) < 0 ? -1 : a.compare(b) > 0 ? 1 : 0;
        }
        // as Finder (NSString localizedStandardCompare:): numbers by value, case ignored, the user's locale
        std::unique_ptr<std::remove_pointer_t<CFLocaleRef>, CFRelease_> locale(CFLocaleCopyCurrent());
        CFComparisonResult r = CFStringCompareWithOptionsAndLocale(x.get(), y.get(), CFRangeMake(0, CFStringGetLength(x.get())),
            kCFCompareCaseInsensitive | kCFCompareNumerically | kCFCompareLocalized, locale.get());
        return r == kCFCompareLessThan ? -1 : r == kCFCompareGreaterThan ? 1 : 0;
    }

    bool IsLetter(wchar_t c)
    {
        auto u = static_cast<char32_t>(c);
        return Valid(u) && CFCharacterSetIsLongCharacterMember(CFCharacterSetGetPredefined(kCFCharacterSetLetter), u);
    }

    size_t GraphemeCount(std::wstring_view text)
    {
        if (text.empty())
        {
            return 0;
        }
        CFStr s = ToCF(text);
        if (!s)
        {
            return text.size();
        }
        size_t count = 0;
        CFIndex length = CFStringGetLength(s.get());
        for (CFIndex i = 0; i < length; ++count)
        {
            CFRange r = CFStringGetRangeOfComposedCharactersAtIndex(s.get(), i);
            i = r.location + r.length;
        }
        return count;
    }
}
