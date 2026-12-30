//! Windows libraries (`.dll`, `.asi`) of mods that need no VISE and have to be there before the game reads its first
//! file. Their own start-up code does the work, as under the simple loaders they were made for.

use std::path::{Path, PathBuf};

/// The libraries right inside `folder`, by name.
pub fn libraries(folder: &Path) -> Vec<PathBuf> {
    let is_library = |path: &PathBuf| {
        let extension = path.extension().map(|e| e.to_ascii_lowercase());
        path.is_file() && extension.is_some_and(|e| e == "dll" || e == "asi")
    };
    let mut files: Vec<_> =
        std::fs::read_dir(folder).into_iter().flatten().flatten().map(|entry| entry.path()).filter(is_library).collect();
    files.sort();
    files
}

/// The library in the `early` folder of a mod in `mods_dir` that has the name of `file`, with either ending: the same mod
/// twice would change the game twice.
pub fn also_in_mod(file: &Path, mods_dir: &Path) -> Option<PathBuf> {
    let stem = |path: &Path| path.file_stem().map(|s| s.to_string_lossy().to_lowercase());
    let mut mods: Vec<_> = std::fs::read_dir(mods_dir).into_iter().flatten().flatten().map(|entry| entry.path()).collect();
    mods.sort();
    mods.iter().flat_map(|dir| libraries(&dir.join("early"))).find(|other| stem(other) == stem(file))
}

/// A library that [`load`] loaded.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Loaded {
    /// It is a VISE plugin: nothing starts it here.
    pub vise_plugin: bool,
}

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn LoadLibraryExW(path: *const u16, file: *mut std::ffi::c_void, flags: u32) -> *mut std::ffi::c_void;
    fn GetProcAddress(module: *mut std::ffi::c_void, name: *const std::ffi::c_char) -> *mut std::ffi::c_void;
}

/// Loads `file`, a full path, for the life of the process.
#[cfg(windows)]
pub fn load(file: &Path) -> std::io::Result<Loaded> {
    use std::os::windows::ffi::OsStrExt;
    /// The folders of the library itself and of Windows, not the current one.
    const LIBRARY_FOLDER_AND_DEFAULT: u32 = 0x100 | 0x1000;
    let wide: Vec<u16> = file.as_os_str().encode_wide().chain([0]).collect();
    // SAFETY: a NUL-terminated path. The library's own start-up code runs, as it would under its own loader.
    let module = unsafe { LoadLibraryExW(wide.as_ptr(), std::ptr::null_mut(), LIBRARY_FOLDER_AND_DEFAULT) };
    if module.is_null() {
        return Err(std::io::Error::last_os_error());
    }
    // SAFETY: a loaded module, which nothing unloads. Libraries keep looking for the title, so this is in time.
    unsafe { crate::title_module::show_title_to(module) };
    // SAFETY: the same module, and a NUL-terminated name.
    Ok(Loaded { vise_plugin: !unsafe { GetProcAddress(module, c"vise_plugin_init".as_ptr()) }.is_null() })
}

#[cfg(not(windows))]
pub fn load(_: &Path) -> std::io::Result<Loaded> {
    Err(std::io::Error::new(std::io::ErrorKind::Unsupported, "a Windows library"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn folder(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("revise-early-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn takes_only_the_libraries_right_inside() {
        let dir = folder("list");
        for name in ["b.dll", "A.ASI", "mod.ini", "readme.dll.txt"] {
            fs::write(dir.join(name), "x").unwrap();
        }
        fs::create_dir_all(dir.join("data.dll")).unwrap();
        fs::write(dir.join("data.dll").join("inner.dll"), "x").unwrap();
        let names: Vec<_> = libraries(&dir).iter().map(|p| p.file_name().unwrap().to_owned()).collect();
        assert_eq!(names, ["A.ASI", "b.dll"]);
        assert!(libraries(&dir.join("none")).is_empty());
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn finds_the_same_library_in_an_installed_mod() {
        let mods = folder("same");
        fs::create_dir_all(mods.join("homestead").join("early")).unwrap();
        let other = mods.join("homestead").join("early").join("Homestead.asi");
        fs::write(&other, "x").unwrap();
        assert_eq!(also_in_mod(Path::new("homestead.dll"), &mods), Some(other));
        assert_eq!(also_in_mod(Path::new("carswap.dll"), &mods), None);
        fs::remove_dir_all(mods).unwrap();
    }

    #[cfg(windows)]
    #[test]
    fn a_broken_library_is_an_error() {
        let dir = folder("broken");
        let file = dir.join("broken.dll");
        fs::write(&file, "not a library").unwrap();
        assert!(load(&file).is_err());
        assert!(load(&dir.join("missing.dll")).is_err());
        fs::remove_dir_all(dir).unwrap();
    }
}
