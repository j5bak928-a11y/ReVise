# source it: the tools a WingVIn build uses. Needs rustup and "winget install MartinStorsjo.LLVM-MinGW.UCRT".
_llvm=$(ls -d "$LOCALAPPDATA"/Microsoft/WinGet/Packages/MartinStorsjo.LLVM-MinGW.UCRT*/llvm-mingw-*/bin | head -1)
export PATH="$(cygpath -u "$_llvm"):$HOME/.cargo/bin:$PATH"
export CARGO_BUILD_TARGET=x86_64-pc-windows-gnullvm RUSTUP_TOOLCHAIN=1.100.1-x86_64-pc-windows-msvc
export CC_x86_64_pc_windows_gnullvm=x86_64-w64-mingw32-clang CXX_x86_64_pc_windows_gnullvm=x86_64-w64-mingw32-clang++ AR_x86_64_pc_windows_gnullvm=llvm-ar
export CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_LINKER=x86_64-w64-mingw32-clang++
export CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_RUSTFLAGS="-C target-feature=+crt-static"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$(cygpath -m "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)")/target}"
# No folder of the builder's PC in the finished files, whose user name would be in it. A path with a space is left out:
# these variables are split at spaces.
_root=$(cygpath -m "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"); _cargo=$(cygpath -m "${CARGO_HOME:-$HOME/.cargo}")
for _map in "$_cargo/registry/src=/cargo" "$_root=/revise"; do
    case $_map in *" "*) continue ;; esac
    CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_RUSTFLAGS+=" --remap-path-prefix=$_map --remap-path-prefix=${_map//\//\\}"
    CFLAGS_x86_64_pc_windows_gnullvm+=" -ffile-prefix-map=$_map -ffile-prefix-map=${_map//\//\\}"
    CXXFLAGS_x86_64_pc_windows_gnullvm+=" -ffile-prefix-map=$_map -ffile-prefix-map=${_map//\//\\}"
done
export CFLAGS_x86_64_pc_windows_gnullvm CXXFLAGS_x86_64_pc_windows_gnullvm
