//! ScriptHook-VI compatibility bridge (shvi_bridge.cpp): lifecycle, world entity enumeration, and game hooks
//! (tests/shvi_bridge_tests.cpp).

use std::ffi::{CStr, CString, c_char};

unsafe extern "C" {
    fn vise_shvi_bridge_test(name: *const c_char) -> *const c_char;
}

fn run(case: &str) {
    let name = CString::new(case).unwrap();
    let failure = unsafe { vise_shvi_bridge_test(name.as_ptr()) };
    if !failure.is_null() {
        let why = unsafe { CStr::from_ptr(failure) }.to_string_lossy();
        panic!("{case}: {why}");
    }
}

#[test]
fn shvi_bridge_runs_lifecycle_world_pool_enumeration_and_hooks() {
    run("lifecycle_world_and_hooks");
}

#[test]
fn shvi_bridge_disarms_hooks_when_uninstall_is_refused() {
    run("hook_disarm_fallback");
}
