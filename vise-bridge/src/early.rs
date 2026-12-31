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

/// The `.dll` files another mod's installer put into `folder`, VISE's own `windows` folder, because it saw ViceHook.dll
/// there. LARP loads such a file before the game starts. Left out: VISE's own files, a file that names one of them (it
/// needs VISE running), and one that is in the player's `early` folder too.
pub fn strangers(folder: &Path, early: &Path) -> Vec<PathBuf> {
    const OWN: [&str; 2] = ["vicehook.dll", "vise_core.dll"];
    let stem = |path: &Path| path.file_stem().map(|s| s.to_string_lossy().to_lowercase());
    let mut files = libraries(folder);
    files.retain(|file| {
        let name = file.file_name().unwrap_or_default().to_string_lossy().to_lowercase();
        name.ends_with(".dll")
            && !OWN.contains(&name.as_str())
            && !libraries(early).iter().any(|other| stem(other) == stem(file))
            && std::fs::read(file).is_ok_and(|mut bytes| {
                bytes.make_ascii_lowercase();
                !OWN.iter().any(|own| bytes.windows(own.len()).any(|part| part == own.as_bytes()))
            })
    });
    files
}

/// The value of `key` under `[section]` in the text of an ini file, or of a TOML file for a plain value. No section is the
/// part before the first one.
pub fn ini_value<'a>(text: &'a str, section: &str, key: &str) -> Option<&'a str> {
    let mut inside = section.is_empty();
    for line in text.trim_start_matches('\u{feff}').lines().map(str::trim) {
        if let Some(name) = line.strip_prefix('[').and_then(|rest| rest.split_once(']')) {
            inside = name.0.trim().eq_ignore_ascii_case(section);
        } else if inside
            && !line.starts_with([';', '#'])
            && let Some((name, value)) = line.split_once('=')
            && name.trim().trim_matches('"').eq_ignore_ascii_case(key)
        {
            return Some(value.split([';', '#']).next().unwrap_or("").trim());
        }
    }
    None
}

/// File names listed in `dll_loader.txt` (in exact written order), ignoring `#` comments,
/// blank lines, and entries that escape the mod folder (`..`, separators, or drive prefixes).
pub fn dll_loader_entries(text: &str) -> Vec<String> {
    text.trim_start_matches('\u{feff}')
        .lines()
        .map(|line| line.split('#').next().unwrap_or("").trim())
        .filter(|name| {
            !name.is_empty()
                && !name.contains('/')
                && !name.contains('\\')
                && !name.contains(':')
                && *name != "."
                && *name != ".."
                && !name.eq_ignore_ascii_case("dll_mod_loader.dll")
        })
        .map(str::to_owned)
        .collect()
}

/// The library in the `early` folder (or listed in `dll_loader.txt`) of a mod in `mods_dir`
/// that has the name of `file`, with either ending: the same mod twice would change the game
/// twice. A mod that is turned off loads nothing, so it does not count.
pub fn also_in_mod(file: &Path, mods_dir: &Path) -> Option<PathBuf> {
    let stem = |path: &Path| path.file_stem().map(|s| s.to_string_lossy().to_lowercase());
    let target = stem(file);
    let mut mods: Vec<_> = std::fs::read_dir(mods_dir).into_iter().flatten().flatten().map(|entry| entry.path()).collect();
    mods.sort();
    let state = std::fs::read_to_string(mods_dir.join(".pengvin/state.toml")).unwrap_or_default();
    mods.retain(|dir| {
        let name = dir.file_name().unwrap_or_default().to_string_lossy();
        let own = std::fs::read_to_string(dir.join("mod.toml")).unwrap_or_default();
        ini_value(&state, "enabled", &name).or_else(|| ini_value(&own, "", "enabled")) != Some("false")
    });
    for dir in &mods {
        if let Some(hit) = libraries(&dir.join("early")).into_iter().find(|other| stem(other) == target) {
            return Some(hit);
        }
        if let Ok(text) = std::fs::read_to_string(dir.join("dll_loader.txt")) {
            for entry in dll_loader_entries(&text) {
                let candidate = dir.join(&entry);
                if candidate.is_file() && stem(&candidate) == target {
                    return Some(candidate);
                }
            }
        }
    }
    None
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

/// The name the program has for the libraries, unless [`set_program`] says otherwise. Some start only in a program they
/// know, and this is the one LARP and most of its forks have.
pub const PROGRAM: &str = "larp.exe";

/// Sets the file name the program has for the libraries [`load`] loads from now on and for those it loaded; `None` is its
/// own name. Answers whether `name` can be used.
pub fn set_program(name: Option<&str>) -> bool {
    #[cfg(windows)]
    return crate::title_module::set_program(name);
    #[cfg(not(windows))]
    return name.is_none();
}

/// Loads `file`, a full path, for the life of the process, returning the module handle.
#[cfg(windows)]
pub fn load_module(file: &Path) -> std::io::Result<*mut std::ffi::c_void> {
    use std::os::windows::ffi::OsStrExt;
    /// The folders of the library itself and of Windows, not the current one.
    const LIBRARY_FOLDER_AND_DEFAULT: u32 = 0x100 | 0x1000;
    let wide: Vec<u16> = file.as_os_str().encode_wide().chain([0]).collect();
    // SAFETY: a NUL-terminated path. The library's own start-up code runs, as it would under its own loader.
    let module = crate::title_module::load_with_view(file, || unsafe {
        LoadLibraryExW(wide.as_ptr(), std::ptr::null_mut(), LIBRARY_FOLDER_AND_DEFAULT)
    });
    if module.is_null() {
        return Err(std::io::Error::last_os_error());
    }
    Ok(module)
}

#[cfg(not(windows))]
pub fn load_module(_: &Path) -> std::io::Result<*mut std::ffi::c_void> {
    Err(std::io::Error::new(std::io::ErrorKind::Unsupported, "a Windows library"))
}

/// Loads `file`, a full path, for the life of the process.
#[cfg(windows)]
pub fn load(file: &Path) -> std::io::Result<Loaded> {
    let module = load_module(file)?;
    // SAFETY: a loaded module, which nothing unloads, and a NUL-terminated name.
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
    fn finds_what_an_installer_put_beside_vicehook() {
        let dir = folder("strangers");
        let early = dir.join("early");
        fs::create_dir_all(&early).unwrap();
        for (name, text) in [
            ("ViceHook.dll", "x"),
            ("vise_core.dll", "x"),
            ("vise-menu.asi", "x"),
            ("Archives.dll", "x"),
            ("Archives.ini", "x"),
            ("Needs.dll", "..VICEHOOK.dll.."),
            ("Twice.dll", "x"),
            ("early/twice.asi", "x"),
        ] {
            fs::write(dir.join(name), text).unwrap();
        }
        assert_eq!(strangers(&dir, &early), [dir.join("Archives.dll")]);
        assert!(strangers(&dir.join("none"), &early).is_empty());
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
        std::fs::create_dir_all(mods.join(".pengvin")).unwrap();
        for (state, found) in [("[enabled]\nhomestead = true\n", true), ("[enabled]\nhomestead = false\n", false)] {
            std::fs::write(mods.join(".pengvin/state.toml"), state).unwrap();
            assert_eq!(also_in_mod(Path::new("homestead.dll"), &mods).is_some(), found, "{state}");
        }
        // Never turned on or off: what the mod itself says.
        std::fs::write(mods.join(".pengvin/state.toml"), "[enabled]\nother = true\n").unwrap();
        std::fs::write(mods.join("homestead/mod.toml"), "name = \"Homestead\"\nenabled = false\n").unwrap();
        assert_eq!(also_in_mod(Path::new("homestead.dll"), &mods), None);
        fs::remove_dir_all(mods).unwrap();
    }

    #[test]
    fn dll_loader_entries_preserves_order_and_filters_unsafe_names() {
        let text = "\u{feff}# header\nzeta.dll # first\n\nalpha.asi\n../escape.dll\nsub\\evil.dll\ndll_mod_loader.dll\nC:\\x.dll\n";
        assert_eq!(dll_loader_entries(text), ["zeta.dll", "alpha.asi"]);
    }

    #[test]
    fn also_in_mod_sees_dll_loader_packages_and_respects_enabled() {
        let mods = folder("dll-loader");
        let pkg = mods.join("wrapped");
        fs::create_dir_all(&pkg).unwrap();
        let lib = pkg.join("CustomMod.dll");
        fs::write(&lib, "x").unwrap();
        fs::write(pkg.join("dll_loader.txt"), "# order\nCustomMod.dll\n").unwrap();
        assert_eq!(also_in_mod(Path::new("custommod.asi"), &mods), Some(lib));
        fs::create_dir_all(mods.join(".pengvin")).unwrap();
        fs::write(mods.join(".pengvin/state.toml"), "[enabled]\nwrapped = false\n").unwrap();
        assert_eq!(also_in_mod(Path::new("custommod.dll"), &mods), None);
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
