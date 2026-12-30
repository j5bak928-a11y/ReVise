#include <wingvin_near.h>
#include <wingvin_plugins.h>

#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <winternl.h>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cwchar>
#include <cwctype>

namespace {
struct Range {
    std::atomic<uintptr_t> base{0};
    std::atomic<uintptr_t> end{0};
};

Range g_plugins[256];              // the loaded plugins; a free slot has base 0
wchar_t g_folder[1024];            // lower case, ends with a backslash
void (*g_line)(const char*) = nullptr;
std::atomic<bool (*)(uintptr_t, wingvin_region_t&) noexcept> g_title_memory{nullptr};
constexpr uintptr_t title_space_end = uintptr_t{1} << 37;

// Pages where a plugin read in vain, and when: a second try there does not wait again.
struct Missing {
    std::atomic<uintptr_t> page{0};
    std::atomic<uint64_t> at{0};
};
Missing g_missing[256];

bool in_plugin(uintptr_t at) noexcept
{
    for (const auto& r : g_plugins) {
        const uintptr_t base = r.base.load(std::memory_order_acquire);
        if (base != 0u && at >= base && at < r.end.load(std::memory_order_relaxed))
            return true;
    }
    return false;
}

// Makes a large request again for as long as WingVIn may hold the address space (up to 0.15 s seen).
template <typename Ask>
void* ask_again(size_t bytes, Ask ask) noexcept
{
    void* got = ask();
    if (got || bytes < (size_t{32} << 20))
        return got;
    const uint64_t from = GetTickCount64();
    while (!got && GetTickCount64() - from < 500u) {
        Sleep(2);
        got = ask();
    }
    return got;
}

LPVOID WINAPI plugin_heap_alloc(HANDLE heap, DWORD flags, SIZE_T bytes)
{
    return ask_again(bytes, [=] { return HeapAlloc(heap, flags, bytes); });
}

LPVOID WINAPI plugin_heap_realloc(HANDLE heap, DWORD flags, LPVOID block, SIZE_T bytes)
{
    return ask_again(bytes, [=] { return HeapReAlloc(heap, flags, block, bytes); });
}

// Whether Windows' answer for an address can be a part of the title's own memory: a view, or reserved space that goes on
// where a view ends. WingVIn needs milliseconds to answer for any other reserved space.
bool may_be_title(const MEMORY_BASIC_INFORMATION& at) noexcept
{
    if (at.State == MEM_COMMIT)
        return at.Type == MEM_MAPPED;
    MEMORY_BASIC_INFORMATION before{};
    return at.State == MEM_RESERVE && at.AllocationBase &&
           VirtualQuery(static_cast<const char*>(at.AllocationBase) - 1, &before, sizeof(before)) == sizeof(before) &&
           before.State == MEM_COMMIT && before.Type == MEM_MAPPED;
}

// The time WingVIn may take for one thread's questions: 200 ms in a second. A search of the title's heap stays far below
// it; a walk over all memory goes on with Windows' own answers instead of holding the game for many seconds.
class AskingTime {
public:
    bool left() noexcept
    {
        const ULONGLONG now = GetTickCount64();
        if (now - since_ >= 1000) {
            since_ = now;
            spent_ = 0;
        }
        return spent_ < limit();
    }
    void add(LONGLONG ticks) noexcept { spent_ += ticks; }

private:
    static LONGLONG limit() noexcept
    {
        static const LONGLONG ticks = [] {
            LARGE_INTEGER second{};
            QueryPerformanceFrequency(&second);
            return second.QuadPart / 5;
        }();
        return ticks;
    }
    ULONGLONG since_ = 0;
    LONGLONG spent_ = 0;
};
thread_local AskingTime t_asking;

SIZE_T WINAPI plugin_query(LPCVOID address, PMEMORY_BASIC_INFORMATION out, SIZE_T size)
{
    const SIZE_T got = VirtualQuery(address, out, size);
    uintptr_t piece = 0;
    size_t length = 0;
    if (got >= sizeof(*out) && out->State == MEM_RESERVE &&
        wingvin_near_find(reinterpret_cast<uintptr_t>(address), &piece, &length)) {
        *out = {};
        out->BaseAddress = reinterpret_cast<void*>(reinterpret_cast<uintptr_t>(address) & ~uintptr_t{0xFFF});
        out->RegionSize = piece + length - reinterpret_cast<uintptr_t>(out->BaseAddress);
        out->State = MEM_FREE;
        out->Protect = PAGE_NOACCESS;
        return got;
    }
    const auto ask = g_title_memory.load(std::memory_order_acquire);
    if (ask && got >= sizeof(*out) && reinterpret_cast<uintptr_t>(address) < title_space_end &&
        may_be_title(*out) && t_asking.left()) {
        wingvin_region_t seen{};
        LARGE_INTEGER from{}, to{};
        QueryPerformanceCounter(&from);
        const bool known = ask(reinterpret_cast<uintptr_t>(address), seen);
        QueryPerformanceCounter(&to);
        t_asking.add(to.QuadPart - from.QuadPart);
        if (known) {
            out->BaseAddress = reinterpret_cast<void*>(seen.base);
            out->AllocationBase = reinterpret_cast<void*>(seen.allocation_base);
            out->AllocationProtect = seen.allocation_protect;
            out->RegionSize = seen.end - seen.base;
            out->State = seen.state;
            out->Protect = seen.protect;
            out->Type = seen.kind;
        }
    }
    return got;
}

LPVOID WINAPI plugin_alloc(LPVOID address, SIZE_T size, DWORD type, DWORD protect)
{
    if (!address)
        return ask_again(size, [=] { return VirtualAlloc(nullptr, size, type, protect); });
    void* const got = VirtualAlloc(address, size, type, protect);
    if (got || !(type & MEM_RESERVE))
        return got;
    const DWORD error = GetLastError();
    const uintptr_t at = reinterpret_cast<uintptr_t>(address);
    uintptr_t piece = 0;
    size_t length = 0;
    if (wingvin_near_find(at, &piece, &length) && size <= length - (at - piece) && wingvin_near_release(piece)) {
        // Another thread may be faster; the plugin then looks further, as it would on Windows.
        if (void* const kept = VirtualAlloc(address, size, type, protect))
            return kept;
    }
    SetLastError(error);
    return nullptr;
}

LONG CALLBACK plugin_read(EXCEPTION_POINTERS* info)
{
    EXCEPTION_RECORD* const record = info->ExceptionRecord;
    if (record->ExceptionCode != EXCEPTION_ACCESS_VIOLATION || record->NumberParameters < 2 ||
        record->ExceptionInformation[0] != 0 || !in_plugin(info->ContextRecord->Rip))
        return EXCEPTION_CONTINUE_SEARCH;
    const uintptr_t address = record->ExceptionInformation[1];
    const auto state = [address]() noexcept -> DWORD {
        MEMORY_BASIC_INFORMATION region{};
        return VirtualQuery(reinterpret_cast<void*>(address), &region, sizeof(region)) ? region.State : MEM_FREE;
    };
    if (state() != MEM_RESERVE)
        return EXCEPTION_CONTINUE_SEARCH;
    const uintptr_t page = address >> 12;
    Missing& missing = g_missing[(page ^ (page >> 8)) & 255u];
    const uint64_t now = GetTickCount64();
    if (missing.page.load(std::memory_order_relaxed) != page ||
        now - missing.at.load(std::memory_order_relaxed) > 5000u) {
        // Memory that another thread is just opening: a moment is enough.
        LARGE_INTEGER rate, from, at;
        QueryPerformanceFrequency(&rate);
        QueryPerformanceCounter(&from);
        do {
            for (int i = 0; i < 64; ++i)
                YieldProcessor();
            if (state() == MEM_COMMIT)
                return EXCEPTION_CONTINUE_EXECUTION;
            QueryPerformanceCounter(&at);
        } while ((at.QuadPart - from.QuadPart) * 5000 < rate.QuadPart);
        missing.page.store(page, std::memory_order_relaxed);
        missing.at.store(now, std::memory_order_relaxed);
    }
    // The next handler is WingVIn's, which waits for addresses of the title's space only. With the address outside it,
    // the plugin's own `__except` is next. The low bits still tell where it was in a crash report.
    record->ExceptionInformation[1] = address | uintptr_t{0x7F0000000000};
    return EXCEPTION_CONTINUE_SEARCH;
}

// Puts `ours` in the place of the import `name`. Answers whether the library imports it.
bool replace_import(uintptr_t base, const char* name, void* ours) noexcept
{
    const auto* const dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* const nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    const IMAGE_DATA_DIRECTORY& dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (dir.VirtualAddress == 0 || dir.Size == 0)
        return false;
    bool found = false;
    for (auto* d = reinterpret_cast<const IMAGE_IMPORT_DESCRIPTOR*>(base + dir.VirtualAddress); d->Name != 0; ++d) {
        if (d->OriginalFirstThunk == 0)
            continue;
        const auto* names = reinterpret_cast<const IMAGE_THUNK_DATA64*>(base + d->OriginalFirstThunk);
        auto* slots = reinterpret_cast<IMAGE_THUNK_DATA64*>(base + d->FirstThunk);
        for (; names->u1.AddressOfData != 0; ++names, ++slots) {
            if (IMAGE_SNAP_BY_ORDINAL64(names->u1.Ordinal))
                continue;
            const auto* const by_name = reinterpret_cast<const IMAGE_IMPORT_BY_NAME*>(base + names->u1.AddressOfData);
            if (std::strcmp(reinterpret_cast<const char*>(by_name->Name), name) != 0)
                continue;
            DWORD before = 0;
            if (VirtualProtect(&slots->u1.Function, sizeof(void*), PAGE_READWRITE, &before)) {
                slots->u1.Function = reinterpret_cast<uintptr_t>(ours);
                VirtualProtect(&slots->u1.Function, sizeof(void*), before, &before);
                found = true;
            }
        }
    }
    return found;
}

struct Loaded { // LDR_DLL_LOADED_NOTIFICATION_DATA, and the same for an unloaded one
    ULONG flags;
    const UNICODE_STRING* path;
    const UNICODE_STRING* name;
    void* base;
    ULONG size;
};

bool below_folder(const UNICODE_STRING& path) noexcept
{
    const size_t length = path.Length / sizeof(wchar_t), want = std::wcslen(g_folder);
    for (size_t from = 0; from + want <= length && from <= 4u; ++from) { // a path may start with \\?\ of its own
        size_t i = 0;
        while (i < want && static_cast<wchar_t>(std::towlower(path.Buffer[from + i])) == g_folder[i])
            ++i;
        if (i == want)
            return true;
    }
    return false;
}

// Called by the loader once the library's imports are in place and before its own code runs.
VOID CALLBACK on_library(ULONG reason, const Loaded* library, void*)
{
    const auto base = reinterpret_cast<uintptr_t>(library->base);
    if (reason == 2u) {
        for (auto& r : g_plugins) {
            uintptr_t same = base;
            if (r.base.compare_exchange_strong(same, 0u))
                break;
        }
        return;
    }
    if (reason != 1u || !below_folder(*library->path))
        return;
    for (auto& r : g_plugins) {
        if (r.base.load(std::memory_order_relaxed) != 0u)
            continue;
        r.end.store(base + library->size, std::memory_order_relaxed);
        r.base.store(base, std::memory_order_release);
        break;
    }
    const bool alloc = replace_import(base, "VirtualAlloc", reinterpret_cast<void*>(&plugin_alloc));
    const bool query = replace_import(base, "VirtualQuery", reinterpret_cast<void*>(&plugin_query));
    replace_import(base, "HeapAlloc", reinterpret_cast<void*>(&plugin_heap_alloc));
    replace_import(base, "HeapReAlloc", reinterpret_cast<void*>(&plugin_heap_realloc));
    if (g_line && (alloc || query)) {
        char name[128]{}, text[224];
        const size_t length = library->name->Length / sizeof(wchar_t);
        for (size_t i = 0; i < length && i + 1u < sizeof(name); ++i)
            name[i] = library->name->Buffer[i] < 128 ? static_cast<char>(library->name->Buffer[i]) : '?';
        std::snprintf(text, sizeof(text), "memory near the game is open to %s", name);
        g_line(text);
    }
}
}

void wingvin_plugins_title_memory(bool (*ask)(uintptr_t, wingvin_region_t&) noexcept) noexcept
{
    g_title_memory.store(ask, std::memory_order_release);
}

void wingvin_plugins_watch(const wchar_t* folder, void (*line)(const char*)) noexcept
{
    static std::atomic<bool> on{false};
    const size_t length = std::wcslen(folder);
    if (length == 0u || length + 2u > sizeof(g_folder) / sizeof(wchar_t) || on.exchange(true))
        return;
    for (size_t i = 0; i < length; ++i)
        g_folder[i] = folder[i] == L'/' ? L'\\' : static_cast<wchar_t>(std::towlower(folder[i]));
    if (g_folder[length - 1u] != L'\\')
        g_folder[length] = L'\\';
    g_line = line;
    using Register = LONG(NTAPI*)(ULONG, void*, void*, void**);
    const auto ask = reinterpret_cast<Register>(
        reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "LdrRegisterDllNotification")));
    void* cookie = nullptr;
    if (!ask || ask(0u, reinterpret_cast<void*>(&on_library), nullptr, &cookie) < 0) {
        if (line)
            line("Windows does not tell when a plugin loads: plugins find no memory near the game");
        return;
    }
    AddVectoredExceptionHandler(1u, &plugin_read);
}
