//! Generic WingVIn mod shim: load any Windows DLL mod as a normal WingVIn mod.
//!
//! Put this DLL in the mod's package folder as its `mod.toml` library, together with the
//! original DLL (and its files). On start the shim loads the other `.dll`/`.asi` files in the
//! same folder, with the title visible as a module and the program shown as `larp.exe`, as
//! ReVISE does for early Windows libraries (`vise-bridge/src/early.rs`, `title_module.rs`).
//!
//! To choose the DLLs by hand, put a `dll_loader.txt` in the package folder: one file name per
//! line, `#` starts a comment. Without it, every `.dll`/`.asi` in the folder except this shim
//! is loaded, in name order.

mod title_view;

use std::ffi::c_void;
use std::path::{Path, PathBuf};

use title_view::load_with_view;

/// `HostApi` prefix: only what the shim reads to write to the mod's log.
#[repr(C)]
#[derive(Clone, Copy)]
struct Utf8 {
    data: *const u8,
    len: usize,
}

#[repr(C)]
pub struct HostApiPrefix {
    abi_version: u32,
    size: u32,
    title_base: usize,
    title_image_size: u32,
    title_timestamp: u32,
    mod_id: Utf8,
    data_dir: Utf8,
    ctx: usize,
    log: Option<unsafe extern "C" fn(usize, u8, Utf8)>,
}

type EntryFn = unsafe extern "C" fn(*const HostApiPrefix, *mut c_void) -> bool;

#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetModuleHandleExW(flags: u32, name: *const u16, module: *mut *mut c_void) -> i32;
    fn GetModuleFileNameW(module: *mut c_void, name: *mut u16, size: u32) -> u32;
    fn LoadLibraryExW(name: *const u16, file: *mut c_void, flags: u32) -> *mut c_void;
    fn GetProcAddress(module: *mut c_void, name: *const i8) -> *mut c_void;
    fn GetLastError() -> u32;
}

/// The folders of the library itself and of Windows, not the current one.
const LIBRARY_FOLDER_AND_DEFAULT: u32 = 0x100 | 0x1000;
const ENTRY: &[u8] = b"pengvin_mod_entry\0";

struct Log {
    host: *const HostApiPrefix,
}

impl Log {
    unsafe fn line(&self, level: u8, text: &str) {
        let host = unsafe { self.host.as_ref() };
        let Some(host) = host else { return };
        let Some(log) = host.log else { return };
        let view = Utf8 { data: text.as_ptr(), len: text.len() };
        unsafe { log(host.ctx, level, view) };
    }

    unsafe fn info(&self, text: &str) {
        unsafe { self.line(2, text) };
    }

    unsafe fn error(&self, text: &str) {
        unsafe { self.line(0, text) };
    }
}

/// This shim's folder and file name, from the loaded module itself.
fn own_location() -> Option<(PathBuf, String)> {
    unsafe {
        let mut module: *mut c_void = std::ptr::null_mut();
        if GetModuleHandleExW(0x6, pengvin_mod_entry as *const c_void as *const u16, &mut module) == 0 {
            return None;
        }
        let mut buf = [0u16; 1024];
        let n = GetModuleFileNameW(module, buf.as_mut_ptr(), buf.len() as u32) as usize;
        if n == 0 || n >= buf.len() {
            return None;
        }
        let path = PathBuf::from(String::from_utf16_lossy(&buf[..n]));
        let name = path.file_name()?.to_string_lossy().into_owned();
        Some((path.parent()?.to_owned(), name))
    }
}

fn has_library_extension(path: &Path) -> bool {
    path.extension()
        .and_then(|ext| ext.to_str())
        .is_some_and(|ext| ext.eq_ignore_ascii_case("dll") || ext.eq_ignore_ascii_case("asi"))
}

/// Names listed in `dll_loader.txt`, if that file has any.
fn listed(dir: &Path) -> Option<Vec<String>> {
    let text = std::fs::read_to_string(dir.join("dll_loader.txt")).ok()?;
    let names: Vec<String> = text
        .trim_start_matches('\u{feff}')
        .lines()
        .map(|line| line.split('#').next().unwrap_or("").trim().to_owned())
        .filter(|name| !name.is_empty())
        .collect();
    (!names.is_empty()).then_some(names)
}

/// The DLLs to load, by full path, in load order.
fn targets(dir: &Path, own_name: &str) -> Vec<PathBuf> {
    if let Some(names) = listed(dir) {
        return names
            .into_iter()
            .map(|name| dir.join(name))
            .filter(|path| path.is_file())
            .collect();
    }
    let mut files: Vec<PathBuf> = std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .map(|entry| entry.path())
        .filter(|path| {
            path.is_file()
                && has_library_extension(path)
                && !path
                    .file_name()
                    .and_then(|name| name.to_str())
                    .is_some_and(|name| name.eq_ignore_ascii_case(own_name))
        })
        .collect();
    files.sort_by_key(|path| path.file_name().map(|name| name.to_string_lossy().to_lowercase()));
    files
}

/// A DLL that is loaded for the life of the process.
fn load_one(file: &Path, host: *const HostApiPrefix, callbacks: *mut c_void, log: &Log) -> bool {
    let path: Vec<u16> = file.as_os_str().to_string_lossy().encode_utf16().chain([0]).collect();
    let name = file.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let module = load_with_view(file, || unsafe {
        LoadLibraryExW(path.as_ptr(), std::ptr::null_mut(), LIBRARY_FOLDER_AND_DEFAULT)
    });
    if module.is_null() {
        let code = unsafe { GetLastError() };
        unsafe { log.error(&format!("dll_mod_loader: failed to load {name} (error {code})")) };
        return false;
    }
    let entry = unsafe { GetProcAddress(module, ENTRY.as_ptr().cast()) };
    if !entry.is_null() {
        // A PengVIn native mod: pass the host's own entry call on to it.
        let start: EntryFn = unsafe { std::mem::transmute(entry) };
        if !unsafe { start(host, callbacks) } {
            unsafe { log.error(&format!("dll_mod_loader: {name} refused initialization")) };
            return false;
        }
    }
    unsafe { log.info(&format!("dll_mod_loader: loaded {name}")) };
    true
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn pengvin_mod_entry(host: *const HostApiPrefix, callbacks: *mut c_void) -> bool {
    let log = Log { host };
    let Some((dir, own_name)) = own_location() else {
        unsafe { log.error("dll_mod_loader: cannot find its own folder") };
        return false;
    };
    let files = targets(&dir, &own_name);
    if files.is_empty() {
        unsafe { log.error("dll_mod_loader: no DLL to load in the mod folder") };
        return false;
    }
    let mut ok = true;
    for file in &files {
        // Load every target even if one fails, so a partial failure is reported clearly.
        ok &= load_one(file, host, callbacks, &log);
    }
    ok
}
