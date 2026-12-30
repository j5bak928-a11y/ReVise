// vicehook_tls_test.exe <ViceHook.dll>: a block shown to the plugins is in the thread's list, and only there; threads
// that end give Windows its own block back.
#include <windows.h>
#include <intrin.h>
#include <atomic>
#include <cstdio>
#include <thread>
static int g_slot = -1;
static int find(void* block)
{
    auto* const list = reinterpret_cast<void**>(__readgsqword(0x58));
    for (int i = 0; i < 24; ++i) { MEMORY_BASIC_INFORMATION m{}; if (!VirtualQuery(list + i, &m, sizeof(m)) || m.State != MEM_COMMIT) break; if (list[i] == block) return i; }
    return -1;
}
int main(int, char** argv)
{
    std::atomic<bool> loaded{false}, looked{false};
    char mine[0x2000]{}, other[0x2000]{};
    int old_thread = -2;
    int (*share)(void*) = nullptr;
    std::thread before([&] { while (!loaded) Sleep(1); old_thread = share(other) && find(other) >= 0 && find(mine) < 0; }); // from before the library
    HMODULE m = LoadLibraryA(argv[1]);
    if (!m || !(share = reinterpret_cast<int (*)(void*)>(reinterpret_cast<void*>(GetProcAddress(m, "vise_vh_share_tls"))))) { std::puts("no library"); return 1; }
    const int shown = share(mine), again = share(mine);
    g_slot = find(mine);
    loaded = true; before.join();
    int good = 0;
    for (int i = 0; i < 400; ++i) std::thread([&] { char* b = static_cast<char*>(HeapAlloc(GetProcessHeap(), 0, 0x2000)); const bool ok = share(b) && find(b) == g_slot && find(mine) < 0; HeapFree(GetProcessHeap(), 0, b); good += ok; }).join();
    share(nullptr);
    const bool gone = find(mine) < 0, heap = HeapValidate(GetProcessHeap(), 0, nullptr);
    std::printf("shown %d %d, slot %d, old thread %d, threads %d of 400, gone %d, heap %d\n", shown, again, g_slot, old_thread, good, gone, heap);
    const bool ok = shown && again && g_slot >= 0 && old_thread == 1 && good == 400 && gone && heap;
    std::puts(ok ? "PASS" : "FAIL"); return !ok;
}
