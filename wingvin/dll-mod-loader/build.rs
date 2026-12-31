use std::path::PathBuf;

fn main() {
    if std::env::var_os("CARGO_CFG_WINDOWS").is_none() {
        return;
    }
    let out = PathBuf::from(std::env::var_os("OUT_DIR").expect("OUT_DIR"));
    let version = std::env::var("CARGO_PKG_VERSION").unwrap_or_else(|_| "0.0.0".to_owned());
    let parts: Vec<u16> = version
        .split(|c: char| !c.is_ascii_digit())
        .filter(|s| !s.is_empty())
        .take(4)
        .map(|s| s.parse::<u16>().unwrap_or(0))
        .collect();
    let v = |i: usize| parts.get(i).copied().unwrap_or(0);
    let rc_path = out.join("dll_mod_loader_version.rc");
    let res_obj = out.join("dll_mod_loader_version.res.o");
    let rc = format!(
        "1 VERSIONINFO\n\
FILEVERSION {},{},{},{}\n\
PRODUCTVERSION {},{},{},{}\n\
FILEFLAGSMASK 0x3fL\n\
FILEFLAGS 0x0L\n\
FILEOS 0x40004L\n\
FILETYPE 0x2L\n\
FILESUBTYPE 0x0L\n\
BEGIN\n\
    BLOCK \"StringFileInfo\"\n\
    BEGIN\n\
        BLOCK \"040904b0\"\n\
        BEGIN\n\
            VALUE \"CompanyName\", \"ReVISE\"\n\
            VALUE \"FileDescription\", \"ReVISE DLL mod loader shim\"\n\
            VALUE \"FileVersion\", \"{ver}\"\n\
            VALUE \"InternalName\", \"dll_mod_loader\"\n\
            VALUE \"LegalCopyright\", \"GPL-3.0-or-later\"\n\
            VALUE \"OriginalFilename\", \"dll_mod_loader.dll\"\n\
            VALUE \"ProductName\", \"ReVISE\"\n\
            VALUE \"ProductVersion\", \"{ver}\"\n\
        END\n\
    END\n\
    BLOCK \"VarFileInfo\"\n\
    BEGIN\n\
        VALUE \"Translation\", 0x409, 1200\n\
    END\n\
END\n",
        v(0),
        v(1),
        v(2),
        v(3),
        v(0),
        v(1),
        v(2),
        v(3),
        ver = version.replace('"', "")
    );
    std::fs::write(&rc_path, rc).unwrap_or_else(|e| panic!("{}: {e}", rc_path.display()));
    let windres = std::env::var_os("WINDRES")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("x86_64-w64-mingw32-windres"));
    if let Ok(status) = std::process::Command::new(&windres)
        .arg("-O")
        .arg("coff")
        .arg(&rc_path)
        .arg("-o")
        .arg(&res_obj)
        .status()
    {
        if status.success() {
            println!("cargo::rustc-cdylib-link-arg={}", res_obj.display());
            return;
        }
        panic!("{} failed with {status}", windres.display());
    }
    println!("cargo::warning=windres not found; building dll_mod_loader without VS_VERSION_INFO");
}
