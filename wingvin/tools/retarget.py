"""Renames a PengVIn mod's own platform switches for a WingVIn build.

    python -I retarget.py <mod folder> [<file kept on Windows' side> ...]

`_WIN32` becomes VISE_OS_WINDOWS (never defined) and `__linux__` VISE_OS_PENGVIN (defined by
wingvin_port.h) in the preprocessor lines of the folder's C++ sources. Files named after the folder
deal with the system rather than the host: they keep `_WIN32`, lose `__linux__`, and their MSVC-only
parts (structured exceptions, which clang has too) are taken. Running it twice changes nothing.
"""
import re, sys
from pathlib import Path

root, keep = Path(sys.argv[1]), {Path(sys.argv[1], k).resolve() for k in sys.argv[2:]}
missing = [str(k) for k in keep if not k.is_file()]
if missing:
    sys.exit("no such file: " + ", ".join(missing))
LINE = re.compile(rb"^[ \t]*#[ \t]*(?:if|ifdef|ifndef|elif)\b[^\n]*", re.M)
changed = 0
for path in sorted(root.rglob("*")):
    if path.suffix not in {".cpp", ".cc", ".hpp", ".h", ".inc"} or "third_party" in path.parts or not path.is_file():
        continue
    old = path.read_bytes()
    native = path.resolve() in keep

    def fix(match):
        line = match[0]
        if native:
            line = line.replace(b"defined(_MSC_VER)", b"defined(_WIN32)")
            return re.sub(rb"\b__linux__\b", b"VISE_OS_LINUX", line)
        line = re.sub(rb"\b_WIN(?:32|64)\b", b"VISE_OS_WINDOWS", line)
        line = re.sub(rb"\b_MSC_VER\b", b"VISE_OS_WINDOWS", line)
        return re.sub(rb"\b(?:__linux__|__unix__)\b", b"VISE_OS_PENGVIN", line)

    new = LINE.sub(fix, old)
    if new != old:
        path.write_bytes(new)
        changed += 1
print(f"{changed} files changed, {len(keep)} kept on Windows' side")
