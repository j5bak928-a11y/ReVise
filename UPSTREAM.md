# Where the code comes from

| Source | Version in here |
|---|---|
| [letilav0/VISE](https://github.com/letilav0/VISE) | v1.2.0, `bfa75e3b29f73e7f7b43ed05271ce52b6970d03d`, plus #588 |
| [pengvin-community-mods](https://git.gtahub.st/pengvin-community/pengvin-community-mods) (`vise`, `vise-bridge`, `sdk/pengvin-mod`) | `19c16e9` |

The first commit of this repository is that code, unchanged. `git diff <first commit> -- vise` shows all we changed.

## Taking in a new VISE version

1. See what is new: `https://github.com/letilav0/VISE/compare/<version in here>...main`.
2. Pick what helps ReVISE. VISE Studio, the installer and the manager are not part of it.
3. Bring a change in as its own commit and name VISE's commit or PR number in the message.
4. In VISE's sources, `_WIN32` is written `VISE_OS_WINDOWS` and `__linux__` `VISE_OS_PENGVIN` here
   (`wingvin/tools/retarget.py` renames them).
5. Run the tests, then the game with several mods.
6. Update the table above.

If the PengVIn port already has the change, take it from there: it is closer to this code.
