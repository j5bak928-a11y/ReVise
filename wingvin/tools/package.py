"""package.py <out> <mod>=<library.dll> ... : a WingVIn mod folder per mod, as build.sh stages them on Linux."""
import shutil, sys, re
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
CODE = {"src","port","upstream","third_party","target","compat","crates","tests","backend","include","shared","vendor",
        "tools","examples","cpp","Cargo.toml","Cargo.lock","build.rs","mod.toml",".gitignore"}
out = Path(sys.argv[1])
for item in sys.argv[2:]:
    slug, dll = item.split("=", 1)
    src, dst = ROOT / slug, out / slug
    if dst.exists():
        if not (dst / "mod.toml").is_file(): sys.exit(f"{dst} is not a mod folder")
        shutil.rmtree(dst)
    dst.mkdir(parents=True)
    toml = (src / "mod.toml").read_text(encoding="utf-8")
    named = re.search(r'^library = "(?:lib)?(.+)\.so"', toml, re.M)
    if not named: sys.exit(f"{slug}: no library in mod.toml")
    shutil.copy2(src / "mod.toml", dst)
    shutil.copy2(dll, dst / f"{named[1]}.dll")
    for entry in src.iterdir():
        if entry.name in CODE or (entry.suffix == ".md" and entry.name.lower() != "readme.md"): continue
        (shutil.copytree if entry.is_dir() else shutil.copy2)(entry, dst / entry.name)
    size = sum(f.stat().st_size for f in dst.rglob("*") if f.is_file())
    print(f"{slug}: {named[1]}.dll, {size/1e6:.1f} MB:", ", ".join(sorted(e.name for e in dst.iterdir())))
