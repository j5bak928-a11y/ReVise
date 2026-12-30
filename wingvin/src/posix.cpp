// WingVIn port: the POSIX calls declared in wingvin/include, on Windows.
#include <wingvin_port.h>
#include <dlfcn.h>
#include <sys/mman.h>
#include <sys/random.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <wingvin_near.h>
#include <wingvin_region.h>

#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <bcrypt.h>
#include <psapi.h>
#include <signal.h>
#include <mutex>
#include <vector>
#include <cerrno>
#include <climits>
#include <cstdio>
#include <cstring>

namespace {
thread_local std::string t_dl_error;
thread_local bool t_dl_failed = false;
thread_local std::string t_dl_name;

void dl_fail(const std::string& what, DWORD code)
{
    char* text = nullptr;
    const DWORD n = FormatMessageA(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                                   nullptr, code, 0, reinterpret_cast<char*>(&text), 0, nullptr);
    t_dl_error = what + ": " + (n ? std::string(text, n) : "error ") + "(" + std::to_string(code) + ")";
    if (text)
        LocalFree(text);
    t_dl_failed = true;
}

DWORD page_protection(int prot)
{
    if (prot & PROT_EXEC)
        return prot & PROT_WRITE ? PAGE_EXECUTE_READWRITE : PAGE_EXECUTE_READ;
    if (prot & PROT_WRITE)
        return PAGE_READWRITE;
    return prot & PROT_READ ? PAGE_READONLY : PAGE_NOACCESS;
}
} // namespace

namespace wingvin {
std::wstring wide(std::string_view s)
{
    if (s.empty() || s.size() > INT_MAX)
        return {};
    const int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), nullptr, 0);
    std::wstring out(static_cast<std::size_t>(n > 0 ? n : 0), L'\0');
    if (n > 0)
        MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), out.data(), n);
    return out;
}

std::string utf8(std::wstring_view w)
{
    if (w.empty() || w.size() > INT_MAX)
        return {};
    const int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
    std::string out(static_cast<std::size_t>(n > 0 ? n : 0), '\0');
    if (n > 0)
        WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w.data(), static_cast<int>(w.size()), out.data(), n, nullptr, nullptr);
    return out;
}

bool replace_file(const wchar_t* from, const wchar_t* to) noexcept
{
    return from && to && MoveFileExW(from, to, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != 0;
}

bool file_info(const wchar_t* path, FileInfo& out) noexcept
{
    WIN32_FILE_ATTRIBUTE_DATA data{};
    if (!path || !GetFileAttributesExW(path, GetFileExInfoStandard, &data))
        return false;
    out.size = static_cast<uint64_t>(data.nFileSizeHigh) << 32 | data.nFileSizeLow;
    out.modified = static_cast<int64_t>(static_cast<uint64_t>(data.ftLastWriteTime.dwHighDateTime) << 32 | data.ftLastWriteTime.dwLowDateTime);
    out.folder = (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
    out.link = false;
    if (data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) {
        // Cloud folders are reparse points too, and are what they look like.
        WIN32_FIND_DATAW found{};
        const HANDLE h = FindFirstFileExW(path, FindExInfoBasic, &found, FindExSearchNameMatch, nullptr, 0);
        out.link = h == INVALID_HANDLE_VALUE || IsReparseTagNameSurrogate(found.dwReserved0);
        if (h != INVALID_HANDLE_VALUE)
            FindClose(h);
    }
    return true;
}

namespace {
template <class Set>
bool working_set(uintptr_t begin, size_t count, Set set) noexcept
{
    constexpr size_t kBatch = 512;
    PSAPI_WORKING_SET_EX_INFORMATION info[kBatch];
    for (size_t first = 0; first < count; first += kBatch) {
        const size_t n = count - first < kBatch ? count - first : kBatch;
        for (size_t i = 0; i < n; ++i)
            info[i] = {reinterpret_cast<void*>(begin + (first + i) * 4096), {}};
        if (!K32QueryWorkingSetEx(GetCurrentProcess(), info, static_cast<DWORD>(n * sizeof(info[0]))))
            return false;
        for (size_t i = 0; i < n; ++i)
            set(first + i, info[i].VirtualAttributes.Valid != 0);
    }
    return true;
}
} // namespace

bool resident(uintptr_t begin, size_t count, bool* out) noexcept
{
    return working_set(begin, count, [&](size_t i, bool in) { out[i] = in; });
}

bool pages(uintptr_t begin, size_t count, Page* out, Known* known) noexcept
{
    constexpr uintptr_t kPage = 4096;
    if (!working_set(begin, count, [&](size_t i, bool in) { out[i] = in ? Page::present : Page::absent; }))
        return false;
    Known own;
    Known& k = known ? *known : own;
    for (uintptr_t at = begin; at < begin + count * kPage;) {
        if (at < k.begin || at >= k.end) {
            MEMORY_BASIC_INFORMATION region{};
            if (!VirtualQuery(reinterpret_cast<void*>(at), &region, sizeof(region)))
                return false;
            k.begin = reinterpret_cast<uintptr_t>(region.BaseAddress);
            k.end = k.begin + region.RegionSize;
            k.readable = region.State == MEM_COMMIT && !(region.Protect & (PAGE_NOACCESS | PAGE_GUARD));
            k.uncached = k.readable && (region.Protect & (PAGE_WRITECOMBINE | PAGE_NOCACHE));
        }
        const uintptr_t end = k.end < begin + count * kPage ? k.end : begin + count * kPage;
        for (; at < end; at += kPage) {
            if (!k.readable)
                out[(at - begin) / kPage] = Page::unmapped;
            else if (k.uncached)
                out[(at - begin) / kPage] = Page::uncached;
        }
    }
    return true;
}
} // namespace wingvin

void* wingvin_add_dll_folder(const wchar_t* folder)
{
    return folder && *folder ? AddDllDirectory(folder) : nullptr;
}

void wingvin_remove_dll_folder(void* cookie)
{
    RemoveDllDirectory(cookie);
}

int open(const wchar_t* path, int flags, int mode)
{
    return _wopen(path, flags, mode & (_S_IREAD | _S_IWRITE));
}

void* dlopen(const wchar_t* path, int flags)
{
    HMODULE module = nullptr;
    if (!path) {
        module = GetModuleHandleW(nullptr);
    } else if (flags & RTLD_NOLOAD) {
        // As on Linux: looked up, and one reference added.
        const DWORD how = flags & RTLD_NODELETE ? GET_MODULE_HANDLE_EX_FLAG_PIN : 0;
        if (!GetModuleHandleExW(how, path, &module))
            module = nullptr;
    } else {
        const std::wstring_view name(path);
        const bool full = name.size() > 2 && (name[1] == L':' || name.substr(0, 2) == L"\\\\");
        module = LoadLibraryExW(path, nullptr, full ? LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS
                                                    : LOAD_LIBRARY_SEARCH_SYSTEM32);
    }
    if (!module)
        dl_fail(wingvin::utf8(path ? path : L""), GetLastError());
    return module;
}

extern "C" {
void* dlopen(const char* path, int flags)
{
    return path ? dlopen(wingvin::wide(path).c_str(), flags) : dlopen(static_cast<const wchar_t*>(nullptr), flags);
}

void* dlsym(void* handle, const char* name)
{
    void* const found = handle && name ? reinterpret_cast<void*>(GetProcAddress(static_cast<HMODULE>(handle), name)) : nullptr;
    if (!found)
        dl_fail(name ? name : "", handle ? GetLastError() : ERROR_INVALID_HANDLE);
    return found;
}

int dlclose(void* handle)
{
    // The program's own handle was never counted.
    if (!handle || handle == GetModuleHandleW(nullptr))
        return 0;
    return FreeLibrary(static_cast<HMODULE>(handle)) ? 0 : -1;
}

char* dlerror(void)
{
    if (!t_dl_failed)
        return nullptr;
    t_dl_failed = false;
    return t_dl_error.data();
}

int dladdr(const void* address, Dl_info* info)
{
    HMODULE module = nullptr;
    if (!address || !info ||
        !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            static_cast<LPCWSTR>(address), &module))
        return 0;
    std::wstring path(512, L'\0');
    DWORD n = 0;
    while ((n = GetModuleFileNameW(module, path.data(), static_cast<DWORD>(path.size()))) == path.size())
        path.resize(path.size() * 2);
    path.resize(n);
    t_dl_name = wingvin::utf8(path);
    *info = {t_dl_name.c_str(), module, nullptr, nullptr};
    return 1;
}

void* mmap(void*, size_t len, int prot, int flags, int fd, long long offset)
{
    if (len == 0u) {
        errno = EINVAL;
        return MAP_FAILED;
    }
    void* const at = VirtualAlloc(nullptr, len, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    if (!at) {
        errno = ENOMEM;
        return MAP_FAILED;
    }
    if (!(flags & MAP_ANONYMOUS)) {
        // Every file the ports map is read whole and private: a copy is the same thing.
        std::size_t done = 0;
        bool ok = _lseeki64(fd, offset, SEEK_SET) == offset;
        while (ok && done < len) {
            const int got = _read(fd, static_cast<char*>(at) + done, static_cast<unsigned>(len - done < (1u << 30) ? len - done : (1u << 30)));
            if (got <= 0) {
                ok = got == 0;
                break;
            }
            done += static_cast<std::size_t>(got);
        }
        if (!ok) {
            VirtualFree(at, 0, MEM_RELEASE);
            errno = EIO;
            return MAP_FAILED;
        }
    }
    if (mprotect(at, len, prot) != 0) {
        VirtualFree(at, 0, MEM_RELEASE);
        return MAP_FAILED;
    }
    return at;
}

int munmap(void* at, size_t len)
{
    // Windows gives an allocation back only whole; the pages of a part of one can still go.
    const auto from = reinterpret_cast<uintptr_t>(at);
    MEMORY_BASIC_INFORMATION info{};
    if (len != 0u && VirtualQuery(at, &info, sizeof(info)) != 0u && info.State != MEM_FREE) {
        void* const allocation = info.AllocationBase;
        uintptr_t end = reinterpret_cast<uintptr_t>(info.BaseAddress) + info.RegionSize;
        while (end < from + len && VirtualQuery(reinterpret_cast<void*>(end), &info, sizeof(info)) != 0u && info.State != MEM_FREE
               && info.AllocationBase == allocation)
            end = reinterpret_cast<uintptr_t>(info.BaseAddress) + info.RegionSize;
        const bool to_the_end = VirtualQuery(reinterpret_cast<void*>(end), &info, sizeof(info)) == 0u || info.State == MEM_FREE
                                || info.AllocationBase != allocation;
        const bool whole = allocation == at && to_the_end && from + len > end - 4096u;
        if (whole ? VirtualFree(at, 0, MEM_RELEASE) : from + len <= end && VirtualFree(at, len, MEM_DECOMMIT))
            return 0;
    }
    errno = EINVAL;
    return -1;
}

int mprotect(void* at, size_t len, int prot)
{
    DWORD before = 0;
    if (VirtualProtect(at, len, page_protection(prot), &before))
        return 0;
    errno = EACCES;
    return -1;
}

ssize_t process_vm_readv(int, const iovec* into, unsigned long into_count, const iovec* from, unsigned long from_count, unsigned long)
{
    SIZE_T got = 0;
    if (into_count != 1u || from_count != 1u || into->iov_len < from->iov_len) {
        errno = EINVAL;
        return -1;
    }
    if (!ReadProcessMemory(GetCurrentProcess(), from->iov_base, into->iov_base, from->iov_len, &got) || got != from->iov_len) {
        errno = EFAULT;
        return -1;
    }
    return static_cast<ssize_t>(got);
}

long syscall(long number, ...)
{
    if (number == SYS_gettid)
        return static_cast<long>(GetCurrentThreadId());
    errno = ENOSYS;
    return -1;
}

ssize_t getrandom(void* out, size_t len, unsigned)
{
    if (BCryptGenRandom(nullptr, static_cast<PUCHAR>(out), static_cast<ULONG>(len), BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0)
        return static_cast<ssize_t>(len);
    errno = EIO;
    return -1;
}

int kill(pid_t pid, int nothing)
{
    if (nothing != 0) {
        errno = EINVAL;
        return -1;
    }
    const HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, static_cast<DWORD>(pid));
    if (!process) {
        errno = GetLastError() == ERROR_INVALID_PARAMETER ? ESRCH : EPERM;
        return -1;
    }
    const bool gone = WaitForSingleObject(process, 0) == WAIT_OBJECT_0;
    CloseHandle(process);
    errno = ESRCH;
    return gone ? -1 : 0;
}

int fsync(int fd)
{
    return _commit(fd);
}
}

namespace {
std::mutex g_near_mutex;
std::vector<void*> g_near;       // g_near_mutex: pieces of address space kept, each its own reservation
std::vector<void*> g_near_below; // g_near_mutex: the same, from just below the title, for the plugins
std::vector<void*> g_near_above; // g_near_mutex: the same, above it: some plugins look for memory only there

constexpr uintptr_t near_piece = 64u << 10;

// Reserves free pieces from `at` down to `lowest` until `list` holds `pieces`.
void keep_down(std::vector<void*>& list, uintptr_t at, uintptr_t lowest, size_t pieces)
{
    list.reserve(pieces);
    at &= ~(near_piece - 1u);
    while (list.size() < pieces && at > lowest) {
        MEMORY_BASIC_INFORMATION region{};
        if (VirtualQuery(reinterpret_cast<void*>(at - near_piece), &region, sizeof(region)) == 0)
            break;
        if (region.State != MEM_FREE) {
            at = reinterpret_cast<uintptr_t>(region.BaseAddress) & ~(near_piece - 1u);
            continue;
        }
        at -= near_piece;
        if (void* const kept = VirtualAlloc(reinterpret_cast<void*>(at), near_piece, MEM_RESERVE, PAGE_NOACCESS))
            list.push_back(kept);
    }
}
}

size_t wingvin_near_keep(uintptr_t base, size_t size, size_t pieces) noexcept
{
    constexpr uintptr_t reach = uintptr_t{1} << 31, margin = 1u << 20;
    constexpr size_t below = 192u, above = 64u, host_first = 128u;
    try {
        std::lock_guard lock(g_near_mutex);
        if (!g_near.empty() || !g_near_below.empty() || !g_near_above.empty())
            return g_near.size() + g_near_below.size() + g_near_above.size();
        const uintptr_t lowest = base + size > reach ? base + size - reach + margin : margin;
        const size_t first = pieces < host_first ? pieces : host_first;
        // Reserve a baseline for VISE/host hooks first so heavy early-mod setups cannot starve them.
        keep_down(g_near, base + reach - margin, lowest, first);
        keep_down(g_near_below, base, lowest, below);
        keep_down(g_near_above, base + reach - margin, base + size, above);
        if (pieces > g_near.size())
            keep_down(g_near, base + reach - margin, lowest, pieces);
        return g_near.size() + g_near_below.size() + g_near_above.size();
    } catch (...) {
        return 0u;
    }
}

bool wingvin_near_find(uintptr_t at, uintptr_t* piece, size_t* length) noexcept
{
    const uintptr_t start = at & ~(near_piece - 1u);
    std::lock_guard lock(g_near_mutex);
    for (const auto* const list : {&g_near_below, &g_near_above}) {
        for (void* const kept : *list) {
            if (reinterpret_cast<uintptr_t>(kept) != start)
                continue;
            *piece = start;
            *length = near_piece;
            return true;
        }
    }
    return false;
}

bool wingvin_near_release(uintptr_t piece) noexcept
{
    std::lock_guard lock(g_near_mutex);
    for (auto* const list : {&g_near_below, &g_near_above}) {
        for (auto it = list->begin(); it != list->end(); ++it) {
            if (reinterpret_cast<uintptr_t>(*it) != piece)
                continue;
            list->erase(it);
            return VirtualFree(reinterpret_cast<void*>(piece), 0, MEM_RELEASE) != 0;
        }
    }
    return false;
}

bool wingvin_region(uintptr_t at, wingvin_region_t& out) noexcept
{
    MEMORY_BASIC_INFORMATION region{};
    if (VirtualQuery(reinterpret_cast<void*>(at), &region, sizeof(region)) == 0)
        return false;
    out.base = at & ~uintptr_t{0xFFF};
    out.end = reinterpret_cast<uintptr_t>(region.BaseAddress) + region.RegionSize;
    out.allocation_base = reinterpret_cast<uintptr_t>(region.AllocationBase);
    out.state = region.State;
    out.protect = region.State == MEM_COMMIT ? region.Protect : 0;
    out.allocation_protect = region.AllocationProtect;
    out.kind = region.Type;
    return true;
}

namespace {
bool take_near_locked() noexcept
{
    for (auto* const list : {&g_near, &g_near_below, &g_near_above}) {
        if (!list->empty()) {
            VirtualFree(list->back(), 0, MEM_RELEASE);
            list->pop_back();
            return true;
        }
    }
    return false;
}
} // namespace

bool wingvin_near_give() noexcept
{
    std::lock_guard lock(g_near_mutex);
    size_t freed = 0u;
    for (int i = 0; i < 2 && take_near_locked(); ++i)
        ++freed;
    return freed > 0u;
}

size_t wingvin_near_leave_for_host(size_t pieces) noexcept
{
    std::lock_guard lock(g_near_mutex);
    const size_t total = g_near.size() + g_near_below.size() + g_near_above.size();
    const size_t limit = total <= 1u ? total : total / 2u;
    const size_t target = pieces < limit ? pieces : limit;
    size_t freed = 0u;
    while (freed < target && take_near_locked())
        ++freed;
    return freed;
}
