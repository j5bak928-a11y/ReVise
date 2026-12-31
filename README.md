# ReVISE

An unofficial fork of [VISE](https://github.com/letilav0/VISE), the VI Script Extender, for running script, plugin and
texture mods on more loaders and platforms. WingVIn is the first; more are planned.

ReVISE is not made or supported by VISE's author. Please report its problems here, not to VISE.

## What it adds to VISE

- Runs on WingVIn (Windows), with VISE Menu, Luau scripts, file overrides and texture packs.
- Loads original Windows plugins (`.asi`) unchanged.
- Works around things that stop mods on WingVIn: large memory requests that fail, and a script pick the game does not know.

Everything else is VISE's: see [vise/README.md](vise/README.md).

## Download

Get the ZIP from [Releases](https://github.com/j5bak928-a11y/ReVise/releases), unpack it and open `ReVISE.exe`: it finds
WingVIn, backs up your saves, installs and updates ReVISE, and manages your mods. It is a beta: back up your saves first.

## Which mods work

Most mods made for VISE should work, but not every one is tested.

To add a mod, drop its ZIP, `.7z`, folder, `.asi`, `.dll`, or `.luau` onto `ReVISE.exe`. It picks the right folder, keeps your
settings and replaced files, and lets you turn mods on/off or remove them in the same window. For Leonida Outfitters, it asks
first and then guides you through the mod's own `Install.bat` (copying the `ViceHook.dll` path to your clipboard); for all other
mods it starts nothing from the mod. By hand:

| Mod | What it needs |
|---|---|
| VISE plugin (`.asi`) | No rebuild. Put the original file in `mods/.pengvin/data/vise/user-plugins`, with the files that came with it. |
| Luau script (`.luau`) | No rebuild. Put it in `mods/.pengvin/data/vise/user-scripts`. |
| Models, textures and other game files made for VISE | Usually no rebuild, only the right folder: see [vise/README.md](vise/README.md). |
| Mod with its own `.dll`, made for the `mods` folder of LARP or one of its forks, such as VODKA | Beta: ReVISE adds it as a WingVIn mod package with `dll_mod_loader.dll`, which loads the DLL at game start with the title visible as a loaded module and the program shown as `larp.exe`. The DLL's other files and folders stay beside it. |
| Other mods with their own `.dll` | May work without a rebuild if the DLL needs only `DllMain`: ReVISE loads it the same way. If it fails, it may need a rebuild for WingVIn from its source code. |

A mod can still fail if it needs something ReVISE does not have yet, a newer VISE, or another game version. If a VISE mod
works on the original VISE but not here, please report it.

## State

Early. Made for game version 1.0.2.1 and tested on WingVIn 0.1.19 with 21 mods, in short automatic runs.
WingVIn 0.1.20 had a first quick test by hand with 13 mods. Expect bugs in longer play. Known problems:

- Two mods that change the same game code can clash; the second one then turns that part off.
- A game or WingVIn update can break it.
- The tests of DevBridge, the fault guard and part of the fiber scheduler do not run on Windows yet.

## Build

On Windows, in Git Bash, with [rustup](https://rustup.rs), Python 3 and LLVM-MinGW
(`winget install MartinStorsjo.LLVM-MinGW.UCRT`):

```bash
bash build.sh
```

The finished mod folder is `dist/vise`. Copy it to WingVIn's `mods` folder with the game closed.

Tests:

```bash
bash wingvin/test.sh --release --locked -p vise --no-fail-fast
```

Plain `cargo test` does not link on Windows.

## Folders

| Folder | What it is |
|---|---|
| `vise` | VISE itself: `upstream` is VISE's own code, `port` connects it to the loader |
| `vise-bridge` | How other mods reach VISE |
| `vise-files` | Loader for a mod folder with only original files |
| `sdk/pengvin-mod` | PengVIn's mod interface, which WingVIn uses too |
| `wingvin` | What WingVIn and Windows need |

How new VISE versions get in: [UPSTREAM.md](UPSTREAM.md).

## Credits and licenses

- [VISE](https://github.com/letilav0/VISE) by letilav0 and contributors, MIT: [vise/LICENSE-VISE-MIT.txt](vise/LICENSE-VISE-MIT.txt).
- The PengVIn port of VISE, vise-bridge and the mod SDK by the
  [PengVIn community](https://git.gtahub.st/pengvin-community/pengvin-community-mods). The port and vise-bridge are
  GPL-3.0-or-later, the SDK is MIT: [sdk/pengvin-mod/LICENSE](sdk/pengvin-mod/LICENSE).
- [Dear ImGui](vise/third_party/imgui/LICENSE.txt), [Luau](vise/third_party/luau/LICENSE.txt) and the fonts in
  `vise/menu/fonts` keep their own licenses, next to their files.

ReVISE as a whole is under GPL-3.0-or-later: [LICENSE](LICENSE).
