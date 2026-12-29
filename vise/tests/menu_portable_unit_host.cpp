// Upstream's vise-menu portable unit test (plugins/vise-menu/tests/menu_portable_unit_tests.cpp, CMake target
// vise_menu_portable_unit_tests: World Chaos logic), unchanged, with its main() renamed so tests/menu_unit.rs
// can run it.

// Its headers first, so the rename below reaches only the test's own main().
#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <limits>
#include <string_view>

#include "world_chaos_logic.hpp"

#define main vise_menu_portable_unit_tests_main
#include "../upstream/plugins/vise-menu/tests/menu_portable_unit_tests.cpp"
#undef main

extern "C" int vise_menu_portable_unit_tests()
{
    return vise_menu_portable_unit_tests_main();
}
