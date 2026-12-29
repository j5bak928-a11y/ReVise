// Included before every C++ file of a PengVIn mod built for WingVIn.
// VISE_OS_PENGVIN and VISE_OS_WINDOWS stand for the __linux__ and _WIN32 of the mod's own sources
// (tools/retarget.py): WingVIn is a PengVIn host, so the host's side of each choice is taken, while
// the compiler's and the system headers' own platform macros stay true.
#pragma once
#define VISE_OS_PENGVIN 1
#ifndef _POSIX_THREAD_SAFE_FUNCTIONS
#define _POSIX_THREAD_SAFE_FUNCTIONS 1
#endif
#ifndef __USE_MINGW_ANSI_STDIO
#define __USE_MINGW_ANSI_STDIO 1
#endif
#include <fcntl.h>
#include <io.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/stat.h>
#include <sys/types.h>
// Every descriptor the ports open asks for O_CLOEXEC: here that also means bytes as they are.
#define O_CLOEXEC (_O_NOINHERIT | _O_BINARY)
#define O_NOFOLLOW 0
#define O_NONBLOCK 0
#ifdef __cplusplus
#include <string>
#include <string_view>
int open(const wchar_t* path, int flags, int mode = 0);
extern "C" int fsync(int fd);
extern "C" int kill(pid_t pid, int nothing); // only whether the process is there: signal 0
namespace wingvin {
std::wstring wide(std::string_view utf8);       // empty when it is not UTF-8
std::string utf8(std::wstring_view wide);       // empty when it is not UTF-16
struct FileInfo {
    uint64_t size = 0;
    int64_t modified = 0; // 100 ns steps
    bool folder = false;
    bool link = false; // a symbolic link or a junction
};
bool file_info(const wchar_t* path, FileInfo& out) noexcept; // of the link itself, without opening it
enum class Page : uint8_t { unmapped, absent, present, uncached }; // absent: never written, or paged out
// VirtualQuery's last answer. It goes through a region's pages up to the region's end, 2 ms for each GiB in use, so a walk
// over one region in parts keeps it. For the length of one walk only: the title may give the memory back.
struct Known {
    uintptr_t begin = 0, end = 0;
    bool readable = false, uncached = false;
};
bool pages(uintptr_t begin, size_t count, Page* out, Known* known = nullptr) noexcept; // reads and faults in none of them
bool resident(uintptr_t begin, size_t count, bool* out) noexcept; // only that, without VirtualQuery
bool replace_file(const wchar_t* from, const wchar_t* to) noexcept; // on disk when it returns
}
#endif
