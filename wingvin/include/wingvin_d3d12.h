#pragma once

#include <stdbool.h>
#include <stdint.h>

#include <pengvin_mod.h>

#ifdef __cplusplus
extern "C" {
#endif

// Callback used by the D3D12 bridge to report status to ReVISE's log (level: 0=info, 1=warn).
typedef void (*wingvin_d3d12_log_fn)(int warn, const char* message);

// Configures logging (call once during init on Windows). Does NOT start D3D12 yet.
void wingvin_d3d12_init(wingvin_d3d12_log_fn log_fn);

// Called each overlay frame with WingVIn's viewport size. Does almost nothing (~10 ns)
// until d3d12.dll is loaded in the process (by a D3D12 mod); once detected, starts an
// offscreen D3D12 swapchain worker thread so hooked Present / ExecuteCommandLists calls
// draw into a transparent RGBA8 layer composited onto WingVIn's Vulkan frame.
void wingvin_d3d12_notify_viewport(uint32_t width, uint32_t height);

// External overlay provider for host->gpu_ext.set_external_overlay.
// Returns false when no D3D12 mod has drawn any non-transparent pixel.
bool wingvin_d3d12_provide_frame(uintptr_t user, uint32_t width, uint32_t height,
                                 pengvin_external_overlay_frame_t* out_frame);

// Stops the worker thread and releases all D3D12/DXGI objects cleanly.
void wingvin_d3d12_shutdown(void);

// Unit test hook: verifies offscreen D3D12 swapchain creation, FLIP_SEQUENTIAL
// post-Present readback, and provide_frame output. Returns 0 on success.
int wingvin_d3d12_self_test(void);

#ifdef __cplusplus
}
#endif
