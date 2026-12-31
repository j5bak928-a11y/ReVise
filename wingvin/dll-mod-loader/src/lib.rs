//! Generic WingVIn mod shim: load native Windows DLL mods through ReVISE's shared
//! `vise-bridge` early-loader and title-module view (with all its unit tests and fixes).
//!
//! To specify exact load order, put a `dll_loader.txt` in the package folder (one file name
//! per line, `#` starts a comment). Entries are loaded in exact written order. Without it,
//! every `.dll`/`.asi` right inside the package folder except this shim is loaded by name.
//!
//! Honors `[early] program = "<exe>"` (or `off`) from the mod's own `mod.toml`, falling back
//! to `mods/.pengvin/data/vise/vise.ini`.

use std::ffi::c_void;
use std::path::{Path, PathBuf};

use pengvin_mod::{HostApi, LogLevel};
use vise_bridge::early;

type EntryFn = unsafe extern "C" fn(*const HostApi, *mut c_void) -> bool;

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetModuleHandleExW(flags: u32, name: *const u16, module: *mut *mut c_void) -> i32;
    fn GetModuleFileNameW(module: *mut c_void, name: *mut u16, size: u32) -> u32;
    fn GetProcAddress(module: *mut c_void, name: *const i8) -> *mut c_void;
}

struct Log {
    host: *const HostApi,
}

impl Log {
    unsafe fn line(&self, level: LogLevel, text: &str) {
        let Some(host) = (unsafe { self.host.as_ref() }) else { return };
        unsafe { (host.log)(host.ctx, level as u8, pengvin_mod::Utf8::new(text)) };
    }

    unsafe fn info(&self, text: &str) {
        unsafe { self.line(LogLevel::Info, text) };
    }

    unsafe fn warn(&self, text: &str) {
        unsafe { self.line(LogLevel::Warn, text) };
    }

    unsafe fn error(&self, text: &str) {
        unsafe { self.line(LogLevel::Error, text) };
    }
}

/// This shim's folder and file name, from the loaded module itself.
#[cfg(windows)]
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

#[cfg(not(windows))]
fn own_location() -> Option<(PathBuf, String)> {
    None
}

/// Resolves target libraries in exact `dll_loader.txt` order, or sorted by name if absent.
fn targets(dir: &Path, own_name: &str) -> Vec<PathBuf> {
    if let Ok(text) = std::fs::read_to_string(dir.join("dll_loader.txt")) {
        let listed = early::dll_loader_entries(&text);
        if !listed.is_empty() {
            return listed
                .into_iter()
                .filter(|name| !name.eq_ignore_ascii_case(own_name))
                .map(|name| dir.join(name))
                .filter(|path| path.is_file())
                .collect();
        }
    }
    early::libraries(dir)
        .into_iter()
        .filter(|path| {
            !path
                .file_name()
                .and_then(|name| name.to_str())
                .is_some_and(|name| name.eq_ignore_ascii_case(own_name))
        })
        .collect()
}

/// Applies `[early] program` from `mod.toml` first, falling back to ReVISE's `vise.ini`.
fn apply_program_override(dir: &Path, log: &Log) {
    let mod_toml = std::fs::read_to_string(dir.join("mod.toml")).unwrap_or_default();
    let vise_ini = dir
        .parent()
        .map(|mods| mods.join(".pengvin/data/vise/vise.ini"))
        .and_then(|path| std::fs::read_to_string(path).ok())
        .unwrap_or_default();

    let (source, raw) = match early::ini_value(&mod_toml, "early", "program").filter(|s| !s.is_empty()) {
        Some(val) => ("mod.toml", val),
        None => match early::ini_value(&vise_ini, "early", "program").filter(|s| !s.is_empty()) {
            Some(val) => ("vise.ini", val),
            None => return,
        },
    };
    let name = raw.trim_matches('"').trim();
    if name.is_empty() {
        return;
    }
    let own = name.eq_ignore_ascii_case("off");
    if early::set_program((!own).then_some(name)) {
        let shown = if own { "its own name" } else { name };
        unsafe { log.info(&format!("dll_mod_loader: mods see the program as {shown} ({source})")) };
    } else {
        unsafe { log.warn(&format!("dll_mod_loader: \"{name}\" in {source} is not a valid file name")) };
    }
}

#[cfg(windows)]
fn load_one(file: &Path, host: *const HostApi, callbacks: *mut c_void, log: &Log) -> bool {
    let name = file.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let module = match early::load_module(file) {
        Ok(m) => m,
        Err(err) => {
            unsafe { log.error(&format!("dll_mod_loader: failed to load {name}: {err}")) };
            return false;
        }
    };
    // SAFETY: loaded module, never unloaded, NUL-terminated symbol names.
    let vise_plugin = !unsafe { GetProcAddress(module, c"vise_plugin_init".as_ptr()) }.is_null();
    if vise_plugin {
        unsafe {
            log.warn(&format!(
                "dll_mod_loader: {name} exports vise_plugin_init; move it to user-plugins instead"
            ));
        }
    }
    let entry = unsafe { GetProcAddress(module, c"pengvin_mod_entry".as_ptr()) };
    if !entry.is_null() {
        let start: EntryFn = unsafe { std::mem::transmute(entry) };
        if !unsafe { start(host, callbacks) } {
            unsafe { log.error(&format!("dll_mod_loader: {name} refused initialization")) };
            return false;
        }
    }
    unsafe { log.info(&format!("dll_mod_loader: loaded {name}")) };
    true
}

#[cfg(not(windows))]
fn load_one(_: &Path, _: *const HostApi, _: *mut c_void, log: &Log) -> bool {
    unsafe { log.error("dll_mod_loader: only supported on Windows") };
    false
}

/// # Safety
/// Called by the WingVIn host with valid `host` and `callbacks` pointers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pengvin_mod_entry(host: *const HostApi, callbacks: *mut c_void) -> bool {
    let log = Log { host };
    let Some((dir, own_name)) = own_location() else {
        unsafe { log.error("dll_mod_loader: cannot find its own folder") };
        return false;
    };
    apply_program_override(&dir, &log);
    let files = targets(&dir, &own_name);
    if files.is_empty() {
        unsafe { log.error("dll_mod_loader: no DLL to load in the mod folder") };
        return false;
    }
    let mut ok = true;
    for file in &files {
        ok &= load_one(file, host, callbacks, &log);
    }
    ok
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn targets_respects_dll_loader_order() {
        let dir = std::env::temp_dir().join(format!("revise-dll-loader-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        for name in ["alpha.dll", "beta.dll", "dll_mod_loader.dll"] {
            fs::write(dir.join(name), "x").unwrap();
        }
        fs::write(dir.join("dll_loader.txt"), "beta.dll\nalpha.dll\nmissing.dll\n").unwrap();
        let names: Vec<_> = targets(&dir, "dll_mod_loader.dll")
            .into_iter()
            .map(|p| p.file_name().unwrap().to_string_lossy().into_owned())
            .collect();
        assert_eq!(names, ["beta.dll", "alpha.dll"]);
        fs::remove_dir_all(&dir).unwrap();
    }
}
