#!/usr/bin/env bash
# build.sh [cargo options]: builds ReVISE for WingVIn, from Git Bash, and puts the mod folder in dist/vise.
set -e
cd "$(dirname "$0")"; . wingvin/env.sh
cargo build --release --locked -p vise "$@"
cargo build --release --locked --manifest-path wingvin/dll-mod-loader/Cargo.toml
mkdir -p dist
python -I wingvin/tools/package.py dist "vise=$CARGO_TARGET_DIR/$CARGO_BUILD_TARGET/release/vise.dll"
cp LICENSE dist/vise/LICENSE-GPL-3.0.txt
# The libraries built into vise.dll.
cp vise/third_party/imgui/LICENSE.txt dist/vise/LICENSE-imgui-MIT.txt
cp vise/third_party/luau/LICENSE.txt dist/vise/LICENSE-Luau-MIT.txt
cp vise/third_party/luau/lua_LICENSE.txt dist/vise/LICENSE-Lua-MIT.txt
cp vise/third_party/s21carloader/LICENSE.txt dist/vise/LICENSE-s21carloader-MIT.txt
cp vise/third_party/vicerpf-core/LICENSE.txt dist/vise/LICENSE-vicerpf-core-MIT.txt
bash wingvin/tools/companions.sh "$(cygpath -m "$PWD/dist/vise")"
# What a player starts to put it in WingVIn, add mods, update, and make bug reports. A release ZIP holds ReVISE.exe and the folder vise.
cp wingvin/installer/{install,update,add-mod,add-mod-window,bug-report,wingvin}.ps1 dist/vise/
cp "$CARGO_TARGET_DIR/$CARGO_BUILD_TARGET/release/dll_mod_loader.dll" dist/vise/
rm -f dist/*.bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$PWD/wingvin/app/build-app.ps1")" -Out "$(cygpath -w "$PWD/dist/ReVISE.exe")"
