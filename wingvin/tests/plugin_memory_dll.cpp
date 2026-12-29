// A stand-in for a plugin: does in its start-up code what MinHook and the radio do there.
#include <windows.h>
extern "C" __declspec(dllexport) int g_found = 0, g_read_ms = -1, g_read_failed = 0;
extern "C" __declspec(dllexport) void* g_got = nullptr;
// A call of its own: clang guards calls, not single reads.
__declspec(noinline) static char look(volatile char* at) { return *at; }
extern "C" __declspec(dllexport) int g_large_plain = -1, g_large = -1;
// The same request past the import table, as without the port, and through it.
static void large()
{
    using Alloc = LPVOID(WINAPI*)(HANDLE, DWORD, SIZE_T);
    const auto plain = reinterpret_cast<Alloc>(reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "HeapAlloc")));
    void* const a = plain(GetProcessHeap(), 0, 0x4F80027);
    g_large_plain = a != nullptr;
    void* const b = HeapAlloc(GetProcessHeap(), 0, 0x4F80027);
    g_large = b != nullptr;
    if (a) HeapFree(GetProcessHeap(), 0, a);
    if (b) HeapFree(GetProcessHeap(), 0, b);
}
extern "C" BOOL WINAPI DllMain(HINSTANCE, DWORD why, void*)
{
    if (why != DLL_PROCESS_ATTACH) return TRUE;
    wchar_t text[32]; GetEnvironmentVariableW(L"NEAR_PIECE", text, 32);
    auto* piece = reinterpret_cast<char*>(_wcstoui64(text, nullptr, 16));
    MEMORY_BASIC_INFORMATION m{};
    VirtualQuery(piece, &m, sizeof(m));
    g_found = m.State == MEM_FREE;
    g_got = VirtualAlloc(piece, 0x1000, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE);
    GetEnvironmentVariableW(L"NEAR_BAD", text, 32);
    auto* bad = reinterpret_cast<volatile char*>(_wcstoui64(text, nullptr, 16));
    const ULONGLONG from = GetTickCount64();
    for (int i = 0; i < 20; ++i) { __try { (void)look(bad); } __except (EXCEPTION_EXECUTE_HANDLER) { ++g_read_failed; } }
    g_read_ms = static_cast<int>(GetTickCount64() - from);
    large();
    return TRUE;
}
