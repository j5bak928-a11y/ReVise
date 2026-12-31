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

// Controls auto vs force-on mode. When require_mod_import is non-zero (default auto mode),
// the bridge only starts if a mod binary was confirmed to import d3d12.dll / d3d12core.dll,
// so WingVIn's own AMD FSR Frame Generation loading d3d12.dll never triggers it.
void wingvin_d3d12_set_require_mod_import(int require_mod_import);

// Sets whether to prefer hardware adapter over WARP (default 0 = WARP).
void wingvin_d3d12_set_prefer_hardware(int prefer_hardware);

// Returns 1 if the PE file at `path` imports d3d12.dll / d3d12core.dll (regular or delay-load)
// OR embeds dynamic LoadLibrary/GetProcAddress strings for d3d12.dll / D3D12CreateDevice
// (ASCII or UTF-16LE). Never loads the DLL; reads from disk only.
int wingvin_d3d12_mod_imports_d3d12(const wchar_t* path);

// Checks `path` for a Direct3D 12 import and enables the bridge automatically if found.
void wingvin_d3d12_note_mod_binary(const wchar_t* path);

// Returns 1 if at least one mod binary with a Direct3D 12 import has been noted.
int wingvin_d3d12_has_d3d12_mod(void);

// Called each overlay frame with WingVIn's viewport size. Does almost nothing (~10 ns)
// until activated (by a mod importing d3d12.dll in auto mode, or d3d12.dll in force-on mode);
// once triggered, starts an offscreen D3D12 swapchain worker thread so hooked Present /
// ExecuteCommandLists calls draw into a transparent RGBA8 layer composited onto WingVIn's frame.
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
