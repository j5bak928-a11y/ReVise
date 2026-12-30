#!/usr/bin/env bash
# companions.sh <vise package folder>: DLLs with the names VISE's own files have on Windows. Every export is passed on
# to vise.dll, where plugins made for Windows then find it. Only vise_core.dll holds code: companion_entries.S.
set -e
cd "$(dirname "$0")/.."; . ./env.sh
out="$(cygpath -u "$1")/windows"; mkdir -p "$out"; tmp="$(mktemp -d)"
have=$(llvm-readobj --coff-exports "$1/vise.dll" | awk '/Name:/{print $2}')
make() { # <file name> <export prefix>...
    local file=$1; shift
    { echo "LIBRARY \"$file\""; echo EXPORTS
      [ ${#extra[@]} = 0 ] || echo "  vise_companion_entry"
      for p in "$@"; do for e in $have; do case $e in $p*) echo "  $e = \"vise.$e\"";; esac; done; done; } > "$tmp/c.def"
    x86_64-w64-mingw32-clang -shared -nostdlib -Wl,--no-insert-timestamp -o "$out/$file" "$tmp/e.o" "${extra[@]}" "$tmp/c.def"
    echo "$file: $(llvm-readobj --coff-exports "$out/$file" | grep -c Name:) exports"
}
echo 'int __stdcall DllMainCRTStartup(void*a,unsigned b,void*c){return 1;}' > "$tmp/e.c"; x86_64-w64-mingw32-clang -c -o "$tmp/e.o" "$tmp/e.c"
x86_64-w64-mingw32-clang -c -o "$tmp/ce.o" src/companion_entries.S
x86_64-w64-mingw32-clang -O2 -c -o "$tmp/cc.o" src/companion_entries.c
extra=("$tmp/ce.o" "$tmp/cc.o")
make vise_core.dll vise_core_ vise_world_
extra=()
make vise-menu.asi vise_menu_
make vise-luau.asi vise_luau_
make vise-textures.asi vise_textures_
make vise-vfs.asi vise_vfs_
# ViceHook.dll: every ViceHook export, answered by VISE through the table it binds (vicehook_shim.cpp).
sdk=../vise-bridge/sdk
x86_64-w64-mingw32-clang++ -std=c++20 -O2 -fms-extensions -c -I include -I $sdk/compat -I $sdk/compat/vicehook -I $sdk/include \
    -include include/wingvin_port.h -o "$tmp/vh.o" $sdk/compat/vicehook/vicehook_shim.cpp
x86_64-w64-mingw32-clang++ -std=c++20 -O2 -fms-extensions -c -o "$tmp/tls.o" src/vicehook_tls.cpp # the title's data of a thread
{ echo 'LIBRARY "ViceHook.dll"'; echo EXPORTS; llvm-nm --defined-only "$tmp/vh.o" | awk '$2=="T"{print "  "$3}'; echo "  vise_vh_share_tls"; } > "$tmp/vh.def"
x86_64-w64-mingw32-clang++ -shared -static -Wl,--no-insert-timestamp -o "$out/ViceHook.dll" "$tmp/vh.o" "$tmp/tls.o" "$tmp/vh.def"
echo "ViceHook.dll: $(llvm-readobj --coff-exports "$out/ViceHook.dll" | grep -c Name:) exports, needs$(llvm-readobj --coff-imports "$out/ViceHook.dll" | awk '/^  Name:/{printf " %s",$2}')"
rm -r "$tmp"
