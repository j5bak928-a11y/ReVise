//! One library for every mod that is only files: it hands the folders beside it to WingVIn's VISE, laid out as in
//! VISE's own folder on Windows:
//! - `plugins/`: the mod's original Windows plugins (`.asi`), loaded in place;
//! - `early/`: Windows libraries that need no VISE and have to be there before the game reads its first file, loaded at
//!   once (Car Swap answers the game's file reads, Homestead makes the game's pools larger);
//! - `scripts/`: Luau scripts and what they read;
//! - `mods/`: `mods/stream` models, `mods/textures` textures and `mods/<mount>/` files.

use pengvin_mod::{Host, LogLevel, NativeMod, declare_mod};
use vise_bridge::{ViseClient, ViseRegistration, resolve_subdir};

struct ViseFiles {
    client: ViseClient,
}

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn LoadLibraryExW(path: *const u16, file: *mut std::ffi::c_void, flags: u32) -> *mut std::ffi::c_void;
}

/// Loads every library of `folder`, by name, for the life of the process. Answers how many there are.
#[cfg(windows)]
fn load_early(host: Host, folder: &std::path::Path) -> usize {
    use std::os::windows::ffi::OsStrExt;
    /// The folders of the library itself and of Windows, not the current one.
    const LIBRARY_FOLDER_AND_DEFAULT: u32 = 0x100 | 0x1000;
    let is_library = |path: &std::path::PathBuf| {
        let extension = path.extension().map(|e| e.to_ascii_lowercase());
        path.is_file() && extension.is_some_and(|e| e == "dll" || e == "asi")
    };
    let mut files: Vec<_> = std::fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .map(|entry| entry.path())
        .filter(is_library)
        .collect();
    files.sort();
    for file in &files {
        let wide: Vec<u16> = file.as_os_str().encode_wide().chain([0]).collect();
        // SAFETY: a NUL-terminated path. The library's own start-up code runs, as it would under its own loader.
        let module = unsafe { LoadLibraryExW(wide.as_ptr(), std::ptr::null_mut(), LIBRARY_FOLDER_AND_DEFAULT) };
        let error = std::io::Error::last_os_error();
        if module.is_null() {
            host.log(LogLevel::Error, &format!("{} did not load: {error}", file.display()));
        } else {
            host.log(LogLevel::Info, &format!("{} loaded before the game starts", file.display()));
        }
    }
    files.len()
}

#[cfg(not(windows))]
fn load_early(_: Host, _: &std::path::Path) -> usize {
    0
}

impl NativeMod for ViseFiles {
    fn init(host: Host) -> Result<Self, String> {
        let early = resolve_subdir(host, "early").map_or(0, |folder| load_early(host, std::path::Path::new(&folder)));
        let reg = ViseRegistration {
            name: host.mod_id().to_owned(),
            mod_dir: host.mod_dir().to_owned(),
            scripts_dir: resolve_subdir(host, "scripts"),
            vfs_dir: resolve_subdir(host, "mods"),
            natives_dir: resolve_subdir(host, "plugins"),
            ..Default::default()
        };
        if early == 0 && reg.scripts_dir.is_none() && reg.vfs_dir.is_none() && reg.natives_dir.is_none() {
            return Err("no plugins, early, scripts or mods folder beside this library".into());
        }
        host.log(
            LogLevel::Info,
            &format!("for VISE: plugins={:?} scripts={:?} mods={:?}", reg.natives_dir, reg.scripts_dir, reg.vfs_dir),
        );
        Ok(Self { client: ViseClient::new(host, reg) })
    }

    fn register(&self, _host: Host) -> Result<(), String> {
        self.client.attach();
        Ok(())
    }

    fn shutdown(&self) {
        self.client.detach();
    }
}

declare_mod!(ViseFiles);
