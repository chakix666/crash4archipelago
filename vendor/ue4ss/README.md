# UE4SS, as shipped in the release

The game files zip (`tools/package_release.py`) puts these files next to the game's `CrashBandicoot4.exe`, so a
player does not have to install UE4SS separately. They are not ours: UE4SS is made by the UE4SS team
(https://github.com/UE4SS-RE/RE-UE4SS) and is MIT-licensed (`LICENSE`, shipped as `UE4SS-LICENSE.txt`).

| File | Where it comes from |
|---|---|
| `dwmapi.dll`, `UE4SS.dll` | UE4SS v3.0.1 (released 2024-02-14), `UE4SS_v3.0.1.zip`, unchanged |
| `UE4SS-settings.ini` | the settings from UE4SS's custom game config for Crash Bandicoot 4 (as used for months of testing), with three changes: `HookInitGameState = 0`, and UE4SS's debug windows switched off (`ConsoleEnabled = 0`, `GuiConsoleEnabled = 0`, `GuiConsoleVisible = 0`) |
| `VTableLayout.ini` | UE4SS's custom game config for Crash Bandicoot 4 (`assets/CustomGameConfigs/Crash Bandicoot 4/` in the UE4SS repository), unchanged |
| `LICENSE` | UE4SS's MIT license (v3.0.1) |

Why each one is needed (the owner's install tests, see `docs/branches/admin.md`):

- Without `HookInitGameState = 0` the game crashes at the main menu.
- Without `VTableLayout.ini` the game crashes right after UE4SS starts (Crash 4 changed the engine's memory layout;
  this file tells UE4SS the changed layout).
- The debug window: with it switched on but hidden (UE4SS's default settings), restarting a level took ~40 s instead
  of ~10 s (owner's stopwatch, five settings files compared). Shown or switched off completely, ~10 s. So it is off.
- `bUseUObjectArrayCache` must stay `true`: with `false` (as UE4SS's newer Crash 4 config has it) the game crashed
  twice when a level was left or restarted just after it had loaded (the mod's "find all objects" searches then see
  objects that are being deleted).

`tests/test_package.py` checks the SHA-256 of every file here, so an accidental change shows up:

```
ce596412befa68c30b7f88f65beb77d9bdad55e9b96a276a5a9cf690c63f24bb  dwmapi.dll
8ac18fbffc1ef96b0662d4a2d537b3f224c26d65caaba7989a9404c566102b26  UE4SS.dll
d0d754911dd19aee49dfbd83c6161aa3aba61c48f4d32f163d00464cba11549b  UE4SS-settings.ini
4d6b7d686a8e290c876913d4b42de2a8687f9f08afac7034256870d83c444d10  VTableLayout.ini
ddc030e25d0ea87aca4ae84c0ed3f868d69273c00c0c12ea1e26f1c6130f5d2e  LICENSE
```

To update UE4SS: replace the files, play-test the game, then update this table and the hashes in the test.
