// WingVIn port: room for hooks near the title. Within seconds of the start the address space 2 GiB around the title's
// code is full, and WingVIn looks for a hook's memory there only when the hook is asked for. So a mod that hooks later
// keeps some of that address space from its start (reserved only: it takes no memory), and gives a piece back when
// WingVIn finds none.
#pragma once
#include <stddef.h>
#include <stdint.h>
// Keeps up to `pieces` of 64 KiB within reach of all of `size` bytes from `base`. Once per library. Answers how many.
size_t wingvin_near_keep(uintptr_t base, size_t size, size_t pieces) noexcept;
// Gives two pieces back, as many as one hook takes. False when none is left.
bool wingvin_near_give() noexcept;
// Frees up to `pieces` reserved 64 KiB holes for the host's own post-mod hooks, keeping at least half of what was held.
size_t wingvin_near_leave_for_host(size_t pieces) noexcept;
// The piece kept for the plugins that holds `at` (`wingvin_near_keep` keeps some for them on both sides of the title).
bool wingvin_near_find(uintptr_t at, uintptr_t* piece, size_t* length) noexcept;
// Gives that piece back to Windows. False when it is not kept any more.
bool wingvin_near_release(uintptr_t piece) noexcept;
