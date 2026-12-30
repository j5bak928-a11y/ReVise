//! Custom script fonts (port/script_fonts.hpp and port/script_assets.hpp) against a fake PengVIn overlay surface
//! (tests/script_fonts_tests.cpp).

use std::ffi::{CStr, CString, c_char};
use std::fs;
use std::path::PathBuf;

unsafe extern "C" {
    fn vise_script_fonts_test(
        name: *const c_char,
        font_path: *const c_char,
        temp_dir: *const c_char,
    ) -> *const c_char;
}

fn font_file() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("menu/fonts/LiberationSans-Regular.ttf")
}

fn run(case: &str, temp_dir: &str) {
    let name = CString::new(case).unwrap();
    let font = CString::new(font_file().to_string_lossy().as_ref()).unwrap();
    let dir = CString::new(temp_dir).unwrap();
    let failure = unsafe { vise_script_fonts_test(name.as_ptr(), font.as_ptr(), dir.as_ptr()) };
    if !failure.is_null() {
        let why = unsafe { CStr::from_ptr(failure) }.to_string_lossy();
        panic!("{case}: {why}");
    }
}

#[test]
fn load_font_validates_and_deduplicates_handles() {
    run("load_and_dedup", "");
}

#[test]
fn custom_font_builds_atlas_with_extended_glyphs_and_draws_mesh() {
    run("rebuild_measure_draw", "");
}

#[test]
fn resolve_script_asset_finds_script_and_package_fonts_and_blocks_escape() {
    let dir = std::env::temp_dir().join(format!(
        "revise-script-fonts-test-{}",
        std::process::id()
    ));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let res = std::panic::catch_unwind(|| run("asset_resolution", dir.to_string_lossy().as_ref()));
    let _ = fs::remove_dir_all(&dir);
    if let Err(e) = res {
        std::panic::resume_unwind(e);
    }
}
