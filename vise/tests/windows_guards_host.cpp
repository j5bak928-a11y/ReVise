// Steps for tests/windows_guards.rs: VISE's fault guard, guarded reads and script fibers on Windows.
#include "guarded_read.hpp"

#include <vise/fault_guard.hpp>
#include <vise/fiber_scheduler.hpp>

#include <dlfcn.h>
#include <sys/mman.h>
#include <wingvin_d3d12.h>
#include <wingvin_near.h>

#include <cstring>
#include <string>

namespace {
#define CHECK(cond) do { if (!(cond)) return #cond; } while (0)

using vise::core::FiberScheduler;
using vise::core::invoke_guarded;

void read_null(void*) { (void)*static_cast<volatile int*>(nullptr); }
void nothing(void*) {}

const char* faults_are_caught()
{
    const auto report = invoke_guarded(&read_null, nullptr);
    CHECK(report.faulted);
    CHECK(report.exception_code == 0xC0000005u);
    CHECK(report.fault_addr == 0u);
    CHECK(!invoke_guarded(&nothing, nullptr).faulted);
    // An inner guard keeps its fault from the outer one.
    bool inner = false;
    CHECK(!invoke_guarded([](void* p) { *static_cast<bool*>(p) = invoke_guarded(&read_null, nullptr).faulted; }, &inner).faulted);
    CHECK(inner);
    return nullptr;
}

int g_steps = 0;
bool g_fault_seen = false;
const void* g_fiber = nullptr;

const char* fibers_wait_and_keep_their_guards()
{
    g_steps = 0;
    FiberScheduler scheduler;
    vise_handle_t handle{};
    CHECK(FiberScheduler::running_fiber() == nullptr);
    CHECK(scheduler.spawn([](void*) {
        (void)invoke_guarded([](void*) {
            g_fiber = FiberScheduler::running_fiber();
            ++g_steps;
            (void)FiberScheduler::yield_ms(10.0); // while guarded
            ++g_steps;
            (void)*static_cast<volatile int*>(nullptr);
        }, nullptr);
        g_fault_seen = true;
        (void)FiberScheduler::yield_ms(0.0);
        ++g_steps;
    }, nullptr, &handle) == VISE_OK);
    CHECK(scheduler.tick(0.001) == VISE_OK && g_steps == 1 && g_fiber != nullptr);
    CHECK(FiberScheduler::running_fiber() == nullptr);
    CHECK(invoke_guarded(&read_null, nullptr).faulted); // the host's own, with a guarded fiber waiting
    CHECK(scheduler.tick(0.001) == VISE_OK && g_steps == 1);
    CHECK(scheduler.tick(0.020) == VISE_OK && g_steps == 2 && g_fault_seen);
    CHECK(scheduler.tick(0.001) == VISE_OK && g_steps == 3 && scheduler.active_count() == 0u);
    return nullptr;
}

const char* the_posix_layer()
{
    auto* const p = static_cast<char*>(mmap(nullptr, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0));
    CHECK(p != MAP_FAILED);
    p[0] = 7;
    wingvin::Page pages[2];
    CHECK(wingvin::pages(reinterpret_cast<uintptr_t>(p), 2, pages));
    CHECK(pages[0] == wingvin::Page::present && pages[1] == wingvin::Page::absent);
    char out[8]{};
    CHECK(vise::luau::read_bytes(reinterpret_cast<uintptr_t>(p), out, sizeof(out)));
    CHECK(mprotect(p, 4096, PROT_NONE) == 0);
    CHECK(!vise::luau::read_bytes(reinterpret_cast<uintptr_t>(p), out, sizeof(out)));
    CHECK(munmap(p, 8192) == 0);
    // Outside the first 65536 characters, both ways; and what is no text at all.
    CHECK(wingvin::wide("\xF0\x9F\x98\x80") == L"\xD83D\xDE00");
    CHECK(wingvin::utf8(L"\xD83D\xDE00") == "\xF0\x9F\x98\x80");
    CHECK(wingvin::wide("\xFF").empty());
    Dl_info info{};
    CHECK(dladdr(reinterpret_cast<const void*>(&the_posix_layer), &info) != 0 && info.dli_fbase);
    CHECK(dlopen("no-such-library.dll", RTLD_NOW) == nullptr && dlerror() != nullptr && dlerror() == nullptr);
    void* const k = dlopen("kernel32.dll", RTLD_NOW);
    CHECK(k != nullptr && dlsym(k, "GetTickCount64") != nullptr && dlsym(k, "nothing_like_it") == nullptr);
    CHECK(dlclose(k) == 0);
    return nullptr;
}

const char* near_memory_falls_back_across_pools()
{
    const size_t kept = wingvin_near_keep(uintptr_t{0x140000000}, size_t{0x0B200000}, 4u);
    CHECK(kept > 4u);
    const size_t left = wingvin_near_leave_for_host(6u);
    CHECK(left > 0u && left <= 6u);
    size_t gives = 0u;
    while (wingvin_near_give())
        ++gives;
    // Must give back more than the initial 4 pieces in g_near (falling back to g_near_below/g_near_above).
    CHECK(gives * 2u >= kept - left);
    CHECK(!wingvin_near_give());
    return nullptr;
}
const char* d3d12_offscreen_bridge_reads_back_drawn_frame()
{
    CHECK(wingvin_d3d12_self_test() == 0);
    return nullptr;
}
} // namespace

extern "C" const char* vise_windows_guards_test(int which)
{
    if (which == 0) return faults_are_caught();
    if (which == 1) return fibers_wait_and_keep_their_guards();
    if (which == 2) return the_posix_layer();
    if (which == 3) return near_memory_falls_back_across_pools();
    return d3d12_offscreen_bridge_reads_back_drawn_frame();
}
