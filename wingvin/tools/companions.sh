#!/usr/bin/env bash
# companions.sh <vise package folder>: DLLs with the names VISE's own files have on Windows. Every export is passed on
# to vise.dll, where plugins made for Windows then find it. Only vise_core.dll holds code: companion_entries.S.
set -e
cd "$(dirname "$0")/.."; . ./env.sh
out="$(cygpath -u "$1")/windows"; mkdir -p "$out"; tmp="$(mktemp -d)"
have=$(llvm-readobj --coff-exports "$1/vise.dll" | awk '/Name:/{print $2}')
ver=$(awk -F'"' '/^version[[:space:]]*=/{print $2; exit}' ../vise/mod.toml)
ver=${ver:-0.0.0}
IFS='.' read -r v1 v2 v3 v4 <<< "${ver%%-*}"
vcsv="${v1:-0},${v2:-0},${v3:-0},${v4:-0}"
make_res() { # <file name> <description> <out.o>
    local file=$1 desc=$2 obj=$3 rc="$tmp/${file}.rc"
    cat > "$rc" <<EOF
1 VERSIONINFO
FILEVERSION $vcsv
PRODUCTVERSION $vcsv
FILEFLAGSMASK 0x3fL
FILEFLAGS 0x0L
FILEOS 0x40004L
FILETYPE 0x2L
FILESUBTYPE 0x0L
BEGIN
    BLOCK "StringFileInfo"
    BEGIN
        BLOCK "040904b0"
        BEGIN
            VALUE "CompanyName", "ReVISE"
            VALUE "FileDescription", "$desc"
            VALUE "FileVersion", "$ver"
            VALUE "InternalName", "${file%.*}"
            VALUE "LegalCopyright", "GPL-3.0-or-later"
            VALUE "OriginalFilename", "$file"
            VALUE "ProductName", "ReVISE"
            VALUE "ProductVersion", "$ver"
        END
    END
    BLOCK "VarFileInfo"
    BEGIN
        VALUE "Translation", 0x409, 1200
    END
END
EOF
    x86_64-w64-mingw32-windres -O coff "$rc" -o "$obj"
}
make() { # <file name> <description> <export prefix>...
    local file=$1 desc=$2; shift 2
    make_res "$file" "$desc" "$tmp/$file.res.o"
    { echo "LIBRARY \"$file\""; echo EXPORTS
      [ ${#extra[@]} = 0 ] || echo "  vise_companion_entry"
      for p in "$@"; do for e in $have; do case $e in $p*) echo "  $e = \"vise.$e\"";; esac; done; done; } > "$tmp/c.def"
    x86_64-w64-mingw32-clang -shared -nostdlib -Wl,--no-insert-timestamp -o "$out/$file" "$tmp/e.o" "$tmp/$file.res.o" "${extra[@]}" "$tmp/c.def"
    echo "$file: $(llvm-readobj --coff-exports "$out/$file" | grep -c Name:) exports"
}
echo 'int __stdcall DllMainCRTStartup(void*a,unsigned b,void*c){return 1;}' > "$tmp/e.c"; x86_64-w64-mingw32-clang -c -o "$tmp/e.o" "$tmp/e.c"
x86_64-w64-mingw32-clang -c -o "$tmp/ce.o" src/companion_entries.S
x86_64-w64-mingw32-clang -O2 -c -o "$tmp/cc.o" src/companion_entries.c
extra=("$tmp/ce.o" "$tmp/cc.o")
make vise_core.dll "ReVISE core companion" vise_core_ vise_world_
extra=()
make vise-menu.asi "ReVISE menu companion" vise_menu_
make vise-luau.asi "ReVISE Luau companion" vise_luau_
make vise-textures.asi "ReVISE textures companion" vise_textures_
make vise-vfs.asi "ReVISE VFS companion" vise_vfs_
# ViceHook.dll: every ViceHook export, answered by VISE through the table it binds (vicehook_shim.cpp).
sdk=../vise-bridge/sdk
x86_64-w64-mingw32-clang++ -std=c++20 -O2 -fms-extensions -c -I include -I $sdk/compat -I $sdk/compat/vicehook -I $sdk/include \
    -include include/wingvin_port.h -o "$tmp/vh.o" $sdk/compat/vicehook/vicehook_shim.cpp
x86_64-w64-mingw32-clang++ -std=c++20 -O2 -fms-extensions -c -o "$tmp/tls.o" src/vicehook_tls.cpp # the title's data of a thread
make_res ViceHook.dll "ReVISE ViceHook bridge" "$tmp/vh.res.o"
{ echo 'LIBRARY "ViceHook.dll"'; echo EXPORTS; llvm-nm --defined-only "$tmp/vh.o" | awk '$2=="T"{print "  "$3}'; echo "  vise_vh_share_tls"; } > "$tmp/vh.def"
x86_64-w64-mingw32-clang++ -shared -static -Wl,--no-insert-timestamp -o "$out/ViceHook.dll" "$tmp/vh.o" "$tmp/tls.o" "$tmp/vh.res.o" "$tmp/vh.def"
echo "ViceHook.dll: $(llvm-readobj --coff-exports "$out/ViceHook.dll" | grep -c Name:) exports, needs$(llvm-readobj --coff-imports "$out/ViceHook.dll" | awk '/^  Name:/{printf " %s",$2}')"
rm -r "$tmp"
