#!/usr/bin/env bash
# Syntax-checks every C++ file VISE builds, all at once. Usage: check.sh [file ...]
cd "$(dirname "$0")/../../vise" || exit 1
CXX=$(ls "$LOCALAPPDATA"/Microsoft/WinGet/Packages/MartinStorsjo.LLVM-MinGW.UCRT*/llvm-mingw-*/bin/x86_64-w64-mingw32-clang++.exe | head -1)
out="$1"; shift; mkdir -p "$out/gen"; rm -f "$out"/*.log
[ -f "$out/gen/vise_profile_1_0_2_1.hpp" ] || printf '#pragma once\ninline constexpr char vise_profile_1_0_2_1[] = "{}";\n' > "$out/gen/vise_profile_1_0_2_1.hpp"
printf '#pragma once\ninline constexpr char VISE_MOD_VERSION[] = "0";\n' > "$out/gen/vise_build_info.hpp"
U=upstream; P=$U/plugins
INC="-I$out/gen -I$U/core/include -I$U/core/src -I../sdk/pengvin-mod/include -Iport -I$U/sdk/include -I../vise-bridge/sdk/include -I../vise-bridge/sdk/compat -I$U/compat/scripthookvi/include -I$U/compat/common -I$P/luau/include -I$P/luau/src -I$P/vise-console/src -I$P/vise-textures/src -I$P/vise-menu/src -I$P/vise-vfs/src -I$P/vise-vfs/include -I$U/compat/vicehook/src -I$U/compat/vicehook/include -Ithird_party/imgui"
for s in Common Ast Bytecode Compiler VM; do INC="$INC -Ithird_party/luau/$s/include"; done
export CXX INC out
one() { f="$1"; "$CXX" -std=c++20 -fsyntax-only -w -DNDEBUG -DPENGVIN_NATIVE -DNOMINMAX -DVISE_RELEASE_VERSION='"0"' -DVISE_VH_REVISION='"0"' -D'VH_API=extern "C"' $( [[ "$f" == *vfs* ]] && echo -Dvise_vfs_get_anim_catalog_v1=vise_vfs_get_anim_catalog_v1_impl ) -fms-extensions -ferror-limit=12 -I../wingvin/include -include wingvin_port.h $INC "$f" > "$out/$(echo "$f" | tr '/' '_').log" 2>&1 || echo "FAIL $f"; }
export -f one
if [ $# -gt 0 ]; then printf '%s\n' "$@"; else
 { ls ../wingvin/src/*.cpp; find $U/core/src $U/compat/scripthookvi/src $P/luau/src $P/vise-console/src $P/vise-textures/src $P/vise-menu/src -name '*.cpp'; ls $U/compat/common/compat_overlay.cpp $P/scarlett_image.cpp $P/vise-vfs/src/{plugin_entry,fidevice_hook,stream_hook}.cpp $U/compat/vicehook/src/{vicehook_dll,vicehook_flow,vh_pixel_textures,vh_anim_scene,vh_catalog}.cpp port/*.cpp; } | grep -vE '/(dx12_hook_discovery|dx12_imgui_overlay|dx12_overlay_host|core_dll|vtable_hook|pause_input|overlay_dx12|overlay_d3d11|menu_overlay)\.cpp$'; fi | xargs -P 8 -I{} bash -c 'one "$1"' _ {}
