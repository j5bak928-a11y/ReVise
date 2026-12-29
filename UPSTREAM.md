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

Looked at up to `7272d5fc`. Not taken: Windows-only speed-ups (`77b1a6c4`), Arabic, the installer, the manager and fixes for other
runners. Not taken yet: overrides of parts of a game file (#607) and rules for native settings rows (`ba1bafeb`, `8c7084b0`,
`bf43775d`, `15f93ae6`).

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
