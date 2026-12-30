// WingVIn port: what original Windows plugins (`.asi`) expect of the memory around them.
//  - Free memory near the title. WingVIn and the title fill all of it, so the pieces `wingvin_near_keep` keeps are shown
//    to the plugins as free, and are theirs when they allocate there.
//  - A read of an address where nothing is fails at once. WingVIn takes a read of reserved memory for one that comes a
//    moment too early and waits 100 ms for the page, each time.
//  - A request for memory succeeds while the PC has any. To put card memory at an address, WingVIn reserves all free
//    address space for a moment but for 64 MiB of each stretch, and others wait for 40 ms at most: a larger request is
//    then refused, and a plugin that does not expect that ends the title. It is made again until the moment is over.
#pragma once
//  - The title's memory in the pieces the title asked for. WingVIn puts it together from views of 2 MiB, which Windows
//    describes one by one, and a plugin that walks one of the title's heaps would stop after the first.
#include <stddef.h>
#include <stdint.h>
#include "wingvin_region.h"
// For every library that is loaded from below `folder` from now on. `line` takes a line for the log.
void wingvin_plugins_watch(const wchar_t* folder, void (*line)(const char* text)) noexcept;
// `ask` describes the title's own memory at an address as the title sees it. False for any other memory.
void wingvin_plugins_title_memory(bool (*ask)(uintptr_t at, wingvin_region_t& out) noexcept) noexcept;
