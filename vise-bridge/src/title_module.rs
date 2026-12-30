//! The title in the list of loaded modules, for libraries made for a layer that loads it as one (VODKA and its
//! relatives). WingVIn maps the title itself, so Windows does not list it and such a library waits for it for ever. Only
//! the import table of that one library is changed: nothing else sees another list.

use std::ffi::{CStr, c_char, c_void};

type Module = *mut c_void;

/// Where the title is: it is built for this address, and WingVIn puts it there.
const TITLE_BASE: usize = 0x1_4000_0000;
/// The title is far larger than any library: 176 MB.
const TITLE_MIN_SIZE: u32 = 64 << 20;
/// What VODKA calls it, which libraries look for.
const TITLE_NAME: &str = "larp-image-b99f876b74d4a77f.dll";

#[repr(C)]
struct Region {
    base: usize,
    allocation_base: usize,
    allocation_protect: u32,
    partition: u32,
    size: usize,
    state: u32,
    protect: u32,
    kind: u32,
    padding: u32,
}

#[repr(C)]
struct ModuleInfo {
    base: Module,
    size: u32,
    entry: *mut c_void,
}

#[link(name = "kernel32")]
unsafe extern "system" {
    fn VirtualQuery(address: *const c_void, out: *mut Region, size: usize) -> usize;
    fn VirtualProtect(address: *mut c_void, size: usize, protect: u32, old: *mut u32) -> i32;
    fn GetModuleFileNameW(module: Module, out: *mut u16, size: u32) -> u32;
    fn K32EnumProcessModules(process: *mut c_void, out: *mut Module, size: u32, needed: *mut u32) -> i32;
    fn K32GetModuleBaseNameW(process: *mut c_void, module: Module, out: *mut u16, size: u32) -> u32;
    fn K32GetModuleInformation(process: *mut c_void, module: Module, out: *mut ModuleInfo, size: u32) -> i32;
}

/// Whether the first page at `address` can be read.
fn readable(address: usize) -> bool {
    const COMMITTED: u32 = 0x1000;
    /// Read-only, read-write, copy-on-write, and the same with execute.
    const READ: u32 = 0x02 | 0x04 | 0x08 | 0x20 | 0x40 | 0x80;
    const GUARD: u32 = 0x100;
    // SAFETY: plain data, for which zeros are valid.
    let mut region: Region = unsafe { std::mem::zeroed() };
    // SAFETY: the size is that of `region`; any address may be asked for.
    let found = unsafe { VirtualQuery(address as *const c_void, &mut region, size_of::<Region>()) } != 0;
    found && region.state == COMMITTED && region.protect & READ != 0 && region.protect & GUARD == 0
}

/// The offset of the PE header of the module at `base`.
///
/// # Safety
/// The first page at `base` must be readable.
unsafe fn pe_header(base: usize) -> Option<usize> {
    // SAFETY: inside the first page, as checked for the PE header.
    unsafe {
        if (base as *const u16).read_unaligned() != 0x5A4D {
            return None;
        }
        let at = ((base + 0x3C) as *const u32).read_unaligned() as usize;
        (at < 0xE00 && ((base + at) as *const u32).read_unaligned() == 0x4550).then_some(base + at)
    }
}

/// The size of the title and its entry point, once WingVIn mapped it.
fn title() -> Option<(u32, usize)> {
    if !readable(TITLE_BASE) {
        return None;
    }
    // SAFETY: the first page is readable, and both fields are in the header there.
    unsafe {
        let pe = pe_header(TITLE_BASE)?;
        let size = ((pe + 24 + 56) as *const u32).read_unaligned();
        let entry = ((pe + 24 + 16) as *const u32).read_unaligned() as usize;
        (size >= TITLE_MIN_SIZE).then_some((size, TITLE_BASE + entry))
    }
}

/// Puts the title after the modules in `list`, of which Windows filled in or counted `needed` bytes. Answers how many
/// bytes the whole list needs; the title is only written if it fits.
fn add_title(list: &mut [usize], needed: u32) -> u32 {
    if let Some(slot) = list.get_mut(needed as usize / size_of::<usize>()) {
        *slot = TITLE_BASE;
    }
    needed + size_of::<usize>() as u32
}

fn write_name(out: *mut u16, size: u32) -> u32 {
    let name: Vec<u16> = TITLE_NAME.encode_utf16().collect();
    if out.is_null() || size == 0 {
        return 0;
    }
    let count = name.len().min(size as usize - 1);
    // SAFETY: the caller of the Windows call passed `size` characters at `out`.
    unsafe {
        std::ptr::copy_nonoverlapping(name.as_ptr(), out, count);
        out.add(count).write(0);
    }
    count as u32
}

unsafe extern "system" fn enum_modules(process: *mut c_void, out: *mut Module, size: u32, needed: *mut u32) -> i32 {
    // SAFETY: the caller's own arguments.
    let ok = unsafe { K32EnumProcessModules(process, out, size, needed) };
    if ok != 0 && !needed.is_null() && title().is_some() {
        let mut none = [];
        let list = if out.is_null() {
            &mut none[..]
        } else {
            // SAFETY: the caller passed `size` bytes of modules at `out`, and Windows accepted them.
            unsafe { std::slice::from_raw_parts_mut(out.cast::<usize>(), size as usize / size_of::<usize>()) }
        };
        // SAFETY: Windows just wrote the same number there.
        unsafe { *needed = add_title(list, *needed) };
    }
    ok
}

unsafe extern "system" fn base_name(process: *mut c_void, module: Module, out: *mut u16, size: u32) -> u32 {
    if module as usize == TITLE_BASE && title().is_some() {
        return write_name(out, size);
    }
    // SAFETY: the caller's own arguments.
    unsafe { K32GetModuleBaseNameW(process, module, out, size) }
}

unsafe extern "system" fn file_name(module: Module, out: *mut u16, size: u32) -> u32 {
    if module as usize == TITLE_BASE && title().is_some() {
        return write_name(out, size);
    }
    // SAFETY: the caller's own arguments.
    unsafe { GetModuleFileNameW(module, out, size) }
}

unsafe extern "system" fn information(process: *mut c_void, module: Module, out: *mut ModuleInfo, size: u32) -> i32 {
    if module as usize == TITLE_BASE
        && !out.is_null()
        && size as usize >= size_of::<ModuleInfo>()
        && let Some((image, entry)) = title()
    {
        // SAFETY: the caller passed `size` bytes at `out`, enough for this.
        unsafe { out.write(ModuleInfo { base: module, size: image, entry: entry as *mut c_void }) };
        return 1;
    }
    // SAFETY: the caller's own arguments.
    unsafe { K32GetModuleInformation(process, module, out, size) }
}

/// The call that stands in for the Windows call `name`.
fn stand_in(name: &CStr) -> Option<usize> {
    let name = name.to_bytes();
    match name.strip_prefix(b"K32").unwrap_or(name) {
        b"EnumProcessModules" => Some(enum_modules as *const () as usize),
        b"GetModuleBaseNameW" => Some(base_name as *const () as usize),
        b"GetModuleFileNameW" => Some(file_name as *const () as usize),
        b"GetModuleInformation" => Some(information as *const () as usize),
        _ => None,
    }
}

/// Asks `other` for each call that the loaded module at `base` imports by name, and puts what it answers in its place.
/// Answers how many it changed.
///
/// # Safety
/// `base` must be a module Windows loaded, which stays loaded.
unsafe fn replace_imports(base: usize, mut other: impl FnMut(&CStr) -> Option<usize>) -> usize {
    const READ_WRITE: u32 = 0x04;
    let mut changed = 0;
    // SAFETY: Windows checked these tables when it loaded the module, and they lie inside it.
    unsafe {
        let Some(pe) = pe_header(base) else { return 0 };
        let imports = ((pe + 24 + 120) as *const u32).read_unaligned() as usize;
        if imports == 0 {
            return 0;
        }
        let mut library = base + imports;
        loop {
            let names = (library as *const u32).read_unaligned() as usize;
            let slots = ((library + 16) as *const u32).read_unaligned() as usize;
            if slots == 0 {
                return changed;
            }
            library += 20;
            if names == 0 {
                continue; // The names are gone once it is loaded.
            }
            for index in 0.. {
                let entry = ((base + names) as *const u64).add(index).read_unaligned();
                if entry == 0 {
                    break;
                }
                if entry >> 63 != 0 {
                    continue; // By number.
                }
                let name = CStr::from_ptr((base + entry as usize + 2) as *const c_char);
                let Some(address) = other(name) else { continue };
                let slot = ((base + slots) as *mut usize).add(index);
                let mut old = 0;
                if VirtualProtect(slot.cast(), size_of::<usize>(), READ_WRITE, &mut old) == 0 {
                    continue;
                }
                slot.write_volatile(address);
                VirtualProtect(slot.cast(), size_of::<usize>(), old, &mut old);
                changed += 1;
            }
        }
    }
}

/// Lets the library at `module` find the title among the loaded modules.
///
/// # Safety
/// `module` must be a module Windows loaded, which stays loaded.
pub(crate) unsafe fn show_title_to(module: Module) {
    // SAFETY: as the caller promises. The calls put in have the form of those they replace.
    unsafe { replace_imports(module as usize, stand_in) };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_title_comes_after_the_modules_and_only_if_it_fits() {
        let mut list = [1, 2, 0, 0];
        assert_eq!(add_title(&mut list, 16), 24);
        assert_eq!(list, [1, 2, TITLE_BASE, 0]);
        let mut full = [1, 2];
        assert_eq!(add_title(&mut full, 16), 24);
        assert_eq!(full, [1, 2]);
        assert_eq!(add_title(&mut [], 800), 808);
    }

    #[test]
    fn a_name_is_cut_to_the_room_there_is() {
        let mut out = [7u16; 5];
        assert_eq!(write_name(out.as_mut_ptr(), 5), 4);
        assert_eq!(out, [108, 97, 114, 112, 0]);
        assert_eq!(write_name(std::ptr::null_mut(), 5), 0);
    }

    #[test]
    fn finds_the_imports_of_a_loaded_module() {
        #[link(name = "kernel32")]
        unsafe extern "system" {
            fn GetModuleHandleW(name: *const u16) -> Module;
        }
        let mut seen = Vec::new();
        // SAFETY: the program itself, whose imports are only read here.
        let changed = unsafe {
            replace_imports(GetModuleHandleW(std::ptr::null()) as usize, |name| {
                seen.push(name.to_string_lossy().into_owned());
                None
            })
        };
        assert_eq!(changed, 0);
        assert!(seen.iter().any(|name| name == "VirtualQuery"), "{seen:?}");
    }

    #[test]
    fn no_title_without_the_game() {
        assert_eq!(title(), None);
    }
}
