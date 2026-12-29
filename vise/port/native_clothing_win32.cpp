#include "native_clothing_win32.hpp"

#include <cerrno>
#include <cstdio>
#include <string>

#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>

namespace vise::port::native_clothing {

void* commit_pages(std::size_t size) noexcept
{
    if (size == 0u)
        return nullptr;
    void* const p = ::mmap(nullptr, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    return p == MAP_FAILED ? nullptr : p;
}

std::wstring wide_from_utf8(std::string_view utf8)
{
    static_assert(sizeof(wchar_t) == 4u, "wchar_t holds one code point here");
    std::wstring out;
    out.reserve(utf8.size());
    for (std::size_t i = 0u; i < utf8.size();) {
        const auto lead = static_cast<unsigned char>(utf8[i]);
        std::size_t length = 0u;
        uint32_t cp = 0u;
        uint32_t min = 0u;
        if (lead < 0x80u) {
            length = 1u;
            cp = lead;
        } else if ((lead & 0xE0u) == 0xC0u) {
            length = 2u;
            cp = lead & 0x1Fu;
            min = 0x80u;
        } else if ((lead & 0xF0u) == 0xE0u) {
            length = 3u;
            cp = lead & 0x0Fu;
            min = 0x800u;
        } else if ((lead & 0xF8u) == 0xF0u) {
            length = 4u;
            cp = lead & 0x07u;
            min = 0x10000u;
        } else {
            return {};
        }
        if (utf8.size() - i < length)
            return {};
        for (std::size_t k = 1u; k < length; ++k) {
            const auto next = static_cast<unsigned char>(utf8[i + k]);
            if ((next & 0xC0u) != 0x80u)
                return {};
            cp = (cp << 6) | (next & 0x3Fu);
        }
        if (cp < min || cp > 0x10FFFFu || (cp >= 0xD800u && cp <= 0xDFFFu))
            return {};
        out.push_back(static_cast<wchar_t>(cp));
        i += length;
    }
    return out;
}

std::string utf8_from_wide(std::wstring_view wide)
{
    std::string out;
    out.reserve(wide.size());
    for (const wchar_t ch : wide) {
        const auto cp = static_cast<uint32_t>(ch);
        if (cp > 0x10FFFFu || (cp >= 0xD800u && cp <= 0xDFFFu))
            return {};
        if (cp < 0x80u) {
            out.push_back(static_cast<char>(cp));
        } else if (cp < 0x800u) {
            out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
            out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        } else if (cp < 0x10000u) {
            out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
            out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
            out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        } else {
            out.push_back(static_cast<char>(0xF0u | (cp >> 18)));
            out.push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
            out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
            out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        }
    }
    return out;
}

namespace {

// A wide path as the bytes Linux opens it by; false when it is empty or not text.
bool host_path(const wchar_t* wide, std::string& out)
{
    if (wide == nullptr)
        return false;
    const std::wstring_view view(wide);
    out = utf8_from_wide(view);
    return !view.empty() && !out.empty();
}

} // namespace

int open_file(std::FILE** out, const wchar_t* path, const wchar_t* mode) noexcept
{
    if (out == nullptr)
        return EINVAL;
    *out = nullptr;
    try {
        std::string host;
        std::string flags;
        if (!host_path(path, host) || !host_path(mode, flags))
            return EINVAL;
        errno = 0;
        std::FILE* const f = std::fopen(host.c_str(), flags.c_str());
        if (f == nullptr)
            return errno != 0 ? errno : EIO;
        *out = f;
        return 0;
    } catch (...) {
        return ENOMEM;
    }
}

bool replace_file(const wchar_t* from, const wchar_t* to) noexcept
{
    try {
        std::string source;
        std::string target;
        if (!host_path(from, source) || !host_path(to, target))
            return false;
        if (std::rename(source.c_str(), target.c_str()) != 0)
            return false;
        // Write-through: the new directory entry is on disk before this returns.
        const std::size_t slash = target.find_last_of('/');
        const std::string dir = slash == std::string::npos ? std::string(".")
                                : slash == 0u               ? std::string("/")
                                                            : target.substr(0u, slash);
        const int fd = ::open(dir.c_str(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (fd < 0)
            return false;
        const bool synced = ::fsync(fd) == 0;
        ::close(fd);
        return synced;
    } catch (...) {
        return false;
    }
}

bool delete_file(const wchar_t* path) noexcept
{
    try {
        std::string host;
        return host_path(path, host) && ::unlink(host.c_str()) == 0;
    } catch (...) {
        return false;
    }
}

} // namespace vise::port::native_clothing
