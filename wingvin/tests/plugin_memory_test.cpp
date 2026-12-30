// The plugins' view of memory (src/plugins.cpp), with a handler behind it that waits as WingVIn's does.
#include <wingvin_near.h>
#include <wingvin_plugins.h>
#include <windows.h>
#include <atomic>
#include <cstdio>
#include <filesystem>
#include <thread>
#include <vector>
static LONG CALLBACK waits(EXCEPTION_POINTERS* i)
{
    const auto at = i->ExceptionRecord->ExceptionInformation[1];
    if (i->ExceptionRecord->ExceptionCode == EXCEPTION_ACCESS_VIOLATION && at < (1ull << 37)) Sleep(100);
    return EXCEPTION_CONTINUE_SEARCH;
}
// What WingVIn's `hold_others` does: all free address space but for just under 64 MiB of each stretch.
static std::vector<void*> hold_space()
{
    std::vector<void*> held;
    const size_t spare = (size_t{64} << 20) - 0x10000;
    MEMORY_BASIC_INFORMATION m{};
    for (uintptr_t at = 0x10000; at < 0x7fffffff0000 && VirtualQuery(reinterpret_cast<void*>(at), &m, sizeof(m)); ) {
        const uintptr_t from = (at + 0xFFFF) & ~uintptr_t{0xFFFF};
        const uintptr_t end = reinterpret_cast<uintptr_t>(m.BaseAddress) + m.RegionSize, to = (end < 0x7fffffff0000 ? end : 0x7fffffff0000) & ~uintptr_t{0xFFFF};
        if (m.State == MEM_FREE && to > from + spare)
            if (void* const p = VirtualAlloc(reinterpret_cast<void*>(from), to - from - spare, MEM_RESERVE, PAGE_NOACCESS)) held.push_back(p);
        at = end;
    }
    return held;
}
int main(int, char** argv)
{
    AddVectoredExceptionHandler(1, waits);
    const uintptr_t base = 0x140000000;
    const size_t kept = wingvin_near_keep(base, 0xB200000, 64);
    uintptr_t piece = 0, at = base; size_t n = 0;
    while (at > base - 0x40000000 && !wingvin_near_find(at - 1, &piece, &n)) at -= 0x10000;
    uintptr_t over = 0, up = base + 0xB200000;
    while (up < base + 0x80000000 && !wingvin_near_find(up, &over, &n)) up += 0x10000;
    std::printf("piece above the title: %llx\n", (unsigned long long)over);
    void* const bad = VirtualAlloc(nullptr, 0x10000, MEM_RESERVE, PAGE_NOACCESS);
    void* const low = VirtualAlloc(reinterpret_cast<void*>(0x500000000), 0x10000, MEM_RESERVE, PAGE_NOACCESS);
    wchar_t t[32]; swprintf(t, 32, L"%llx", (unsigned long long)piece); SetEnvironmentVariableW(L"NEAR_PIECE", t);
    swprintf(t, 32, L"%llx", (unsigned long long)(low ? low : bad)); SetEnvironmentVariableW(L"NEAR_BAD", t);
    const auto dir = std::filesystem::absolute(argv[0]).parent_path();
    wingvin_plugins_watch(dir.c_str(), [](const char* s) { std::puts(s); });
    auto held = hold_space();
    // Running before the library loads: a new thread waits for the loader, which the library's start-up code holds.
    std::atomic<bool> runs{false};
    std::thread release([&] { runs = true; Sleep(150); for (void* const p : held) VirtualFree(p, 0, MEM_RELEASE); });
    while (!runs) Sleep(1);
    HMODULE m = LoadLibraryW((dir / "plugin_memory_dll.dll").c_str());
    release.join();
    if (!m) { std::printf("no library: %lu\n", GetLastError()); return 1; }
    const auto num = [m](const char* s) { return *reinterpret_cast<int*>(GetProcAddress(m, s)); };
    void* const got = *reinterpret_cast<void**>(GetProcAddress(m, "g_got"));
    MEMORY_BASIC_INFORMATION r{}; VirtualQuery(low, &r, sizeof(r));
    std::printf("kept %zu, piece %llx, seen free %d, got %p, bad reads failed %d of 20 in %d ms\n", kept,
                (unsigned long long)piece, num("g_found"), got, num("g_read_failed"), num("g_read_ms"));
    std::printf("83 MiB while the space is held: plain %d, through the port %d\n", num("g_large_plain"), num("g_large"));
    const bool ok = num("g_large_plain") == 0 && num("g_large") == 1 && piece && over && num("g_found") && got == reinterpret_cast<void*>(piece) && num("g_read_failed") == 20 &&
                    num("g_read_ms") < 60 && low && r.State == MEM_RESERVE && !wingvin_near_find(piece, &piece, &n);
    std::puts(ok ? "PASS" : "FAIL");
    return !ok;
}
