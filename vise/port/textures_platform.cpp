#include "textures_platform.hpp"

#include "pengvin_host.hpp"

#ifdef _WIN32
#include <wingvin_region.h>
#endif

#include <fcntl.h>
#include <smmintrin.h>
#include <sys/mman.h>
#include <sys/uio.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cstddef>
#include <cstring>
#include <string>

extern "C" const char* pengvin_vise_mod_dir() noexcept;

namespace vise_textures {

ULONGLONG GetTickCount64() noexcept
{
    return static_cast<ULONGLONG>(std::chrono::duration_cast<std::chrono::milliseconds>(
                                      std::chrono::steady_clock::now().time_since_epoch())
                                      .count());
}

std::size_t VirtualQuery(const void* address, MEMORY_BASIC_INFORMATION* out, std::size_t size) noexcept
{
    const pengvin_host_api_t* host = PENGVIN_VISE_HOST_WITH(regions);
    if (!host || !host->regions.query || !out || size < sizeof(*out))
        return 0u;
    pengvin_memory_region_t region{};
    region.size = sizeof(region);
    if (!host->regions.query(host->regions.ctx, reinterpret_cast<std::uintptr_t>(address), &region))
        return 0u;
    out->BaseAddress = reinterpret_cast<void*>(region.base);
    out->AllocationBase = reinterpret_cast<void*>(region.allocation_base);
    out->RegionSize = static_cast<std::size_t>(region.region_size);
    out->State = region.state;
    out->Protect = region.protect;
    out->Type = region.kind;
    out->Owner = region.owner;
    return sizeof(*out);
}

namespace platform {

#ifdef _WIN32
std::size_t windows_query(std::uintptr_t at, MEMORY_BASIC_INFORMATION* out) noexcept
{
    wingvin_region_t region;
    if (!wingvin_region(at, region))
        return 0u;
    const bool title = at < (std::uintptr_t{1} << 37);
    out->BaseAddress = reinterpret_cast<void*>(region.base);
    out->AllocationBase = reinterpret_cast<void*>(region.allocation_base);
    out->RegionSize = region.end - region.base;
    out->State = region.state;
    // page_runs tells uncached memory apart, and it is searched last.
    out->Protect = title ? region.protect & ~(PAGE_WRITECOMBINE | PAGE_NOCACHE) : region.protect;
    out->Type = title && region.kind == PENGVIN_MEM_MAPPED ? MEM_PRIVATE : region.kind;
    out->Owner = title ? PENGVIN_REGION_OWNER_TITLE : PENGVIN_REGION_OWNER_HOST;
    return sizeof(*out);
}
#endif

std::size_t walk_query(std::uintptr_t at, MEMORY_BASIC_INFORMATION* out) noexcept
{
#if defined(_WIN32) && !defined(VISE_TEXTURES_TEST_REGIONS)
    return windows_query(at, out);
#else
    return VirtualQuery(reinterpret_cast<const void*>(at), out, sizeof(*out));
#endif
}

const char* missing() noexcept
{
    // The file watcher's on_object and the regions table both came with mod ABI 1.6.
    const pengvin_host_api_t* host = PENGVIN_VISE_HOST_WITH(regions);
    if (!host || !host->regions.query || !host->world.watch_files)
        return "this PengVIn has no memory regions or DirectStorage file objects for mods (mod ABI 1.6)";
    return nullptr;
}

std::filesystem::path module_dir()
{
    const char* dir = pengvin_vise_mod_dir();
    return dir ? std::filesystem::path(dir) : std::filesystem::current_path();
}

std::filesystem::path packages_dir(const std::filesystem::path& base_dir)
{
    const pengvin_host_api_t* host = pengvin_vise_host();
    if (host && host->data_dir.data && host->data_dir.len != 0u) {
        return std::filesystem::path(
                   std::string(reinterpret_cast<const char*>(host->data_dir.data), host->data_dir.len)) /
               "packages";
    }
    return base_dir / "packages";
}

std::filesystem::path exe_dir()
{
    const pengvin_host_api_t* host = PENGVIN_VISE_HOST_WITH(title_dir);
    if (!host || !host->title_dir.data || host->title_dir.len == 0u)
        return {};
    return std::filesystem::path(std::string(reinterpret_cast<const char*>(host->title_dir.data),
                                             host->title_dir.len));
}

std::uint64_t watch_files(const pengvin_file_watcher_t& watcher, std::uintptr_t user) noexcept
{
    const pengvin_host_api_t* host = PENGVIN_VISE_HOST_WITH(regions);
    if (!host || !host->world.watch_files)
        return 0u;
    return host->world.watch_files(host->world.ctx, &watcher, user);
}

bool unwatch_files(std::uint64_t handle) noexcept
{
    const pengvin_host_api_t* host = pengvin_vise_host();
    if (!host || !host->world.unwatch_files || handle == 0u)
        return false;
    return host->world.unwatch_files(host->world.ctx, handle);
}

namespace {

constexpr std::uintptr_t kPage = 4096u;
constexpr std::uintptr_t kChunk = 2u << 20u;  // asked of the kernel at once, on its own boundaries

void add_run(std::vector<PageRun>& out, std::uintptr_t begin, std::uintptr_t end, bool driver)
{
    if (!out.empty() && out.back().end == begin && out.back().driver == driver)
        out.back().end = end;
    else
        out.push_back({begin, end, driver});
}

void chunk_runs(std::uintptr_t begin, std::uintptr_t end, std::vector<PageRun>& out, std::vector<PageRun>& absent,
                wingvin::Known& known)
{
    std::array<wingvin::Page, kChunk / kPage> pages;
    const std::size_t count = (end - begin) / kPage;
    if (!wingvin::pages(begin, count, pages.data(), &known)) {
        add_run(out, begin, end, false);  // Windows does not say: read it
        return;
    }
    for (std::size_t i = 0u; i < count; ++i) {
        const std::uintptr_t at = begin + i * kPage;
        if (pages[i] == wingvin::Page::present || pages[i] == wingvin::Page::uncached)
            add_run(out, at, at + kPage, pages[i] == wingvin::Page::uncached);
        else if (pages[i] == wingvin::Page::absent)
            add_run(absent, at, at + kPage, false);
    }
}

__attribute__((target("sse4.1"))) std::size_t copy_blocks_streaming(void* dst, const void* src, std::size_t n) noexcept
{
    auto* const to = static_cast<__m128i*>(dst);
    // The intrinsic takes a pointer to non-const in older compilers' headers.
    auto* const from = const_cast<__m128i*>(static_cast<const __m128i*>(src));
    const std::size_t blocks = n / 64u;
    for (std::size_t i = 0u; i < blocks * 4u; i += 4u) {
        const __m128i a = _mm_stream_load_si128(from + i);
        const __m128i b = _mm_stream_load_si128(from + i + 1u);
        const __m128i c = _mm_stream_load_si128(from + i + 2u);
        const __m128i d = _mm_stream_load_si128(from + i + 3u);
        _mm_storeu_si128(to + i, a);
        _mm_storeu_si128(to + i + 1u, b);
        _mm_storeu_si128(to + i + 2u, c);
        _mm_storeu_si128(to + i + 3u, d);
    }
    return blocks * 64u;
}

} // namespace

void page_runs(std::uintptr_t begin, std::uintptr_t end, std::vector<PageRun>& out, std::vector<PageRun>& absent)
{
    wingvin::Known known;
    while (begin < end) {
        const std::uintptr_t next = std::min(end, (begin / kChunk + 1u) * kChunk);
        chunk_runs(begin, next, out, absent, known);
        begin = next;
    }
}

PageMap::PageMap() noexcept = default;
PageMap::~PageMap() = default;

// Windows does not tell a page that was paged out from one never written.
bool PageMap::written_runs(std::uintptr_t, std::uintptr_t, std::vector<PageRun>&)
{
    return false;
}

bool reads_uncached(std::uintptr_t at, void* scratch) noexcept
{
    // A page's second read comes from the cache in 0.1 us; write-combined memory takes 10 us (RAM) to 90 us (the
    // card's own) every time. The best of three leaves out page faults and a lost time slice.
    auto best = std::chrono::steady_clock::duration::max();
    for (int i = 0; i < 3; ++i) {
        const auto start = std::chrono::steady_clock::now();
        std::memcpy(scratch, reinterpret_cast<const void*>(at), kPage);
        __asm__ volatile("" : : "r"(scratch) : "memory");
        best = std::min(best, std::chrono::steady_clock::now() - start);
    }
    return best > std::chrono::microseconds(3);
}

void copy_streaming(void* dst, const void* src, std::size_t n) noexcept
{
    const std::size_t done = __builtin_cpu_supports("sse4.1") ? copy_blocks_streaming(dst, src, n) : 0u;
    std::memcpy(static_cast<char*>(dst) + done, static_cast<const char*>(src) + done, n - done);
}

} // namespace platform

} // namespace vise_textures
