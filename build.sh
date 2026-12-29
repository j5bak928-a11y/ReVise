#!/usr/bin/env bash
# build.sh [cargo options]: builds ReVISE for WingVIn, from Git Bash, and puts the mod folder in dist/vise.
set -e
cd "$(dirname "$0")"; . wingvin/env.sh
cargo build --release --locked -p vise "$@"
mkdir -p dist
python -I wingvin/tools/package.py dist "vise=$CARGO_TARGET_DIR/$CARGO_BUILD_TARGET/release/vise.dll"
cp LICENSE dist/vise/LICENSE-GPL-3.0.txt
bash wingvin/tools/companions.sh "$(cygpath -m "$PWD/dist/vise")"
