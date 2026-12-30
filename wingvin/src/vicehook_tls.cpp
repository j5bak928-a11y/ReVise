// Part of ViceHook.dll. Original plugins look for the title's data of the running thread as they do where Windows
// loaded the title: in the thread's list of TLS blocks (gs:[0x58]), one for each library. WingVIn loads the title
// itself, so the title's block is not in that list. This library has a place there that nothing else uses, and VISE
// lets it point to the title's block on the thread that runs the title's scripts.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <intrin.h>
#include <atomic>

extern "C" ULONG _tls_index;

namespace {
// Gives the library its place. As large as what the plugins read of the title's block, so that they read zeros on
// other threads and not what lies behind it.
thread_local volatile char t_place[0x1500];

struct Shared {
    std::atomic<DWORD> thread{0}; // 0: free
    void* own = nullptr;          // Windows' block, which goes back before the thread ends: Windows frees what is there
};
Shared g_shared[32];

void** place() noexcept
{
    return reinterpret_cast<void**>(__readgsqword(0x58)) + _tls_index;
}

void give_back() noexcept
{
    const DWORD me = GetCurrentThreadId();
    for (auto& s : g_shared) {
        if (s.thread.load(std::memory_order_relaxed) != me)
            continue;
        *place() = s.own;
        s.thread.store(0, std::memory_order_release);
        return;
    }
}
}

// Shows `block`, the title's TLS block of this thread, to the plugins; null takes it away. Answers whether it is shown.
extern "C" __declspec(dllexport) int vise_vh_share_tls(void* block)
{
    if (!block) {
        give_back();
        return 0;
    }
    if (*place() == block)
        return 1;
    const DWORD me = GetCurrentThreadId();
    Shared* free = nullptr;
    for (auto& s : g_shared) {
        const DWORD thread = s.thread.load(std::memory_order_relaxed);
        if (thread == me) {
            *place() = block;
            return 1;
        }
    }
    for (auto& s : g_shared) {
        DWORD none = 0;
        if (s.thread.compare_exchange_strong(none, me)) {
            free = &s;
            break;
        }
    }
    if (!free)
        return 0;
    t_place[0] = 0;
    free->own = *place();
    *place() = block;
    return 1;
}

BOOL WINAPI DllMain(HINSTANCE self, DWORD reason, void*)
{
    if (reason == DLL_PROCESS_ATTACH) {
        // Never unloaded: Windows would free the title's block with the library's place.
        HMODULE pinned = nullptr;
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                           reinterpret_cast<const wchar_t*>(self), &pinned);
    } else if (reason == DLL_THREAD_DETACH) {
        give_back();
    }
    return TRUE;
}
