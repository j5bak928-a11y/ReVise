# source it: the tools a WingVIn build uses. Needs rustup and "winget install MartinStorsjo.LLVM-MinGW.UCRT".
_llvm=$(ls -d "$LOCALAPPDATA"/Microsoft/WinGet/Packages/MartinStorsjo.LLVM-MinGW.UCRT*/llvm-mingw-*/bin | head -1)
export PATH="$(cygpath -u "$_llvm"):$HOME/.cargo/bin:$PATH"
export CARGO_BUILD_TARGET=x86_64-pc-windows-gnullvm RUSTUP_TOOLCHAIN=1.100.1-x86_64-pc-windows-msvc
export CC_x86_64_pc_windows_gnullvm=x86_64-w64-mingw32-clang CXX_x86_64_pc_windows_gnullvm=x86_64-w64-mingw32-clang++ AR_x86_64_pc_windows_gnullvm=llvm-ar
export CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_LINKER=x86_64-w64-mingw32-clang++
export CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_RUSTFLAGS="-C target-feature=+crt-static"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$(cygpath -m "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)")/target}"
