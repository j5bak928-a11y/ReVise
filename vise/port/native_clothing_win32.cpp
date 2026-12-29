#include "native_clothing_win32.hpp"

#include <cerrno>
#include <cstdio>
#include <string>

#include <sys/mman.h>

namespace vise::port::native_clothing {

void* commit_pages(std::size_t size) noexcept
{
    if (size == 0u)
        return nullptr;
    void* const p = ::mmap(nullptr, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    return p == MAP_FAILED ? nullptr : p;
}

std::wstring wide_from_utf8(std::string_view utf8) { return wingvin::wide(utf8); }
std::string utf8_from_wide(std::wstring_view wide) { return wingvin::utf8(wide); }

int open_file(std::FILE** out, const wchar_t* path, const wchar_t* mode) noexcept
{
    if (out == nullptr)
        return EINVAL;
    *out = nullptr;
    if (path == nullptr || *path == L'\0' || mode == nullptr || *mode == L'\0')
        return EINVAL;
    errno = 0;
    *out = ::_wfopen(path, mode);
    return *out != nullptr ? 0 : errno != 0 ? errno : EIO;
}

bool replace_file(const wchar_t* from, const wchar_t* to) noexcept
{
    return wingvin::replace_file(from, to);
}

bool delete_file(const wchar_t* path) noexcept
{
    return path != nullptr && *path != L'\0' && ::_wunlink(path) == 0;
}

} // namespace vise::port::native_clothing
