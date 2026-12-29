# wingvin/test.sh <cargo test arguments>: a mod's tests on Windows. Linux drops the parts of an archive a test does not
# use before it looks for what they call; lld looks first, so what stays missing is allowed here, and only here.
. "$(dirname "$0")/env.sh"
export CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_RUSTFLAGS="$CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_RUSTFLAGS -C link-arg=-Wl,-Xlink=-force:unresolved"
exec cargo test "$@"
