//! What a library made for LARP or one of its forks (VODKA among them) sees of the program it runs in. There the title
//! is a loaded module and the program has a name the library may know. WingVIn maps the title itself, so Windows does not
//! list it and such a library waits for it for ever. Only the calls of that one library are changed, before its own
//! start-up code runs: nothing else sees another list or name.

use std::collections::HashSet;
use std::ffi::{CStr, c_char, c_void};
use std::os::windows::ffi::OsStrExt;
use std::path::Path;
use std::sync::{Mutex, MutexGuard, PoisonError};

type Module = *mut c_void;

/// Where the title is: it is built for this address, and WingVIn puts it there.
const TITLE_BASE: usize = 0x1_4000_0000;
/// The title is far larger than any library: 176 MB.
const TITLE_MIN_SIZE: u32 = 64 << 20;
/// What LARP and its forks call it, which libraries look for.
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

/// `MODULEENTRY32W` and `MODULEENTRY32`.
#[repr(C)]
#[derive(Clone, Copy)]
struct ModuleEntry<C> {
    size: u32,
    module_id: u32,
    process_id: u32,
    global_count: u32,
    process_count: u32,
    base: usize,
    base_size: u32,
    module: usize,
    name: [C; 256],
    path: [C; 260],
}

#[link(name = "ntdll")]
unsafe extern "system" {
    fn LdrRegisterDllNotification(flags: u32, call: Notify, context: *mut c_void, cookie: *mut *mut c_void) -> i32;
    fn LdrUnregisterDllNotification(cookie: *mut c_void) -> i32;
}

#[link(name = "kernel32")]
unsafe extern "system" {
    fn VirtualQuery(address: *const c_void, out: *mut Region, size: usize) -> usize;
    fn VirtualQueryEx(process: *mut c_void, address: *const c_void, out: *mut Region, size: usize) -> usize;
    fn VirtualProtect(address: *mut c_void, size: usize, protect: u32, old: *mut u32) -> i32;
    fn GetModuleFileNameW(module: Module, out: *mut u16, size: u32) -> u32;
    fn GetModuleFileNameA(module: Module, out: *mut u8, size: u32) -> u32;
    fn GetModuleHandleW(name: *const u16) -> Module;
    fn GetModuleHandleA(name: *const u8) -> Module;
    fn GetModuleHandleExW(flags: u32, name: *const u16, out: *mut Module) -> i32;
    fn GetModuleHandleExA(flags: u32, name: *const u8, out: *mut Module) -> i32;
    fn GetProcAddress(module: Module, name: *const c_char) -> *mut c_void;
    fn QueryFullProcessImageNameW(process: *mut c_void, flags: u32, out: *mut u16, size: *mut u32) -> i32;
    fn QueryFullProcessImageNameA(process: *mut c_void, flags: u32, out: *mut u8, size: *mut u32) -> i32;
    fn GetProcessId(process: *mut c_void) -> u32;
    fn GetCurrentProcess() -> *mut c_void;
    fn FlushInstructionCache(process: *mut c_void, address: *const c_void, size: usize) -> i32;
    fn SetLastError(code: u32);
    fn Module32FirstW(snapshot: *mut c_void, entry: *mut ModuleEntry<u16>) -> i32;
    fn Module32NextW(snapshot: *mut c_void, entry: *mut ModuleEntry<u16>) -> i32;
    fn Module32First(snapshot: *mut c_void, entry: *mut ModuleEntry<u8>) -> i32;
    fn Module32Next(snapshot: *mut c_void, entry: *mut ModuleEntry<u8>) -> i32;
    fn K32EnumProcessModulesEx(process: *mut c_void, out: *mut Module, size: u32, needed: *mut u32, filter: u32) -> i32;
    fn K32GetModuleBaseNameA(process: *mut c_void, module: Module, out: *mut u8, size: u32) -> u32;
    fn K32GetModuleFileNameExW(process: *mut c_void, module: Module, out: *mut u16, size: u32) -> u32;
    fn K32GetModuleFileNameExA(process: *mut c_void, module: Module, out: *mut u8, size: u32) -> u32;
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
/// bytes the whole list needs; the title is only written if it fits and is not already present.
fn add_title(list: &mut [usize], needed: u32) -> u32 {
    let count = (needed as usize / size_of::<usize>()).min(list.len());
    if list[..count].contains(&TITLE_BASE) {
        return needed;
    }
    if let Some(slot) = list.get_mut(needed as usize / size_of::<usize>()) {
        *slot = TITLE_BASE;
    }
    needed + size_of::<usize>() as u32
}

/// A character of the two forms of the Windows calls.
trait Char: Copy + Default {
    /// `text` in this form. The narrow one has `?` for what is not ASCII, as only file names of ours go through here.
    fn text(text: &str) -> Vec<Self>;
}

impl Char for u16 {
    fn text(text: &str) -> Vec<u16> {
        text.encode_utf16().collect()
    }
}

impl Char for u8 {
    fn text(text: &str) -> Vec<u8> {
        text.chars().map(|c| if c.is_ascii() { c as u8 } else { b'?' }).collect()
    }
}

const ERROR_NO_MORE_FILES: u32 = 18;
const ERROR_INSUFFICIENT_BUFFER: u32 = 122;

/// Writes `text` and a NUL to the `size` characters at `out`, cut if it does not fit. Answers as `GetModuleFileName`: the
/// characters without the NUL, or `size` if it was cut.
fn write_text<C: Char>(text: &[C], out: *mut C, size: u32) -> u32 {
    if out.is_null() || size == 0 {
        return 0;
    }
    let count = text.len().min(size as usize - 1);
    // SAFETY: the caller of the Windows call passed `size` characters at `out`.
    unsafe {
        std::ptr::copy_nonoverlapping(text.as_ptr(), out, count);
        out.add(count).write(C::default());
        SetLastError(if count < text.len() { ERROR_INSUFFICIENT_BUFFER } else { 0 });
    }
    if count < text.len() { size } else { count as u32 }
}

fn locked<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// The file name the program has for the libraries, if one was set; empty for its own.
static PROGRAM: Mutex<Option<String>> = Mutex::new(None);

fn program() -> String {
    locked(&PROGRAM).clone().unwrap_or_else(|| crate::early::PROGRAM.to_owned())
}

/// Whether `name` is a file name and nothing else.
fn plain_file_name(name: &str) -> bool {
    !name.trim().is_empty()
        && name.len() <= 200
        && name != "."
        && name != ".."
        && !name.chars().any(|c| c.is_control() || "\\/:<>\"|?*".contains(c))
}

/// Sets the name the program has for the libraries loaded here, such as `larp.exe`. `None` is its own name. Answers
/// whether `name` can be used; if not, nothing changes.
pub(crate) fn set_program(name: Option<&str>) -> bool {
    let name = name.map_or("", str::trim);
    if !name.is_empty() && !plain_file_name(name) {
        return false;
    }
    *locked(&PROGRAM) = Some(name.to_owned());
    true
}

/// `path` with the file name in it replaced by `name`.
fn with_file_name<C: Char + PartialEq>(path: &[C], name: &str) -> Vec<C> {
    let marks = C::text("\\/");
    let folder = path.iter().rposition(|c| marks.contains(c)).map_or(0, |at| at + 1);
    let mut out = path[..folder].to_vec();
    out.extend(C::text(name));
    out
}

/// What `ask` answers about the program, with the file name the libraries should see. `None` if that is its own name or
/// `ask` does not answer.
fn program_path<C: Char + PartialEq>(ask: impl FnOnce(*mut C, u32) -> u32) -> Option<Vec<C>> {
    let name = program();
    if name.is_empty() {
        return None;
    }
    let mut real = vec![C::default(); 32768];
    let count = ask(real.as_mut_ptr(), real.len() as u32) as usize;
    (count > 0 && count < real.len()).then(|| with_file_name(&real[..count], &name))
}

fn is_program(module: Module) -> bool {
    // SAFETY: no name asks for the program itself.
    module.is_null() || module == unsafe { GetModuleHandleW(std::ptr::null()) }
}

fn is_title(module: Module) -> bool {
    module as usize == TITLE_BASE && title().is_some()
}

fn this_process(process: *mut c_void) -> bool {
    // SAFETY: any handle may be asked about.
    unsafe { process == GetCurrentProcess() || GetProcessId(process) == std::process::id() }
}

/// Adds the title to the list Windows just wrote.
///
/// # Safety
/// The arguments must be those of a call to `EnumProcessModules` that worked.
unsafe fn list_title(process: *mut c_void, out: *mut Module, size: u32, needed: *mut u32) {
    if needed.is_null() || !this_process(process) || title().is_none() {
        return;
    }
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

unsafe extern "system" fn enum_modules(process: *mut c_void, out: *mut Module, size: u32, needed: *mut u32) -> i32 {
    // SAFETY: the caller's own arguments.
    unsafe {
        let ok = K32EnumProcessModules(process, out, size, needed);
        if ok != 0 {
            list_title(process, out, size, needed);
        }
        ok
    }
}

unsafe extern "system" fn enum_modules_ex(
    process: *mut c_void,
    out: *mut Module,
    size: u32,
    needed: *mut u32,
    filter: u32,
) -> i32 {
    // SAFETY: the caller's own arguments.
    unsafe {
        let ok = K32EnumProcessModulesEx(process, out, size, needed, filter);
        if ok != 0 {
            list_title(process, out, size, needed);
        }
        ok
    }
}

/// The calls that name a module, in both forms: of the title, of the program, and Windows' own answer for the rest.
macro_rules! name_calls {
    ($char:ty, $file:ident = $file_real:ident, $file_ex:ident = $file_ex_real:ident, $base:ident = $base_real:ident,
     $image:ident = $image_real:ident) => {
        unsafe extern "system" fn $file(module: Module, out: *mut $char, size: u32) -> u32 {
            if is_title(module) {
                return write_text(&<$char>::text(TITLE_NAME), out, size);
            }
            // SAFETY: the caller's own arguments, or room of ours.
            unsafe {
                if is_program(module)
                    && let Some(path) = program_path::<$char>(|to, room| $file_real(module, to, room))
                {
                    return write_text(&path, out, size);
                }
                $file_real(module, out, size)
            }
        }

        unsafe extern "system" fn $file_ex(process: *mut c_void, module: Module, out: *mut $char, size: u32) -> u32 {
            if this_process(process) && (is_title(module) || is_program(module)) {
                // SAFETY: the caller's own arguments.
                return unsafe { $file(module, out, size) };
            }
            // SAFETY: the caller's own arguments.
            unsafe { $file_ex_real(process, module, out, size) }
        }

        unsafe extern "system" fn $base(process: *mut c_void, module: Module, out: *mut $char, size: u32) -> u32 {
            if this_process(process) {
                if is_title(module) {
                    return write_text(&<$char>::text(TITLE_NAME), out, size);
                }
                let program = program();
                if is_program(module) && !program.is_empty() {
                    return write_text(&<$char>::text(&program), out, size);
                }
            }
            // SAFETY: the caller's own arguments.
            unsafe { $base_real(process, module, out, size) }
        }

        unsafe extern "system" fn $image(process: *mut c_void, flags: u32, out: *mut $char, size: *mut u32) -> i32 {
            // SAFETY: the caller's own arguments, or room of ours.
            unsafe {
                if this_process(process)
                    && !out.is_null()
                    && !size.is_null()
                    && let Some(path) = program_path::<$char>(|to, mut room| {
                        if $image_real(process, flags, to, &mut room) != 0 { room } else { 0 }
                    })
                {
                    if path.len() >= *size as usize {
                        SetLastError(ERROR_INSUFFICIENT_BUFFER);
                        return 0;
                    }
                    *size = write_text(&path, out, *size);
                    return 1;
                }
                $image_real(process, flags, out, size)
            }
        }
    };
}

name_calls!(u16, file_name_w = GetModuleFileNameW, file_name_ex_w = K32GetModuleFileNameExW,
    base_name_w = K32GetModuleBaseNameW, image_name_w = QueryFullProcessImageNameW);
name_calls!(u8, file_name_a = GetModuleFileNameA, file_name_ex_a = K32GetModuleFileNameExA,
    base_name_a = K32GetModuleBaseNameA, image_name_a = QueryFullProcessImageNameA);

unsafe extern "system" fn information(process: *mut c_void, module: Module, out: *mut ModuleInfo, size: u32) -> i32 {
    if module as usize == TITLE_BASE
        && this_process(process)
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

/// Whether the NUL-terminated `name` is the one the title has as a module, with or without its ending.
///
/// # Safety
/// `name` must be null or NUL-terminated.
unsafe fn names_title<C: Char + Into<u32>>(name: *const C) -> bool {
    if name.is_null() {
        return false;
    }
    let mut given = String::new();
    for at in 0..TITLE_NAME.len() + 1 {
        // SAFETY: no character before this one was the NUL.
        match unsafe { name.add(at).read_unaligned() }.into() {
            0 => break,
            c => given.push(char::from_u32(c).unwrap_or('?').to_ascii_lowercase()),
        }
    }
    given == TITLE_NAME || Some(given.as_str()) == TITLE_NAME.strip_suffix(".dll")
}

unsafe extern "system" fn handle_w(name: *const u16) -> Module {
    // SAFETY: the caller's own argument.
    unsafe { if names_title(name) && title().is_some() { TITLE_BASE as Module } else { GetModuleHandleW(name) } }
}

unsafe extern "system" fn handle_a(name: *const u8) -> Module {
    // SAFETY: the caller's own argument.
    unsafe { if names_title(name) && title().is_some() { TITLE_BASE as Module } else { GetModuleHandleA(name) } }
}

/// `name` is an address inside the module.
const FROM_ADDRESS: u32 = 4;
const MEM_FREE: u32 = 0x10000;
const MEM_IMAGE: u32 = 0x0100_0000;
/// Upper bound on how large a title image can be, so queries elsewhere skip checking the title header.
const TITLE_MAX_SIZE: usize = 1 << 30;

fn in_title(address: usize) -> bool {
    if !(TITLE_BASE..TITLE_BASE + TITLE_MAX_SIZE).contains(&address) {
        return false;
    }
    title().is_some_and(|(size, _)| (TITLE_BASE..TITLE_BASE + size as usize).contains(&address))
}

/// Shows a mapped region inside the title as a loaded image (`MEM_IMAGE`), as Windows reports for a DLL.
fn show_as_image(region: &mut Region, inside_title: bool) {
    if inside_title && region.state != MEM_FREE {
        region.kind = MEM_IMAGE;
        region.allocation_base = TITLE_BASE;
    }
}

unsafe extern "system" fn virtual_query(address: *const c_void, out: *mut Region, size: usize) -> usize {
    // SAFETY: the caller's own arguments.
    unsafe {
        let written = VirtualQuery(address, out, size);
        if written >= size_of::<Region>() && !out.is_null() {
            show_as_image(&mut *out, in_title(address as usize));
        }
        written
    }
}

unsafe extern "system" fn virtual_query_ex(
    process: *mut c_void,
    address: *const c_void,
    out: *mut Region,
    size: usize,
) -> usize {
    // SAFETY: the caller's own arguments.
    unsafe {
        let written = VirtualQueryEx(process, address, out, size);
        if written >= size_of::<Region>() && !out.is_null() && this_process(process) {
            show_as_image(&mut *out, in_title(address as usize));
        }
        written
    }
}

unsafe extern "system" fn handle_ex_w(flags: u32, name: *const u16, out: *mut Module) -> i32 {
    // SAFETY: the caller's own arguments; an address is not read as a name.
    unsafe {
        let ours = if flags & FROM_ADDRESS != 0 { in_title(name as usize) } else { names_title(name) && title().is_some() };
        if ours && !out.is_null() {
            *out = TITLE_BASE as Module;
            return 1;
        }
        GetModuleHandleExW(flags, name, out)
    }
}

unsafe extern "system" fn handle_ex_a(flags: u32, name: *const u8, out: *mut Module) -> i32 {
    // SAFETY: as above.
    unsafe {
        let ours = if flags & FROM_ADDRESS != 0 { in_title(name as usize) } else { names_title(name) && title().is_some() };
        if ours && !out.is_null() {
            *out = TITLE_BASE as Module;
            return 1;
        }
        GetModuleHandleExA(flags, name, out)
    }
}

/// The snapshots that already gave the title, which comes after Windows' last module.
static TITLE_GIVEN: Mutex<Option<HashSet<usize>>> = Mutex::new(None);

/// Writes the title over `entry`, which holds the module before it. Answers whether it did.
fn title_entry<C: Char>(entry: &mut ModuleEntry<C>) -> bool {
    let Some((size, _)) = title() else { return false };
    if entry.process_id != std::process::id() || (entry.size as usize) < size_of::<ModuleEntry<C>>() {
        return false;
    }
    entry.base = TITLE_BASE;
    entry.module = TITLE_BASE;
    entry.base_size = size;
    write_text(&C::text(TITLE_NAME), entry.name.as_mut_ptr(), entry.name.len() as u32);
    write_text(&C::text(TITLE_NAME), entry.path.as_mut_ptr(), entry.path.len() as u32);
    true
}

/// Whether the title is still to come in `snapshot`; from now on it is not.
fn take_turn(snapshot: *mut c_void) -> bool {
    locked(&TITLE_GIVEN).get_or_insert_default().insert(snapshot as usize)
}

/// The two calls that walk a snapshot, in one form.
macro_rules! walk_calls {
    ($char:ty, $first:ident = $first_real:ident, $next:ident = $next_real:ident) => {
        unsafe extern "system" fn $first(snapshot: *mut c_void, entry: *mut ModuleEntry<$char>) -> i32 {
            locked(&TITLE_GIVEN).get_or_insert_default().remove(&(snapshot as usize));
            // SAFETY: the caller's own arguments.
            unsafe {
                let ok = $first_real(snapshot, entry);
                if ok != 0 && !entry.is_null() && (*entry).base == TITLE_BASE {
                    let _ = take_turn(snapshot);
                }
                ok
            }
        }

        unsafe extern "system" fn $next(snapshot: *mut c_void, entry: *mut ModuleEntry<$char>) -> i32 {
            // SAFETY: the caller's own arguments; the entry is one Windows filled in before.
            unsafe {
                if entry.is_null() {
                    return $next_real(snapshot, entry);
                }
                let before = *entry;
                if $next_real(snapshot, entry) != 0 {
                    if (*entry).base == TITLE_BASE {
                        let _ = take_turn(snapshot);
                    }
                    return 1;
                }
                *entry = before;
                if take_turn(snapshot) && title_entry(&mut *entry) {
                    return 1;
                }
                SetLastError(ERROR_NO_MORE_FILES);
                0
            }
        }
    };
}

walk_calls!(u16, module_first_w = Module32FirstW, module_next_w = Module32NextW);
walk_calls!(u8, module_first_a = Module32First, module_next_a = Module32Next);

unsafe extern "system" fn proc_address(module: Module, name: *const c_char) -> *mut c_void {
    // SAFETY: the caller's own arguments. A small number is no name.
    unsafe {
        let real = GetProcAddress(module, name);
        // Only where Windows has the call too: a library may have one of its own with this name.
        if real.is_null() || name as usize <= 0xFFFF {
            return real;
        }
        match stand_in(CStr::from_ptr(name)) {
            Some(ours) if is_windows_call(real, CStr::from_ptr(name)) => ours as *mut c_void,
            _ => real,
        }
    }
}

/// Whether `address` is what Windows' own libraries have for `name`.
fn is_windows_call(address: *mut c_void, name: &CStr) -> bool {
    ["kernel32.dll", "kernelbase.dll", "psapi.dll"].iter().any(|library| {
        let library: Vec<u16> = library.encode_utf16().chain([0]).collect();
        // SAFETY: NUL-terminated names; a library that is not loaded has no calls.
        unsafe {
            let module = GetModuleHandleW(library.as_ptr());
            !module.is_null() && GetProcAddress(module, name.as_ptr()) == address
        }
    })
}

/// The call that stands in for the Windows call `name`.
fn stand_in(name: &CStr) -> Option<usize> {
    let name = name.to_bytes();
    Some(match name.strip_prefix(b"K32").unwrap_or(name) {
        b"EnumProcessModules" => enum_modules as *const () as usize,
        b"EnumProcessModulesEx" => enum_modules_ex as *const () as usize,
        b"GetModuleBaseNameW" => base_name_w as *const () as usize,
        b"GetModuleBaseNameA" => base_name_a as *const () as usize,
        b"GetModuleFileNameW" => file_name_w as *const () as usize,
        b"GetModuleFileNameA" => file_name_a as *const () as usize,
        b"GetModuleFileNameExW" => file_name_ex_w as *const () as usize,
        b"GetModuleFileNameExA" => file_name_ex_a as *const () as usize,
        b"GetModuleInformation" => information as *const () as usize,
        b"GetModuleHandleW" => handle_w as *const () as usize,
        b"GetModuleHandleA" => handle_a as *const () as usize,
        b"GetModuleHandleExW" => handle_ex_w as *const () as usize,
        b"GetModuleHandleExA" => handle_ex_a as *const () as usize,
        b"Module32FirstW" => module_first_w as *const () as usize,
        b"Module32NextW" => module_next_w as *const () as usize,
        b"Module32First" => module_first_a as *const () as usize,
        b"Module32Next" => module_next_a as *const () as usize,
        b"QueryFullProcessImageNameW" => image_name_w as *const () as usize,
        b"QueryFullProcessImageNameA" => image_name_a as *const () as usize,
        b"VirtualQuery" => virtual_query as *const () as usize,
        b"VirtualQueryEx" => virtual_query_ex as *const () as usize,
        b"GetProcAddress" => proc_address as *const () as usize,
        _ => return None,
    })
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

type Notify = unsafe extern "system" fn(reason: u32, data: *const LoadedData, context: *mut c_void);
type EntryPoint = unsafe extern "system" fn(module: Module, reason: u32, reserved: *mut c_void) -> i32;

/// `UNICODE_STRING`.
#[repr(C)]
struct UnicodeString {
    bytes: u16,
    room: u16,
    text: *const u16,
}

/// `LDR_DLL_LOADED_NOTIFICATION_DATA`.
#[repr(C)]
struct LoadedData {
    flags: u32,
    full_name: *const UnicodeString,
    base_name: *const UnicodeString,
    base: Module,
    size: u32,
}

/// `jmp [rip]` and the address it goes to.
const JUMP: usize = 14;

/// The library being loaded.
struct Waiting {
    /// Its file name, in lower case.
    name: String,
    /// Where its start-up code is and the bytes the jump to [`first_entry`] took the place of.
    entry: Option<(usize, [u8; JUMP])>,
    /// Its calls are changed.
    shown: bool,
}

static WAITING: Mutex<Option<Waiting>> = Mutex::new(None);

/// Puts `bytes` over the code at `address`.
///
/// # Safety
/// The bytes there must be mapped, and nothing may run them now.
unsafe fn write_code(address: usize, bytes: &[u8; JUMP]) -> bool {
    const EXECUTE_READ_WRITE: u32 = 0x40;
    let mut old = 0;
    // SAFETY: as the caller promises.
    unsafe {
        if VirtualProtect(address as *mut c_void, JUMP, EXECUTE_READ_WRITE, &mut old) == 0 {
            return false;
        }
        (address as *mut [u8; JUMP]).write_unaligned(*bytes);
        VirtualProtect(address as *mut c_void, JUMP, old, &mut old);
        FlushInstructionCache(GetCurrentProcess(), address as *const c_void, JUMP);
    }
    true
}

/// Windows mapped a library and has not started it: if it is the one that is waited for, its start leads here first.
unsafe extern "system" fn on_library(reason: u32, data: *const LoadedData, _: *mut c_void) {
    const LOADED: u32 = 1;
    if reason != LOADED || data.is_null() {
        return;
    }
    // SAFETY: Windows' own data, valid during this call. The entry point lies inside the library.
    unsafe {
        let data = &*data;
        let text = &*data.base_name;
        let name = String::from_utf16_lossy(std::slice::from_raw_parts(text.text, text.bytes as usize / 2)).to_lowercase();
        let mut waiting = locked(&WAITING);
        let Some(waiting) = waiting.as_mut().filter(|w| w.name == name && w.entry.is_none() && !w.shown) else { return };
        let base = data.base as usize;
        let Some(pe) = pe_header(base) else { return };
        let entry = ((pe + 24 + 16) as *const u32).read_unaligned() as usize;
        if entry == 0 || entry + JUMP > data.size as usize {
            return; // Without start-up code there is nothing to be in time for.
        }
        let at = base + entry;
        let own = (at as *const [u8; JUMP]).read_unaligned();
        let mut jump = [0xFF, 0x25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        jump[6..].copy_from_slice(&(first_entry as *const () as usize).to_le_bytes());
        if write_code(at, &jump) {
            waiting.entry = Some((at, own));
        }
    }
}

/// The first call to the start-up code of the library: puts that code back, changes the library's calls, and runs it.
unsafe extern "system" fn first_entry(module: Module, reason: u32, reserved: *mut c_void) -> i32 {
    // Let go of before the library runs: it may load others.
    let entry = locked(&WAITING).as_mut().and_then(|waiting| {
        waiting.shown = true;
        waiting.entry.take()
    });
    let Some((at, own)) = entry else { return 0 };
    // SAFETY: Windows starts one library at a time, and only this jump is at `at`. The entry point has this form.
    unsafe {
        if !write_code(at, &own) {
            return 0;
        }
        replace_imports(module as usize, stand_in);
        std::mem::transmute::<usize, EntryPoint>(at)(module, reason, reserved)
    }
}

/// Runs `load`, which loads the library `file`, and lets the library find the title and see the program's other name from
/// its first instruction on. `load` answers null if it did not work.
pub(crate) fn load_with_view(file: &Path, load: impl FnOnce() -> Module) -> Module {
    static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());
    let _turn = locked(&ONE_AT_A_TIME);
    let name: Vec<u16> = file.file_name().unwrap_or_default().encode_wide().collect();
    *locked(&WAITING) =
        Some(Waiting { name: String::from_utf16_lossy(&name).to_lowercase(), entry: None, shown: false });
    let mut cookie = std::ptr::null_mut();
    // SAFETY: the call has the form Windows asks for and stays for the life of the process.
    let watching = unsafe { LdrRegisterDllNotification(0, on_library, std::ptr::null_mut(), &mut cookie) } >= 0;
    let module = load();
    // Kept for the caller, who asks Windows for it.
    let error = std::io::Error::last_os_error().raw_os_error().unwrap_or(0);
    if watching {
        // SAFETY: the cookie of the registration above.
        unsafe { LdrUnregisterDllNotification(cookie) };
    }
    let shown = locked(&WAITING).take().is_some_and(|waiting| waiting.shown);
    if !module.is_null() && !shown {
        // No start-up code, or it was loaded before: late, but it may look again.
        // SAFETY: a module Windows just loaded, which nothing unloads. The calls have the form of those they replace.
        unsafe { replace_imports(module as usize, stand_in) };
    }
    // SAFETY: only a number.
    unsafe { SetLastError(error as u32) };
    module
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
        assert_eq!(write_text(&u16::text(TITLE_NAME), out.as_mut_ptr(), 5), 5);
        assert_eq!(out, [108, 97, 114, 112, 0]);
        assert_eq!(write_text(&u16::text(TITLE_NAME), std::ptr::null_mut(), 5), 0);
        let mut all = [7u8; 5];
        assert_eq!(write_text(b"larp", all.as_mut_ptr(), 5), 4);
        assert_eq!(&all, b"larp\0");
    }

    #[test]
    fn finds_the_imports_of_a_loaded_module() {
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

    #[test]
    fn the_program_has_another_name_in_the_same_folder() {
        assert_eq!(with_file_name(b"C:\\WingVIn\\WingVIn.exe", "larp.exe"), b"C:\\WingVIn\\larp.exe");
        assert_eq!(with_file_name(b"WingVIn.exe", "larp.exe"), b"larp.exe");
        for bad in [".", "..", "a\\b.exe", "a/b.exe", "c:x.exe", "a?.exe"] {
            assert!(!plain_file_name(bad), "{bad}");
        }
        assert!(plain_file_name("vodka.exe"));
    }

    #[test]
    fn the_title_goes_by_its_module_name() {
        let wide = |text: &str| text.encode_utf16().chain([0]).collect::<Vec<u16>>();
        // SAFETY: NUL-terminated names.
        unsafe {
            assert!(names_title(wide("LARP-image-b99f876b74d4a77f.dll").as_ptr()));
            assert!(names_title(c"larp-image-b99f876b74d4a77f".as_ptr().cast::<u8>()));
            assert!(!names_title(wide("larp-image-b99f876b74d4a77f.dll2").as_ptr()));
            assert!(!names_title(wide("kernel32.dll").as_ptr()));
            assert!(!names_title(std::ptr::null::<u16>()));
        }
    }

    #[test]
    fn a_call_asked_for_by_name_is_the_stand_in() {
        let kernel: Vec<u16> = "kernel32.dll\0".encode_utf16().collect();
        // SAFETY: NUL-terminated names.
        unsafe {
            let kernel = GetModuleHandleW(kernel.as_ptr());
            let ours = proc_address(kernel, c"GetModuleFileNameW".as_ptr());
            assert_eq!(ours as usize, file_name_w as *const () as usize);
            let vq = proc_address(kernel, c"VirtualQuery".as_ptr());
            assert_eq!(vq as usize, virtual_query as *const () as usize);
            let other = proc_address(kernel, c"Sleep".as_ptr());
            assert_eq!(other, GetProcAddress(kernel, c"Sleep".as_ptr()));
            assert!(proc_address(kernel, c"NoSuchCall".as_ptr()).is_null());
        }
    }

    #[test]
    fn a_title_region_looks_like_a_loaded_image() {
        // SAFETY: plain data, for which zeros are valid.
        let mut committed: Region = unsafe { std::mem::zeroed() };
        committed.state = 0x1000;
        committed.kind = 0x20000;
        show_as_image(&mut committed, true);
        assert_eq!(committed.kind, MEM_IMAGE);
        assert_eq!(committed.allocation_base, TITLE_BASE);

        let mut free: Region = unsafe { std::mem::zeroed() };
        free.state = MEM_FREE;
        free.kind = 0;
        show_as_image(&mut free, true);
        assert_eq!(free.kind, 0);

        let mut outside: Region = unsafe { std::mem::zeroed() };
        outside.state = 0x1000;
        outside.kind = 0x20000;
        show_as_image(&mut outside, false);
        assert_eq!(outside.kind, 0x20000);
    }

    #[test]
    fn add_title_does_not_duplicate_existing_title_base() {
        let mut list = [0x1000usize, TITLE_BASE, 0usize];
        let needed = (2 * size_of::<usize>()) as u32;
        assert_eq!(add_title(&mut list, needed), needed);
        assert_eq!(list[2], 0usize);

        let mut missing = [0x1000usize, 0x2000usize, 0usize];
        assert_eq!(add_title(&mut missing, needed), (3 * size_of::<usize>()) as u32);
        assert_eq!(missing[2], TITLE_BASE);
    }

    #[test]
    fn a_walk_without_the_title_ends_as_windows_ends_it() {
        // SAFETY: plain data, for which zeros are valid.
        let mut entry: ModuleEntry<u16> = unsafe { std::mem::zeroed() };
        assert_eq!(size_of::<ModuleEntry<u16>>(), 1080);
        assert_eq!(size_of::<ModuleEntry<u8>>(), 568);
        assert!(!title_entry(&mut entry));
        let snapshot = 0x1234 as *mut c_void;
        assert!(take_turn(snapshot));
        assert!(!take_turn(snapshot));
    }

    /// The slot of the call `name` in the loaded module, as it is now.
    fn slot(module: Module, name: &CStr) -> Option<usize> {
        // SAFETY: a loaded module; an unknown name leaves its slot alone, so nothing is changed.
        unsafe {
            let base = module as usize;
            let mut library = base + ((pe_header(base)? + 24 + 120) as *const u32).read_unaligned() as usize;
            loop {
                let names = (library as *const u32).read_unaligned() as usize;
                if names == 0 {
                    return None;
                }
                let slots = ((library + 16) as *const u32).read_unaligned() as usize;
                for index in 0.. {
                    let entry = ((base + names) as *const u64).add(index).read_unaligned();
                    if entry == 0 {
                        break;
                    }
                    if entry >> 63 == 0 && CStr::from_ptr((base + entry as usize + 2) as *const c_char) == name {
                        return Some(((base + slots) as *const usize).add(index).read_unaligned());
                    }
                }
                library += 20;
            }
        }
    }

    #[test]
    fn a_real_library_starts_with_its_calls_changed_and_its_own_code() {
        // A copy of a library of Windows under a name nothing else loads.
        let file = std::env::temp_dir().join(format!("revise-view-{}.dll", std::process::id()));
        std::fs::copy("C:/Windows/System32/dbghelp.dll", &file).unwrap();
        #[link(name = "kernel32")]
        unsafe extern "system" {
            fn LoadLibraryW(path: *const u16) -> Module;
            fn FreeLibrary(module: Module) -> i32;
        }
        let wide: Vec<u16> = file.as_os_str().encode_wide().chain([0]).collect();
        let mut seen = false;
        let module = load_with_view(&file, || {
            // SAFETY: a NUL-terminated path of a library of Windows.
            let module = unsafe { LoadLibraryW(wide.as_ptr()) };
            seen = locked(&WAITING).as_ref().is_some_and(|w| w.shown && w.entry.is_none());
            module
        });
        assert!(!module.is_null());
        assert!(seen, "its start-up code ran before its calls were changed");
        assert_eq!(slot(module, c"GetProcAddress"), Some(proc_address as *const () as usize));
        // The jump is gone again.
        // SAFETY: the entry point of a loaded module.
        let start = unsafe {
            let base = module as usize;
            let entry = ((pe_header(base).unwrap() + 24 + 16) as *const u32).read_unaligned() as usize;
            ((base + entry) as *const [u8; 6]).read_unaligned()
        };
        assert_ne!(start, [0xFF, 0x25, 0, 0, 0, 0]);
        // SAFETY: loaded above, and nothing uses it any more.
        unsafe { FreeLibrary(module) };
        let _ = std::fs::remove_file(&file);
    }

    #[test]
    fn a_library_sees_the_other_name_and_windows_the_real_one() {
        let mut out = [0u16; 1024];
        // SAFETY: room of ours.
        let count = unsafe { file_name_w(std::ptr::null_mut(), out.as_mut_ptr(), 1024) } as usize;
        let shown = String::from_utf16_lossy(&out[..count]);
        let real = std::env::current_exe().unwrap();
        assert_eq!(Path::new(&shown), real.with_file_name("larp.exe"));
        let mut size = 1024;
        // SAFETY: as above.
        assert_eq!(unsafe { image_name_w(GetCurrentProcess(), 0, out.as_mut_ptr(), &mut size) }, 1);
        assert_eq!(String::from_utf16_lossy(&out[..size as usize]), shown);
        // SAFETY: as above, with too little room.
        assert_eq!(unsafe { file_name_w(std::ptr::null_mut(), out.as_mut_ptr(), 4) }, 4);
    }
}
