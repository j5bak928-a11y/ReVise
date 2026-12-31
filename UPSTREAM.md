# Where the code comes from

| Source | Version in here |
|---|---|
| [letilav0/VISE](https://github.com/letilav0/VISE) | v1.2.0, `bfa75e3b29f73e7f7b43ed05271ce52b6970d03d`, plus #588 |
| [pengvin-community-mods](https://git.gtahub.st/pengvin-community/pengvin-community-mods) (`vise`, `vise-bridge`, `sdk/pengvin-mod`) | `19c16e9` |

Taken from VISE after v1.2.0, each as its own commit:

| What | VISE |
|---|---|
| Loose game files can list the textures they need (`.needs`) | #606: `b41c24df`, `148be8ab`, `f8ffaf8b` |
| New game assets by their 64-bit number | #608: `de0f440b`, `b97fab04` |
| Hooks over another mod's detour are chained | #637: `c5eea628` |
| Phone: message order, reopening, reminders, new sessions | `f840dc90`, `3acfde2a`, `00e2fc22`, `60b38932`, `0c2c3d58`, `769fc551`, `6a072b43`, `ccfa30e8` |
| Stutter report names the three slowest plugins | `fabd2e49` |
| Pictures are freed a little later | #640: `d7e1755b` |
| Linked script folders, Steam Controller | #558, #589: `a7f195d2`, `87ae080e`, `d402b23a` |
| Phone: the home screen keeps its focus, a lost app start no longer locks it | #617: `defed974`, `b060c079`, `bd6cf8b3`, `5392723f`, `681ac371` |
| Vehicle presets with a live preview, more Chinese texts | #617: `42593330`, `3f7750ca`; `c9fd7a17`, `d1d545c1` |
| Toggles that are on by default at every start | #658: `a7ff858f` |
| Add-on vehicles bring only their rows of the shared tables | #624: `d0e20ab7` |
| Game files to patch are read the way the game opens them | #657: `4743694e` |
| A second pause entry of an older plugin goes in VISE Plugins | #651: `795626dc` |
| Code sent through the dev bridge stays until a reload | `f264215b` |
| Scripts in a package find their own modules with a plain `require` | #646: `98632ffb` |
| Two plugins can change the same game function | #637: `b63daea3` |
| The menu remembers the self toggles; paint of emergency vehicles | #648, #664: `52899302` |
| Empty placeholder textures are not kept loaded | #660: part of `621dcab7` |
| ViceHook `flowRun` active/finished/ctl/guid parity for Mission Replay | `4e2647b8` |
| Native settings row visibility rules, choices and dependencies | `ba1bafeb`, `8c7084b0`, `bf43775d`, `15f93ae6` |
| Win32 `VS_VERSION_INFO` resource embedded in all Windows DLLs/ASIs | #633: `8e2e837e`, `f76ea785` |
| Byte-range override manifest parser, validator, SHA-256 and splicer (`byte_ranges.hpp` only) | #607: `1aa9ebee`, `bd96e6d7`, `95240cd8`, `20818969`, `b75ba6d8` |
| ViceHook bridge `0.38.0 -> 0.38.1` (input/spawn/unload/label-cap fixes; `vh_audio`/`vicehook_raster` stay ported) | `e4529682` |
| Merged shared tables served by name (`lights_and_vehicleinfo.zmt`, `vehiclecontent.zmt`) or path (`platform/data/vehiclehandling.zmt`) + link-parent guard | #686: `272271df`, `4da0f130` |
| `<file>.like` donor texture list sidecar for new add-on models + mount-intercept cancel | #690: `a1e361d5`, `9bb6e388` |
| Raise package file/scan caps (`2048`/`8192`) and Luau source cap (`1 MiB` default, `4 MiB` max) + `vise.luau.package_skipped` toast | `b8a888ae` |
| Pop full UTF-8 codepoints in text prompts and harden nearest-vehicle pool checks | `bf93ee3a` |
| Respect shared UI sprite budget in `ui_kit_draw.luau` and log `script_hash` at thresholds | `e3485720` |
| 196 missing Korean lines in `vise-menu` (`ko-KR.json` + dynamic templates) | #672: `a6a114b1` |
| Extra TLS redirect patterns in `vise-textures` `is_find_entry` (keeping WingVIn `gs:[0x1480..0x1680]` check) | `61cf1dc0` (partial) |
| StoryFlow builtin C++ wrappers and console list (`_FLOW_CONTROLLER_INFO`, `_FLOW_FINISHED_COUNT`, `_FLOW_FINISHED_NODE`) | `3c095bd8` (partial) |
| Preserve weapon attachments across loadouts (`platform::guarded` / `VISE_GAME_CALL`) | #715: `9b7d1380` |

Looked at up to **1.2.5** (`83b36ecc`). Already fixed independently in ReVISE: `76e15300`/`fe895b61` (#711, `nullptr std::string_view` in `StoryFlow::install`, fixed in `6a3993fb`). Not taken (Windows-only / not in ReVISE): Arabic, VISE Studio, installer, manager i18n (#713), README links (#712), updater/Hub/Vodka/Kerosene/`hello.asi`/AV flags, `e1b6e036`, `38e507a8` (host suspends threads), `582cbccb` (xinput proxy), `63fc79d8`/`bf987a1e`/`ddf6e7ce`/`f6dc7079` (Tequila/Clancy/Bloody), DualSense HID (#703), DX12 overlay/frame-gen/swapchain fixes (#705/#706/#708/#709/#717, `bc48e7db`), `vise_table_merge.dll` split (`6f9788e3`), `vise.ini` root (#707), keyboard layout (#681), mouse capture (`51ef7ee0`), log writer VEH (`core_dll.cpp`/`log_writer.cpp`), `range_reads.cpp` (needs WingVIn host file-read hook), and `77b1a6c4`. Deferred for separate dedicated PRs/testing: #677 (`36b21fba` — polish on top of upstream #667 `OFF`/`ON`/`SAVE` start modes, which must be ported first), #694 (`core_language` + `vise.language()` + 12-locale Pause UI — tied to upstream `core_dll.cpp`/`dx12_imgui_overlay.cpp` instead of `pengvin_vise.cpp`), and `e229f92a` (`soft_raster.cpp`/`game_ui.cpp` row-span perf — diverges from PengVIn port). Byte-range overrides (#607, #649): the
portable manifest parser, validation and splicing (`byte_ranges.hpp`) are in ReVISE and validated at startup/rescan; live Win32/DirectStorage
read serving (`range_reads.cpp`) is not taken because WingVIn needs a host file-read hook first.

ViceHook is level with 0.38.1: all functions of its list are there.

Different from VISE on purpose: the windows scripts open together with the menu are hidden until the player turns on Show Script
Windows in the menu's settings page. A package's own module found by a plain `require` is watched as a file of that package.

The first commit of this repository is that code, unchanged. `git diff <first commit> -- vise` shows all we changed.

## Taking in a new VISE version

1. See what is new: `https://github.com/letilav0/VISE/compare/<version in here>...main`.
2. Pick what helps ReVISE. VISE Studio, the installer and the manager are not part of it.
3. Bring a change in as its own commit and name VISE's commit or PR number in the message.
4. In VISE's sources, `_WIN32` is written `VISE_OS_WINDOWS` and `__linux__` `VISE_OS_PENGVIN` here
   (`wingvin/tools/retarget.py` renames them).
5. Look for `#if defined(_MSC_VER)` around `__try`: with our compiler that guard is gone without a warning. Use the port's own
   (`platform::guarded`), and `VISE_GAME_CALL` on every call into the game.
6. Run the tests, then the game with several mods.
7. Update the tables above.

If the PengVIn port already has the change, take it from there: it is closer to this code.
