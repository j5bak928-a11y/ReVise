//! What stands in for tests/fault_guard.rs and tests/fiber_scheduler_teb.rs on Windows.
#![cfg(windows)]
use std::ffi::{CStr, c_char, c_int};

unsafe extern "C" {
    fn vise_windows_guards_test(which: c_int) -> *const c_char;
}

fn run(which: c_int) {
    // SAFETY: the host takes these three numbers and returns null or a string literal.
    let failure = unsafe { vise_windows_guards_test(which) };
    if !failure.is_null() {
        // SAFETY: as above.
        panic!("{}", unsafe { CStr::from_ptr(failure) }.to_string_lossy());
    }
}

#[test]
fn faults_are_caught() {
    run(0);
}

#[test]
fn fibers_wait_and_keep_their_guards() {
    run(1);
}

#[test]
fn the_posix_layer() {
    run(2);
}

#[test]
fn near_memory_falls_back_across_pools() {
    run(3);
}

#[test]
fn d3d12_offscreen_bridge_reads_back_drawn_frame() {
    run(4);
}
