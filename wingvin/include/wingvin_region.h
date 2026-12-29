// WingVIn port: Windows' own VirtualQuery, without windows.h.
#pragma once
#include <stdint.h>
struct wingvin_region_t {
    uintptr_t base = 0; // the page holding the address
    uintptr_t end = 0;
    uintptr_t allocation_base = 0;
    uint32_t state = 0, protect = 0, allocation_protect = 0, kind = 0; // Windows' values
};
// False past user space.
bool wingvin_region(uintptr_t at, wingvin_region_t& out) noexcept;
