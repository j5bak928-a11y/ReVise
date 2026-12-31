// Offscreen Direct3D 12 swapchain bridge for WingVIn (Vulkan host).
//
// Original Windows overlay mods (DriveHUD, ImGui/kiero D3D12 mods, etc.) hook
// ID3D12CommandQueue::ExecuteCommandLists and IDXGISwapChain::Present at startup.
// WingVIn renders with Vulkan and never creates a D3D12 swapchain, so those mods see
// nothing to draw on. When d3d12.dll is detected in the process, this bridge creates
// a hidden offscreen ID3D12Device + ID3D12CommandQueue + IDXGISwapChain3
// (DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL, R8G8B8A8_UNORM), clears each backbuffer to
// transparent (0,0,0,0), calls ExecuteCommandLists + Present(0, 0) so any hooked
// D3D12 mod draws onto it, copies the presented backbuffer to a readback buffer, and
// publishes non-empty RGBA8 frames to WingVIn's host->gpu_ext.set_external_overlay.
//
// Zero static link dependencies on d3d12.dll or dxgi.dll (loaded dynamically only when
// needed), and zero GPU/CPU cost when no D3D12 mod is loaded.

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d3d12.h>
#include <dxgi1_4.h>

#include "wingvin_d3d12.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

namespace {

using PFN_CreateDXGIFactory2 = HRESULT(WINAPI*)(UINT, REFIID, void**);
using PFN_D3D12CreateDevice = HRESULT(WINAPI*)(IUnknown*, D3D_FEATURE_LEVEL, REFIID, void**);

constexpr uint32_t kMinDim = 320u;
constexpr uint32_t kMaxW = 3840u;
constexpr uint32_t kMaxH = 2160u;
constexpr UINT kBufferCount = 2u;

struct BridgeState {
    std::atomic<wingvin_d3d12_log_fn> log_fn{nullptr};
    std::atomic<uint32_t> wanted_w{1280u};
    std::atomic<uint32_t> wanted_h{720u};
    std::atomic<bool> started{false};
    std::atomic<bool> stopping{false};
    std::atomic<bool> require_mod_import{true};
    std::atomic<bool> prefer_hardware{false};
    std::atomic<bool> saw_d3d12_mod{false};
    std::atomic<uint64_t> last_probe_tick{0u};

    std::mutex start_mutex;
    std::thread worker;

    // Published frame (worker writes to staging_, copies into published_ under mutex).
    std::mutex frame_mutex;
    std::vector<uint8_t> published_rgba;
    uint32_t published_w = 0u;
    uint32_t published_h = 0u;
    uint64_t published_gen = 0u;
    bool has_pixels = false;

    // Snapshot held exclusively by provider callback thread so rgba_ptr remains valid
    // until the next provider invocation.
    std::vector<uint8_t> provider_rgba;
    uint32_t provider_w = 0u;
    uint32_t provider_h = 0u;
    uint64_t provider_gen = 0u;
    bool provider_has_pixels = false;
};

BridgeState g_bridge;

void emit_log(int warn, const char* msg)
{
    if (auto fn = g_bridge.log_fn.load(std::memory_order_acquire))
        fn(warn, msg);
}

uint32_t clamp_dim(uint32_t v, uint32_t lo, uint32_t hi) noexcept
{
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

struct D3D12Context {
    HWND hwnd = nullptr;
    IDXGIFactory4* factory = nullptr;
    ID3D12Device* device = nullptr;
    ID3D12CommandQueue* queue = nullptr;
    IDXGISwapChain3* swap_chain = nullptr;
    ID3D12DescriptorHeap* rtv_heap = nullptr;
    UINT rtv_step = 0u;
    ID3D12Resource* buffers[kBufferCount]{};
    ID3D12CommandAllocator* alloc = nullptr;
    ID3D12GraphicsCommandList* cmd = nullptr;
    ID3D12Resource* readback = nullptr;
    D3D12_PLACED_SUBRESOURCE_FOOTPRINT footprint{};
    UINT64 readback_bytes = 0u;
    ID3D12Fence* fence = nullptr;
    HANDLE fence_event = nullptr;
    UINT64 fence_val = 0u;
    uint32_t width = 0u;
    uint32_t height = 0u;
    bool used_warp = false;

    void wait_gpu() noexcept
    {
        if (!queue || !fence || !fence_event) return;
        const UINT64 target = ++fence_val;
        if (SUCCEEDED(queue->Signal(fence, target)) && fence->GetCompletedValue() < target) {
            fence->SetEventOnCompletion(target, fence_event);
            WaitForSingleObject(fence_event, 1500);
        }
    }

    void release_buffers() noexcept
    {
        if (readback) { readback->Release(); readback = nullptr; }
        for (UINT i = 0; i < kBufferCount; ++i) {
            if (buffers[i]) { buffers[i]->Release(); buffers[i] = nullptr; }
        }
    }

    bool setup_buffers() noexcept
    {
        release_buffers();
        D3D12_CPU_DESCRIPTOR_HANDLE rtv = rtv_heap->GetCPUDescriptorHandleForHeapStart();
        for (UINT i = 0; i < kBufferCount; ++i) {
            if (FAILED(swap_chain->GetBuffer(i, __uuidof(ID3D12Resource), reinterpret_cast<void**>(&buffers[i]))) ||
                !buffers[i]) {
                return false;
            }
            D3D12_CPU_DESCRIPTOR_HANDLE h = rtv;
            h.ptr += i * rtv_step;
            device->CreateRenderTargetView(buffers[i], nullptr, h);
        }
        D3D12_RESOURCE_DESC desc = buffers[0]->GetDesc();
        UINT num_rows = 0u;
        UINT64 row_size = 0u;
        device->GetCopyableFootprints(&desc, 0u, 1u, 0u, &footprint, &num_rows, &row_size, &readback_bytes);
        if (readback_bytes == 0u) return false;

        D3D12_HEAP_PROPERTIES hp{};
        hp.Type = D3D12_HEAP_TYPE_READBACK;
        D3D12_RESOURCE_DESC rb{};
        rb.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER;
        rb.Width = readback_bytes;
        rb.Height = 1u;
        rb.DepthOrArraySize = 1u;
        rb.MipLevels = 1u;
        rb.SampleDesc.Count = 1u;
        rb.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
        if (FAILED(device->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rb, D3D12_RESOURCE_STATE_COPY_DEST,
                                                   nullptr, __uuidof(ID3D12Resource),
                                                   reinterpret_cast<void**>(&readback))) ||
            !readback) {
            return false;
        }
        width = static_cast<uint32_t>(desc.Width);
        height = desc.Height;
        return true;
    }

    bool init(uint32_t w, uint32_t h) noexcept
    {
        HMODULE dxgi = LoadLibraryW(L"dxgi.dll");
        HMODULE d3d12 = LoadLibraryW(L"d3d12.dll");
        if (!dxgi || !d3d12) return false;
        auto pCreateFactory2 = reinterpret_cast<PFN_CreateDXGIFactory2>(GetProcAddress(dxgi, "CreateDXGIFactory2"));
        auto pCreateDevice = reinterpret_cast<PFN_D3D12CreateDevice>(GetProcAddress(d3d12, "D3D12CreateDevice"));
        if (!pCreateFactory2 || !pCreateDevice) return false;

        static const wchar_t* kClassName = L"ReVISE_D3D12_Bridge_Wnd";
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = DefWindowProcW;
        wc.hInstance = GetModuleHandleW(nullptr);
        wc.lpszClassName = kClassName;
        RegisterClassExW(&wc);

        w = clamp_dim(w, kMinDim, kMaxW);
        h = clamp_dim(h, kMinDim, kMaxH);
        hwnd = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, kClassName, L"", WS_POPUP,
                               -32000, -32000, static_cast<int>(w), static_cast<int>(h),
                               nullptr, nullptr, wc.hInstance, nullptr);
        if (!hwnd) return false;

        if (FAILED(pCreateFactory2(0u, __uuidof(IDXGIFactory4), reinterpret_cast<void**>(&factory))) || !factory)
            return false;

        // Prefer WARP software adapter by default so the D3D12 bridge cannot collide
        // with AMD FSR / NVIDIA DLSS frame generation on the hardware GPU driver.
        const char* mode = std::getenv("REVISE_D3D12_BRIDGE");
        const bool prefer_hardware =
            g_bridge.prefer_hardware.load(std::memory_order_acquire) ||
            (mode && _stricmp(mode, "hardware") == 0);
        HRESULT hr = E_FAIL;
        if (prefer_hardware) {
            hr = pCreateDevice(nullptr, D3D_FEATURE_LEVEL_11_0, __uuidof(ID3D12Device),
                               reinterpret_cast<void**>(&device));
        }
        if (FAILED(hr) || !device) {
            IDXGIAdapter* warp = nullptr;
            if (SUCCEEDED(factory->EnumWarpAdapter(__uuidof(IDXGIAdapter), reinterpret_cast<void**>(&warp))) && warp) {
                hr = pCreateDevice(warp, D3D_FEATURE_LEVEL_11_0, __uuidof(ID3D12Device),
                                   reinterpret_cast<void**>(&device));
                warp->Release();
                if (SUCCEEDED(hr) && device)
                    used_warp = true;
            }
        }
        if ((FAILED(hr) || !device) && !prefer_hardware) {
            hr = pCreateDevice(nullptr, D3D_FEATURE_LEVEL_11_0, __uuidof(ID3D12Device),
                               reinterpret_cast<void**>(&device));
        }
        if (FAILED(hr) || !device) return false;

        D3D12_COMMAND_QUEUE_DESC qd{};
        qd.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
        if (FAILED(device->CreateCommandQueue(&qd, __uuidof(ID3D12CommandQueue), reinterpret_cast<void**>(&queue))) ||
            !queue) {
            return false;
        }

        DXGI_SWAP_CHAIN_DESC1 scd{};
        scd.Width = w;
        scd.Height = h;
        scd.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
        scd.SampleDesc.Count = 1u;
        scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
        scd.BufferCount = kBufferCount;
        scd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
        scd.AlphaMode = DXGI_ALPHA_MODE_IGNORE;

        IDXGISwapChain1* sc1 = nullptr;
        if (FAILED(factory->CreateSwapChainForHwnd(queue, hwnd, &scd, nullptr, nullptr, &sc1)) || !sc1)
            return false;
        hr = sc1->QueryInterface(__uuidof(IDXGISwapChain3), reinterpret_cast<void**>(&swap_chain));
        sc1->Release();
        if (FAILED(hr) || !swap_chain) return false;

        D3D12_DESCRIPTOR_HEAP_DESC hd{};
        hd.NumDescriptors = kBufferCount;
        hd.Type = D3D12_DESCRIPTOR_HEAP_TYPE_RTV;
        if (FAILED(device->CreateDescriptorHeap(&hd, __uuidof(ID3D12DescriptorHeap),
                                                reinterpret_cast<void**>(&rtv_heap))) || !rtv_heap) {
            return false;
        }
        rtv_step = device->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);

        if (FAILED(device->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, __uuidof(ID3D12CommandAllocator),
                                                  reinterpret_cast<void**>(&alloc))) || !alloc) {
            return false;
        }
        if (FAILED(device->CreateCommandList(0u, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc, nullptr,
                                             __uuidof(ID3D12GraphicsCommandList), reinterpret_cast<void**>(&cmd))) ||
            !cmd) {
            return false;
        }
        cmd->Close();

        if (FAILED(device->CreateFence(0u, D3D12_FENCE_FLAG_NONE, __uuidof(ID3D12Fence),
                                       reinterpret_cast<void**>(&fence))) || !fence) {
            return false;
        }
        fence_event = CreateEventW(nullptr, FALSE, FALSE, nullptr);
        if (!fence_event) return false;

        return setup_buffers();
    }

    bool resize(uint32_t w, uint32_t h) noexcept
    {
        w = clamp_dim(w, kMinDim, kMaxW);
        h = clamp_dim(h, kMinDim, kMaxH);
        if (w == width && h == height) return true;
        wait_gpu();
        release_buffers();
        SetWindowPos(hwnd, nullptr, -32000, -32000, static_cast<int>(w), static_cast<int>(h),
                     SWP_NOACTIVATE | SWP_NOZORDER);
        if (FAILED(swap_chain->ResizeBuffers(kBufferCount, w, h, DXGI_FORMAT_R8G8B8A8_UNORM, 0u)))
            return false;
        return setup_buffers();
    }

    // Runs one Present cycle; optional `extra_draw` is used only by the self-test.
    bool render_frame(std::vector<uint8_t>& out_rgba, bool& out_has_pixels,
                      void (*extra_draw)(ID3D12GraphicsCommandList*, D3D12_CPU_DESCRIPTOR_HANDLE) = nullptr) noexcept
    {
        const UINT idx = swap_chain->GetCurrentBackBufferIndex();
        if (idx >= kBufferCount || !buffers[idx]) return false;

        if (FAILED(alloc->Reset()) || FAILED(cmd->Reset(alloc, nullptr)))
            return false;

        D3D12_RESOURCE_BARRIER b{};
        b.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
        b.Transition.pResource = buffers[idx];
        b.Transition.StateBefore = D3D12_RESOURCE_STATE_PRESENT;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_RENDER_TARGET;
        b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        cmd->ResourceBarrier(1u, &b);

        D3D12_CPU_DESCRIPTOR_HANDLE rtv = rtv_heap->GetCPUDescriptorHandleForHeapStart();
        rtv.ptr += idx * rtv_step;
        const float zero[4] = {0.0f, 0.0f, 0.0f, 0.0f};
        cmd->ClearRenderTargetView(rtv, zero, 0u, nullptr);
        if (extra_draw)
            extra_draw(cmd, rtv);

        b.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_PRESENT;
        cmd->ResourceBarrier(1u, &b);
        if (FAILED(cmd->Close())) return false;

        // 1. Submit clear on our D3D12 queue (gives hooked ExecuteCommandLists mods our queue!).
        ID3D12CommandList* lists[1] = {cmd};
        queue->ExecuteCommandLists(1u, lists);

        // 2. Call Present(0, 0) (triggers hooked D3D12 mods to draw onto buffers[idx]!).
        (void)swap_chain->Present(0u, 0u);
        wait_gpu();

        // 3. Copy the preserved FLIP_SEQUENTIAL backbuffer to readback.
        if (FAILED(alloc->Reset()) || FAILED(cmd->Reset(alloc, nullptr)))
            return false;
        b.Transition.StateBefore = D3D12_RESOURCE_STATE_PRESENT;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_COPY_SOURCE;
        cmd->ResourceBarrier(1u, &b);

        D3D12_TEXTURE_COPY_LOCATION src{};
        src.pResource = buffers[idx];
        src.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
        src.SubresourceIndex = 0u;
        D3D12_TEXTURE_COPY_LOCATION dst{};
        dst.pResource = readback;
        dst.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
        dst.PlacedFootprint = footprint;
        cmd->CopyTextureRegion(&dst, 0u, 0u, 0u, &src, nullptr);

        b.Transition.StateBefore = D3D12_RESOURCE_STATE_COPY_SOURCE;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_PRESENT;
        cmd->ResourceBarrier(1u, &b);
        if (FAILED(cmd->Close())) return false;

        queue->ExecuteCommandLists(1u, lists);
        wait_gpu();

        uint8_t* mapped = nullptr;
        const D3D12_RANGE rr{0u, static_cast<SIZE_T>(readback_bytes)};
        if (FAILED(readback->Map(0u, &rr, reinterpret_cast<void**>(&mapped))) || !mapped)
            return false;

        const std::size_t tight_row = static_cast<std::size_t>(width) * 4u;
        const std::size_t total = tight_row * static_cast<std::size_t>(height);
        out_rgba.resize(total);

        bool any_drawn = false;
        const UINT pitch = footprint.Footprint.RowPitch;
        for (uint32_t y = 0; y < height; ++y) {
            const uint8_t* src_row = mapped + static_cast<std::size_t>(y) * pitch;
            uint8_t* dst_row = out_rgba.data() + static_cast<std::size_t>(y) * tight_row;
            std::memcpy(dst_row, src_row, tight_row);
            const uint32_t* px = reinterpret_cast<const uint32_t*>(dst_row);
            for (uint32_t x = 0; x < width; ++x) {
                const uint32_t v = px[x];
                if (v != 0u) {
                    any_drawn = true;
                    // If a D3D12 mod wrote non-black RGB with A=0, promote A to 255 so it shows.
                    if ((v & 0xFF000000u) == 0u) {
                        dst_row[x * 4u + 3u] = 255u;
                    }
                }
            }
        }
        const D3D12_RANGE wr{0u, 0u};
        readback->Unmap(0u, &wr);
        out_has_pixels = any_drawn;
        return true;
    }

    void destroy() noexcept
    {
        wait_gpu();
        release_buffers();
        if (fence_event) { CloseHandle(fence_event); fence_event = nullptr; }
        if (fence) { fence->Release(); fence = nullptr; }
        if (cmd) { cmd->Release(); cmd = nullptr; }
        if (alloc) { alloc->Release(); alloc = nullptr; }
        if (rtv_heap) { rtv_heap->Release(); rtv_heap = nullptr; }
        if (swap_chain) { swap_chain->Release(); swap_chain = nullptr; }
        if (queue) { queue->Release(); queue = nullptr; }
        if (device) { device->Release(); device = nullptr; }
        if (factory) { factory->Release(); factory = nullptr; }
        if (hwnd) { DestroyWindow(hwnd); hwnd = nullptr; }
    }
};

void worker_main()
{
    D3D12Context ctx;
    const uint32_t init_w = g_bridge.wanted_w.load(std::memory_order_acquire);
    const uint32_t init_h = g_bridge.wanted_h.load(std::memory_order_acquire);
    if (!ctx.init(init_w, init_h)) {
        emit_log(1, "d3d12 bridge: could not create offscreen Direct3D 12 swapchain");
        ctx.destroy();
        return;
    }
    char msg[160];
    std::snprintf(msg, sizeof(msg), "d3d12 bridge: ready (%ux%u, %s)",
                  ctx.width, ctx.height, ctx.used_warp ? "WARP" : "hardware");
    emit_log(0, msg);

    std::vector<uint8_t> staging;
    bool logged_first_draw = false;
    while (!g_bridge.stopping.load(std::memory_order_acquire)) {
        // Pump messages for our hidden HWND so DXGI stays responsive.
        MSG m{};
        while (PeekMessageW(&m, ctx.hwnd, 0, 0, PM_REMOVE)) {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
        const uint32_t w = g_bridge.wanted_w.load(std::memory_order_acquire);
        const uint32_t h = g_bridge.wanted_h.load(std::memory_order_acquire);
        if (w != ctx.width || h != ctx.height) {
            (void)ctx.resize(w, h);
        }
        bool any = false;
        if (ctx.render_frame(staging, any)) {
            if (any && !logged_first_draw) {
                logged_first_draw = true;
                emit_log(0, "d3d12 bridge: received drawn frame from Direct3D 12 mod");
            }
            std::scoped_lock lock(g_bridge.frame_mutex);
            g_bridge.has_pixels = any;
            if (any) {
                g_bridge.published_rgba.swap(staging);
                g_bridge.published_w = ctx.width;
                g_bridge.published_h = ctx.height;
                ++g_bridge.published_gen;
            }
        }
        // ~30 Hz when a mod is actively drawing, ~4 Hz idle probe so CPU/GPU cost stays negligible.
        std::this_thread::sleep_for(std::chrono::milliseconds(any ? 33 : 250));
    }

    ctx.destroy();
    {
        std::scoped_lock lock(g_bridge.frame_mutex);
        g_bridge.has_pixels = false;
        g_bridge.published_rgba.clear();
    }
}

void self_test_draw(ID3D12GraphicsCommandList* cmd, D3D12_CPU_DESCRIPTOR_HANDLE rtv)
{
    const float coral[4] = {0.85f, 0.33f, 0.44f, 1.0f};
    const D3D12_RECT rect{16, 16, 96, 64};
    cmd->ClearRenderTargetView(rtv, coral, 1u, &rect);
}

} // namespace

extern "C" void wingvin_d3d12_init(wingvin_d3d12_log_fn log_fn)
{
    g_bridge.log_fn.store(log_fn, std::memory_order_release);
}

extern "C" void wingvin_d3d12_set_require_mod_import(int require_mod_import)
{
    g_bridge.require_mod_import.store(require_mod_import != 0, std::memory_order_release);
}

extern "C" void wingvin_d3d12_set_prefer_hardware(int prefer_hardware)
{
    g_bridge.prefer_hardware.store(prefer_hardware != 0, std::memory_order_release);
}

namespace {

bool read_at(HANDLE file, uint64_t offset, void* out, DWORD len) noexcept
{
    LARGE_INTEGER li{};
    li.QuadPart = static_cast<LONGLONG>(offset);
    if (!SetFilePointerEx(file, li, nullptr, FILE_BEGIN))
        return false;
    DWORD read = 0u;
    return ReadFile(file, out, len, &read, nullptr) && read == len;
}

bool rva_to_offset(uint32_t rva, const std::vector<IMAGE_SECTION_HEADER>& secs, uint64_t file_size,
                   uint64_t& out) noexcept
{
    for (const auto& s : secs) {
        const uint32_t span = (std::max)(s.Misc.VirtualSize, s.SizeOfRawData);
        if (rva >= s.VirtualAddress && rva - s.VirtualAddress < span) {
            const uint64_t delta = static_cast<uint64_t>(rva - s.VirtualAddress);
            if (delta >= s.SizeOfRawData)
                return false;
            const uint64_t off = static_cast<uint64_t>(s.PointerToRawData) + delta;
            if (off >= file_size)
                return false;
            out = off;
            return true;
        }
    }
    return false;
}

bool is_d3d12_dll_name(const char* name) noexcept
{
    if (!name) return false;
    return _stricmp(name, "d3d12.dll") == 0 || _stricmp(name, "d3d12core.dll") == 0;
}

bool read_dll_name(HANDLE file, uint32_t name_rva, const std::vector<IMAGE_SECTION_HEADER>& secs,
                   uint64_t file_size, char (&buf)[64]) noexcept
{
    uint64_t off = 0u;
    if (!rva_to_offset(name_rva, secs, file_size, off))
        return false;
    const DWORD to_read = static_cast<DWORD>((std::min<uint64_t>)(sizeof(buf) - 1u, file_size - off));
    if (to_read == 0u) return false;
    std::memset(buf, 0, sizeof(buf));
    if (!read_at(file, off, buf, to_read))
        return false;
    buf[to_read] = '\0';
    return true;
}

bool match_ascii_ci(const uint8_t* data, std::size_t len, const char* pat, std::size_t pat_len) noexcept
{
    if (len < pat_len) return false;
    for (std::size_t i = 0u; i + pat_len <= len; ++i) {
        std::size_t j = 0u;
        while (j < pat_len) {
            unsigned char c = data[i + j];
            if (c >= 'A' && c <= 'Z') c = static_cast<unsigned char>(c - 'A' + 'a');
            if (c != static_cast<unsigned char>(pat[j])) break;
            ++j;
        }
        if (j == pat_len) return true;
    }
    return false;
}

bool match_utf16_ci(const uint8_t* data, std::size_t len, const char* pat, std::size_t pat_len) noexcept
{
    const std::size_t byte_len = pat_len * 2u;
    if (len < byte_len) return false;
    for (std::size_t i = 0u; i + byte_len <= len; ++i) {
        std::size_t j = 0u;
        while (j < pat_len) {
            unsigned char lo = data[i + j * 2u];
            unsigned char hi = data[i + j * 2u + 1u];
            if (hi != 0u) break;
            if (lo >= 'A' && lo <= 'Z') lo = static_cast<unsigned char>(lo - 'A' + 'a');
            if (lo != static_cast<unsigned char>(pat[j])) break;
            ++j;
        }
        if (j == pat_len) return true;
    }
    return false;
}

// Scans a mod binary (capped at 64 MiB) for embedded ASCII or UTF-16LE references
// to `d3d12.dll` or `D3D12CreateDevice`, catching mods that call LoadLibrary/GetProcAddress.
bool scan_dynamic_d3d12_strings(HANDLE file, uint64_t file_size) noexcept
{
    constexpr uint64_t kMaxScanBytes = 64ull * 1024ull * 1024ull;
    constexpr std::size_t kChunkBytes = 256u * 1024u;
    constexpr std::size_t kOverlap = 64u;
    const uint64_t limit = (std::min)(file_size, kMaxScanBytes);
    LARGE_INTEGER zero{};
    if (!SetFilePointerEx(file, zero, nullptr, FILE_BEGIN))
        return false;
    std::vector<uint8_t> buf(kChunkBytes + kOverlap, 0u);
    std::size_t carry = 0u;
    uint64_t done = 0u;
    while (done < limit) {
        const DWORD want = static_cast<DWORD>((std::min<uint64_t>)(kChunkBytes, limit - done));
        DWORD got = 0u;
        if (!ReadFile(file, buf.data() + carry, want, &got, nullptr) || got == 0u)
            break;
        const std::size_t total = carry + got;
        if (match_ascii_ci(buf.data(), total, "d3d12createdevice", 17u) ||
            match_utf16_ci(buf.data(), total, "d3d12createdevice", 17u) ||
            match_ascii_ci(buf.data(), total, "d3d12.dll", 9u) ||
            match_utf16_ci(buf.data(), total, "d3d12.dll", 9u)) {
            return true;
        }
        carry = (std::min)(total, kOverlap);
        std::memmove(buf.data(), buf.data() + total - carry, carry);
        done += got;
    }
    return false;
}

} // namespace

extern "C" int wingvin_d3d12_mod_imports_d3d12(const wchar_t* path)
{
    if (!path || !*path) return 0;
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                              nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE)
        return 0;
    LARGE_INTEGER fsz{};
    bool found = false;
    if (GetFileSizeEx(file, &fsz) && fsz.QuadPart >= static_cast<LONGLONG>(sizeof(IMAGE_DOS_HEADER))) {
        const uint64_t file_size = static_cast<uint64_t>(fsz.QuadPart);
        IMAGE_DOS_HEADER dos{};
        if (read_at(file, 0u, &dos, sizeof(dos)) && dos.e_magic == IMAGE_DOS_SIGNATURE && dos.e_lfanew >= 0) {
            const uint64_t nt_off = static_cast<uint64_t>(dos.e_lfanew);
            uint32_t sig = 0u;
            IMAGE_FILE_HEADER fh{};
            if (nt_off + 4u + sizeof(fh) <= file_size && read_at(file, nt_off, &sig, 4u) &&
                sig == IMAGE_NT_SIGNATURE && read_at(file, nt_off + 4u, &fh, sizeof(fh)) &&
                fh.NumberOfSections > 0u && fh.NumberOfSections <= 96u) {
                const uint64_t opt_off = nt_off + 4u + sizeof(fh);
                uint16_t magic = 0u;
                IMAGE_DATA_DIRECTORY dirs[IMAGE_NUMBEROF_DIRECTORY_ENTRIES]{};
                bool ok_opt = false;
                if (opt_off + sizeof(uint16_t) <= file_size && read_at(file, opt_off, &magic, sizeof(magic))) {
                    if (magic == IMAGE_NT_OPTIONAL_HDR64_MAGIC && fh.SizeOfOptionalHeader >= sizeof(IMAGE_OPTIONAL_HEADER64)) {
                        IMAGE_OPTIONAL_HEADER64 oh{};
                        if (opt_off + sizeof(oh) <= file_size && read_at(file, opt_off, &oh, sizeof(oh))) {
                            std::memcpy(dirs, oh.DataDirectory, sizeof(dirs));
                            ok_opt = true;
                        }
                    } else if (magic == IMAGE_NT_OPTIONAL_HDR32_MAGIC && fh.SizeOfOptionalHeader >= sizeof(IMAGE_OPTIONAL_HEADER32)) {
                        IMAGE_OPTIONAL_HEADER32 oh{};
                        if (opt_off + sizeof(oh) <= file_size && read_at(file, opt_off, &oh, sizeof(oh))) {
                            std::memcpy(dirs, oh.DataDirectory, sizeof(dirs));
                            ok_opt = true;
                        }
                    }
                }
                const uint64_t sec_off = opt_off + fh.SizeOfOptionalHeader;
                if (ok_opt && sec_off + static_cast<uint64_t>(fh.NumberOfSections) * sizeof(IMAGE_SECTION_HEADER) <= file_size) {
                    std::vector<IMAGE_SECTION_HEADER> secs(fh.NumberOfSections);
                    if (read_at(file, sec_off, secs.data(),
                                static_cast<DWORD>(secs.size() * sizeof(IMAGE_SECTION_HEADER)))) {
                        // Regular imports (entry 1)
                        const auto& imp = dirs[IMAGE_DIRECTORY_ENTRY_IMPORT];
                        if (imp.VirtualAddress != 0u && imp.Size >= sizeof(IMAGE_IMPORT_DESCRIPTOR)) {
                            uint64_t off = 0u;
                            if (rva_to_offset(imp.VirtualAddress, secs, file_size, off)) {
                                const uint32_t max_desc = (std::min<uint32_t>)(imp.Size / sizeof(IMAGE_IMPORT_DESCRIPTOR), 256u);
                                for (uint32_t i = 0u; i < max_desc && off + sizeof(IMAGE_IMPORT_DESCRIPTOR) <= file_size; ++i, off += sizeof(IMAGE_IMPORT_DESCRIPTOR)) {
                                    IMAGE_IMPORT_DESCRIPTOR desc{};
                                    if (!read_at(file, off, &desc, sizeof(desc)) || desc.Name == 0u)
                                        break;
                                    char name[64]{};
                                    if (read_dll_name(file, desc.Name, secs, file_size, name) && is_d3d12_dll_name(name)) {
                                        found = true;
                                        break;
                                    }
                                }
                            }
                        }
                        // Delay-load imports (entry 13)
                        if (!found) {
                            const auto& dly = dirs[IMAGE_DIRECTORY_ENTRY_DELAY_IMPORT];
                            if (dly.VirtualAddress != 0u && dly.Size >= sizeof(IMAGE_DELAYLOAD_DESCRIPTOR)) {
                                uint64_t off = 0u;
                                if (rva_to_offset(dly.VirtualAddress, secs, file_size, off)) {
                                    const uint32_t max_desc = (std::min<uint32_t>)(dly.Size / sizeof(IMAGE_DELAYLOAD_DESCRIPTOR), 256u);
                                    for (uint32_t i = 0u; i < max_desc && off + sizeof(IMAGE_DELAYLOAD_DESCRIPTOR) <= file_size; ++i, off += sizeof(IMAGE_DELAYLOAD_DESCRIPTOR)) {
                                        IMAGE_DELAYLOAD_DESCRIPTOR desc{};
                                        if (!read_at(file, off, &desc, sizeof(desc)) || desc.DllNameRVA == 0u)
                                            break;
                                        char name[64]{};
                                        if (read_dll_name(file, desc.DllNameRVA, secs, file_size, name) && is_d3d12_dll_name(name)) {
                                            found = true;
                                            break;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        if (!found) {
            found = scan_dynamic_d3d12_strings(file, file_size);
        }
    }
    CloseHandle(file);
    return found ? 1 : 0;
}

extern "C" void wingvin_d3d12_note_mod_binary(const wchar_t* path)
{
    if (!path || !*path || g_bridge.saw_d3d12_mod.load(std::memory_order_acquire))
        return;
    if (!wingvin_d3d12_mod_imports_d3d12(path))
        return;
    const bool first = !g_bridge.saw_d3d12_mod.exchange(true, std::memory_order_acq_rel);
    if (first) {
        const wchar_t* base = wcsrchr(path, L'\\');
        const wchar_t* slash = wcsrchr(path, L'/');
        if (slash && (!base || slash > base)) base = slash;
        base = base ? base + 1 : path;
        char utf8[128]{};
        WideCharToMultiByte(CP_UTF8, 0, base, -1, utf8, static_cast<int>(sizeof(utf8) - 1), nullptr, nullptr);
        char msg[256];
        std::snprintf(msg, sizeof(msg),
                      "d3d12 bridge: detected Direct3D 12 import in mod '%s' (auto-enabling)",
                      utf8);
        emit_log(0, msg);
    }
}

extern "C" int wingvin_d3d12_has_d3d12_mod(void)
{
    return g_bridge.saw_d3d12_mod.load(std::memory_order_acquire) ? 1 : 0;
}

extern "C" void wingvin_d3d12_notify_viewport(uint32_t width, uint32_t height)
{
    if (width >= kMinDim && height >= kMinDim) {
        g_bridge.wanted_w.store(clamp_dim(width, kMinDim, kMaxW), std::memory_order_release);
        g_bridge.wanted_h.store(clamp_dim(height, kMinDim, kMaxH), std::memory_order_release);
    }
    if (g_bridge.started.load(std::memory_order_acquire) || g_bridge.stopping.load(std::memory_order_acquire))
        return;

    // In auto mode, wait until a mod binary itself imports d3d12.dll (never trigger just
    // because WingVIn's own AMD FSR Frame Generation loaded d3d12.dll).
    if (g_bridge.require_mod_import.load(std::memory_order_acquire)) {
        if (!g_bridge.saw_d3d12_mod.load(std::memory_order_acquire))
            return;
    } else {
        // Force-on mode: probe once per second for d3d12.dll in the process.
        const uint64_t now = GetTickCount64();
        const uint64_t prev = g_bridge.last_probe_tick.load(std::memory_order_relaxed);
        if (now - prev < 1000u)
            return;
        g_bridge.last_probe_tick.store(now, std::memory_order_relaxed);
        if (!GetModuleHandleW(L"d3d12.dll"))
            return;
    }

    std::scoped_lock lock(g_bridge.start_mutex);
    if (g_bridge.started.load(std::memory_order_relaxed) || g_bridge.stopping.load(std::memory_order_relaxed))
        return;
    g_bridge.started.store(true, std::memory_order_release);
    try {
        g_bridge.worker = std::thread(&worker_main);
    } catch (...) {
        g_bridge.started.store(false, std::memory_order_release);
    }
}

extern "C" bool wingvin_d3d12_provide_frame(uintptr_t, uint32_t, uint32_t,
                                            pengvin_external_overlay_frame_t* out_frame)
{
    if (!out_frame)
        return false;
    {
        std::scoped_lock lock(g_bridge.frame_mutex);
        if (!g_bridge.has_pixels || g_bridge.published_rgba.empty()) {
            g_bridge.provider_has_pixels = false;
            return false;
        }
        if (g_bridge.provider_gen != g_bridge.published_gen) {
            g_bridge.provider_rgba = g_bridge.published_rgba;
            g_bridge.provider_w = g_bridge.published_w;
            g_bridge.provider_h = g_bridge.published_h;
            g_bridge.provider_gen = g_bridge.published_gen;
        }
        g_bridge.provider_has_pixels = true;
    }
    if (!g_bridge.provider_has_pixels || g_bridge.provider_rgba.empty())
        return false;

    out_frame->width = g_bridge.provider_w;
    out_frame->height = g_bridge.provider_h;
    out_frame->generation = g_bridge.provider_gen;
    out_frame->rgba_ptr = g_bridge.provider_rgba.data();
    out_frame->rgba_len = g_bridge.provider_rgba.size();
    out_frame->placement[0] = 0.0f;
    out_frame->placement[1] = 0.0f;
    out_frame->placement[2] = 1.0f;
    out_frame->placement[3] = 1.0f;
    return true;
}

extern "C" void wingvin_d3d12_shutdown(void)
{
    g_bridge.stopping.store(true, std::memory_order_release);
    std::thread to_join;
    {
        std::scoped_lock lock(g_bridge.start_mutex);
        if (g_bridge.worker.joinable())
            to_join = std::move(g_bridge.worker);
    }
    if (to_join.joinable())
        to_join.join();
    {
        std::scoped_lock lock(g_bridge.frame_mutex);
        g_bridge.has_pixels = false;
        g_bridge.published_rgba.clear();
        g_bridge.provider_rgba.clear();
        g_bridge.provider_has_pixels = false;
    }
    g_bridge.started.store(false, std::memory_order_release);
    g_bridge.stopping.store(false, std::memory_order_release);
}

extern "C" int wingvin_d3d12_self_test(void)
{
    D3D12Context ctx;
    if (!ctx.init(320u, 240u)) {
        ctx.destroy();
        return 1;
    }
    std::vector<uint8_t> rgba;
    bool any = false;
    const bool ok = ctx.render_frame(rgba, any, &self_test_draw);
    const uint32_t w = ctx.width;
    const uint32_t h = ctx.height;
    ctx.destroy();
    if (!ok || !any || rgba.size() != static_cast<std::size_t>(w) * h * 4u)
        return 2;

    const uint8_t* bg = rgba.data() + (4u * w + 4u) * 4u;
    const uint8_t* fg = rgba.data() + (32u * w + 32u) * 4u;
    if (bg[3] != 0u) return 3;
    if (fg[0] < 200u || fg[3] != 255u) return 4;

    {
        std::scoped_lock lock(g_bridge.frame_mutex);
        g_bridge.published_rgba = rgba;
        g_bridge.published_w = w;
        g_bridge.published_h = h;
        g_bridge.published_gen = 42u;
        g_bridge.has_pixels = true;
    }
    pengvin_external_overlay_frame_t frame{};
    const bool provided = wingvin_d3d12_provide_frame(0u, w, h, &frame);
    {
        std::scoped_lock lock(g_bridge.frame_mutex);
        g_bridge.has_pixels = false;
        g_bridge.published_rgba.clear();
        g_bridge.provider_rgba.clear();
    }
    if (!provided || frame.width != w || frame.height != h || frame.generation != 42u ||
        frame.rgba_len != rgba.size()) {
        return 5;
    }
    return 0;
}
