#include "host_faults.hpp"

#include <vise/fault_guard.hpp>

#include <algorithm>
#include <cstddef>
#include <cstring>

#ifdef _WIN32
#include <wingvin_near.h>
#include <wingvin_plugins.h>
#include <wingvin_region.h>
#endif

namespace {

pengvin_host_api_t g_real{};
pengvin_host_api_t g_table{};

// natives.invoke puts the title's script lock back after a fault and returns false.
bool invoke(uint64_t hash, const uint64_t* args, size_t arg_count, uint64_t* ret, size_t ret_cap)
{
    const vise::core::HostCatchesFaults host_catches;
    return g_real.natives.invoke(hash, args, arg_count, ret, ret_cap);
}

// PengVIn finds out what can be read by reading it.
bool read(uintptr_t addr, uint8_t* out, size_t len)
{
    const vise::core::HostCatchesFaults host_catches;
    return g_real.memory.read(addr, out, len);
}

bool write(uintptr_t addr, const uint8_t* data, size_t len)
{
    const vise::core::HostCatchesFaults host_catches;
    return g_real.memory.write(addr, data, len);
}

bool is_readable(uintptr_t addr, size_t len)
{
    const vise::core::HostCatchesFaults host_catches;
    return g_real.memory.is_readable(addr, len);
}

bool run_guarded(uintptr_t ctx, pengvin_guarded_fn func, uintptr_t arg, uint32_t* out_signal, uintptr_t* out_addr)
{
    const vise::core::HostCatchesFaults host_catches;
    return g_real.memory_ext.run_guarded(ctx, func, arg, out_signal, out_addr);
}

bool patch_live(uintptr_t ctx, uintptr_t addr, const uint8_t* expected, const uint8_t* new_bytes, size_t len)
{
    const vise::core::HostCatchesFaults host_catches;
    return g_real.memory_ext.patch_live(ctx, addr, expected, new_bytes, len);
}

#ifdef _WIN32
// WingVIn finds no memory near the title once that has filled up: give it a piece VISE kept, and ask again. Another
// thread can take the piece first, so a few times.
constexpr size_t kNearPieces = 512u; // 32 MiB of address space, two pieces a hook
constexpr int kNearTries = 8;

uint32_t detour_install(uintptr_t ctx, const pengvin_detour_desc_t* desc, uint64_t* out_handle)
{
    uint32_t status = g_real.detours.install(ctx, desc, out_handle);
    for (int i = 0; i < kNearTries && status == PENGVIN_HOOK_NO_MEMORY && wingvin_near_give(); ++i)
        status = g_real.detours.install(ctx, desc, out_handle);
    return status;
}

uintptr_t near_alloc(uintptr_t ctx, size_t len, uint32_t access)
{
    uintptr_t at = g_real.code.near_alloc(ctx, len, access);
    for (int i = 0; i < kNearTries && at == 0u && wingvin_near_give(); ++i)
        at = g_real.code.near_alloc(ctx, len, access);
    return at;
}

uintptr_t alloc_near_stub(const uint8_t* code, size_t len)
{
    uintptr_t at = g_real.hooks.alloc_near_stub(code, len);
    for (int i = 0; i < kNearTries && at == 0u && wingvin_near_give(); ++i)
        at = g_real.hooks.alloc_near_stub(code, len);
    return at;
}

// WingVIn looks up to 4096 regions ahead for each address that is not the title's, so a walk over the process (as
// vise-textures does to find the title's pool records) took minutes. Windows itself is asked first, and WingVIn only
// about what can be the title's: all of that lies below kTitleSpaceEnd. The answers are the ones WingVIn gives.
constexpr uintptr_t kTitleSpaceEnd = uintptr_t{1} << 37;

bool regions_query(uintptr_t ctx, uintptr_t addr, pengvin_memory_region_t* out)
{
    wingvin_region_t seen;
    if (out == nullptr || out->size < sizeof(*out) || !wingvin_region(addr, seen))
        return g_real.regions.query(ctx, addr, out);
    const bool in_title_space = addr < kTitleSpaceEnd;
    if (seen.kind == PENGVIN_MEM_IMAGE || (in_title_space && seen.state == PENGVIN_MEM_COMMIT))
        return g_real.regions.query(ctx, addr, out);
    out->owner = seen.state == PENGVIN_MEM_FREE ? 0u
                 : in_title_space               ? PENGVIN_REGION_OWNER_TITLE // reserved, by it or for it
                                                : PENGVIN_REGION_OWNER_HOST;
    out->base = seen.base;
    out->allocation_base = seen.allocation_base;
    out->region_size = seen.end - seen.base;
    out->state = seen.state;
    out->protect = seen.protect;
    out->allocation_protect = seen.allocation_protect;
    out->kind = seen.kind;
    return true;
}

// For the plugins' VirtualQuery (wingvin_plugins.h).
bool title_memory(uintptr_t at, wingvin_region_t& out) noexcept
{
    pengvin_memory_region_t seen{};
    seen.size = sizeof(seen);
    if (!g_real.regions.query(g_real.regions.ctx, at, &seen) || seen.owner != PENGVIN_REGION_OWNER_TITLE ||
        seen.state == PENGVIN_MEM_FREE)
        return false;
    out = {};
    out.base = seen.base;
    out.end = seen.base + static_cast<uintptr_t>(seen.region_size);
    out.allocation_base = seen.allocation_base;
    out.state = seen.state;
    out.protect = seen.protect;
    out.allocation_protect = seen.allocation_protect;
    out.kind = seen.kind;
    return true;
}
#endif

template <typename Fn>
void stand_aside(Fn*& call, Fn* ours)
{
    if (call)
        call = ours;
}

}  // namespace

const pengvin_host_api_t* pengvin_vise_host_catching_faults(const pengvin_host_api_t* host) noexcept
{
    if (!host)
        return nullptr;
    // An older host's table is shorter: what it lacks stays null, and `size` still says so.
    pengvin_host_api_t copy{};
    const size_t size = std::min<size_t>(host->size, sizeof(copy));
    std::memcpy(&copy, host, size);
    copy.size = static_cast<uint32_t>(size);
    g_real = copy;
    stand_aside(copy.natives.invoke, &invoke);
    stand_aside(copy.memory.read, &read);
    stand_aside(copy.memory.write, &write);
    stand_aside(copy.memory.is_readable, &is_readable);
    stand_aside(copy.memory_ext.run_guarded, &run_guarded);
    stand_aside(copy.memory_ext.patch_live, &patch_live);
#ifdef _WIN32
    stand_aside(copy.detours.install, &detour_install);
    stand_aside(copy.code.near_alloc, &near_alloc);
    stand_aside(copy.hooks.alloc_near_stub, &alloc_near_stub);
    stand_aside(copy.regions.query, &regions_query);
    if (copy.regions.query)
        wingvin_plugins_title_memory(&title_memory);
    // The title's image, also when this host does not say yet where it is (1.0.2.1 with its fixed base).
    (void)wingvin_near_keep(host->title_base ? static_cast<uintptr_t>(host->title_base) : uintptr_t{0x140000000},
                            host->title_image_size ? host->title_image_size : size_t{0x0B200000}, kNearPieces);
#endif
    g_table = copy;
    return &g_table;
}
