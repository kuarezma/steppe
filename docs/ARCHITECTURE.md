# Architecture

Steppe is a SwiftUI app around a headless, unit-tested Swift library (`SteppeCore`). Everything the app does can also be driven from the command line with `steppe-cli`, which is how the install pipeline is tested end to end.

```
Steppe.app (SwiftUI)                steppe-cli (developer tool)
        \                              /
         +------ SteppeCore ----------+
                 SteppeController  ← state machine for setup, play, repair
                 RuntimeManifest   ← pinned engine/library URLs + SHA-256 + patch table
                 Downloader / Archive / WinePatcher / PrefixBuilder / SteamKit
                 GameBootstrap / ProfileTuner / ResolutionPlanner / LaunchOutcome / GameFiles
                 ProcessRunner / ProcessScanner / Diagnostics / Redaction
Native/
   glfix/          x86_64 dylib injected into Wine (OpenGL fixes)
   vorbis-fast/    32-bit Windows DLLs (audio cache + startup patches)
   dialog-helper/  32-bit Windows helpers that run inside the prefix (startup box, display modes)
```

## Data layout (default `~/Library/Application Support/Steppe`)

| Path | Contents |
| --- | --- |
| `engine/wswine.bundle` | Wine 10 engine with Steppe's byte patches |
| `frameworks/` | FreeType, MoltenVK, GStreamer, SDL… used via `DYLD_FALLBACK_LIBRARY_PATH` |
| `prefixes/cossacks3` | The Windows environment: Steam, the game, its saves |
| `downloads/` | Temporary downloads (deleted after install) |
| `logs/`, `settings.json` | App log (rotated, redacted), user settings |

The location can be changed once, before installing (it is remembered in `UserDefaults`).

## Install pipeline (`SteppeController.runSetup`)

Every stage checks disk state first, so setup is resumable and idempotent. Markers (`.steppe-*.json`) record which engine revision produced a directory.

1. **Mac check**: Apple silicon, macOS ≥ 14.6, free space (≥ 16 GB), Rosetta (`arch -x86_64 /usr/bin/true`; install via the standard administrator prompt).
2. **Engine**: resumable download (HTTP range, retries) → SHA‑256 → `tar -xJf` into a temp dir → `WinePatcher` → atomic move.
3. **Frameworks**: only `Contents/Frameworks` is extracted from the Sikarugir template archive. If upstream no longer has the pinned file (it deletes old templates), Steppe downloads its own copy of that folder from the `runtime-*` release, pinned by its own SHA‑256. Installs that already have a template listed in `supersededTemplateSHA256` keep it.
4. **Prefix**: `wineboot --init`, then isolation (drive mappings other than `C:` removed, user-folder symlinks replaced by real folders), `AeDebug` disabled, DirectSound buffering values.
5. **Steam**: official installer copied *into* the prefix (the isolated prefix has no drive that maps the Mac's disk, so the installer cannot be run from outside) and run silently.
6. **Sign‑in and game**: Steam is started; the app polls `config/loginusers.vdf` (existence only) and `steamapps/appmanifest_333420.acf` (state flags and byte counters only; account fields are never parsed). Once signed in it sends `steam://install/333420`.
7. **Ready**. Steam is shut down so that the next start can inject the graphics fixes.

## Play pipeline (`runPlay`)

1. Stop Steam/Wine of this engine if running (so graphics fixes get injected into Steam and the game).
2. Re-apply prefix isolation.
3. Probe Windows monitor modes with `list-modes.exe` inside the prefix (if not already cached for the active display) and plan the render resolution (`ResolutionPlanner` + `DisplayModes.snap`, with aspect-ratio ultrawide fallback; without the helper, the Mac's primary display size is used unchecked).
4. `GameBootstrap` creates first-run files if they are missing (see below).
5. `ProfileTuner` writes the planned resolution and `multithreadedEngine` setting into every existing `profile.cfg` (lossless ISO-Latin-1 round-trip, backup `profile.cfg.steppe-orig`). `StartupLanguage` then prevents the language crash (see below).
6. When speed patches are enabled, `GameFiles` replaces `ogg.dll`/`vorbis.dll`/`vorbisfile.dll` if they are the verified originals or older Steppe builds (backup `*.steppe-orig`); when disabled, `GameFiles.restoreSpeedLibraries` restores those three DLLs while leaving Notch HUD backups intact. `GameFiles.applyNotchHUD` then applies or restores the Notch HUD layout according to `enableNotchHUD` and display notch detection.
7. Ensure Wine engine audio entitlements and optional macOS microphone permission, then start `Steam.exe -applaunch 333420` with `WINEESYNC=0` (and `DYLD_INSERT_LIBRARIES=libglfix.dylib`, `GLFIX_REMAP=2` when speed patches are enabled).
8. Poll until `cossacks.exe` is running (allowing up to 600 s normally, or up to 3600 s while Steam downloads a game update).
9. Once `cossacks.exe` is running, start `dismiss-dialog.exe` inside the prefix (presses OK on the game's informational startup box), then watch `cossacks.exe` until exit (`finishSession`): re-apply `ProfileTuner` (for any profile created during the session), shut down Steam gracefully (Cloud sync, making sure no Wine process is left) if `settings.quitSteamAfterGame` is enabled, classify the session duration and `game-session.log` tail via `LaunchOutcome.classify` for early crashes or access violation signatures (`00427A2B`), and reload `patchReport`.

## Core Reliability Subsystems

### Mode Snapping & Ultrawide Fallback (`DisplayModes.snap`)
Cossacks 3 requires screen resolutions that Windows can enumerate via `EnumDisplaySettings`. `DisplayModes.snap` takes the target resolution calculated for the user's selected preset and snaps it to the largest valid mode matching the monitor's aspect ratio within the planned pixel budget. If no smaller same-aspect mode fits the budget:
- When smaller modes of the monitor's aspect ratio exist (or the planned budget is not smaller than `current`), it chooses the smallest same-aspect mode.
- On displays where no smaller modes of the monitor's own aspect ratio exist and the user selected a lower preset than `current` (such as a 21:9 or 32:9 ultrawide whose lower modes are 16:9/16:10), it falls back to the largest enumerable mode within the planned pixel budget (preferring the closest aspect ratio on ties), or the smallest enumerable mode if none fits.

### Lossless Delphi Profile Encoding (`ProfileTuner.swift`)
Cossacks 3 stores user preferences in 32-bit Delphi ANSI format (`profile.cfg`). Standard UTF-8 decoding can corrupt or strip non-ASCII characters found in Turkish, Cyrillic, or Eastern European player names. `ProfileTuner` reads and writes `profile.cfg` using byte-preserving `ISO-Latin-1` (`.isoLatin1`), altering only the ASCII digits of the resolution parameters while keeping all multi-byte player names and game settings intact.

### Startup language (`StartupLanguage.swift`)
The game saves the language and font list for its next start in `Documents/cossacks/resource.lib`. With Turkish + `font1254.lib` (reproduced on an M3, macOS 27.3) or Ukrainian + `font1251.lib` (reported in issue #1) it crashes at `0x00427A2B` inside `LoadFromStreamProject`, before any resolution is applied. Turkish + `font1252.lib` and English + `font1254.lib` both start, so it is the combination that fails; why is not known. For languages that have their own font list, Steppe writes `font1252.lib` to `resource.lib` and English to the active profile's `lang` before each launch. The game sees the mismatch after the project has loaded (`lang fixed` in its log), applies the language from `resource.lib` with its own font list, and corrects the profile. Czech, Polish and Russian take the same path but have not been tried in the game.

### Early-Crash Classification (`LaunchOutcome.swift`)
When the game exits, `SteppeController` passes runtime duration and log output to `LaunchOutcome.classify()`. Sessions ending under 15 seconds are inspected for fatal signatures (including `00427a2b`, `access violation`, and `unhandled page fault`). Instead of returning silently to a ready state, Steppe recognizes the failure and presents tailored recovery suggestions.

### Reference-Counted PBuffer Table Reclamation (`Native/glfix/pbemu.c`)
Because modern macOS lacks native CGL PBuffer support, `glfix` emulates PBuffers using per-context Framebuffer Objects (FBOs). Allocated PBuffers are registered in a global table (`g_pbs`). `pbemu.c` maintains reference counts (`refs`) and context associations (`Assoc`). When a PBuffer's reference count reaches zero and no context bindings remain, `gc_pb_locked()` reclaims the slot and compacts the table, preventing resource exhaustion (`MAXPB = 4096`) during extended gameplay.

## Process identification

Wine rewrites the title and hides the environment of its child processes, so "which processes belong to Steppe's Wine?" is answered with `proc_pidpath`: a process counts if its executable lives inside Steppe's engine bundle. Other Wine installs (CrossOver, Whisky, …) are never touched.

## Privacy by construction

- The prefix has no `Z:` drive, `mountmgr` is disabled and user folders are plain directories.
- The Windows user is named `steppe` for new prefixes.
- Logs and diagnostics go through `Redaction` (home path, external volume names, user name, SteamID64, e‑mail, IPv4, token-like values).
- Nothing is uploaded anywhere.

## Why the first-run files exist

On a fresh install the game opens its configuration dialog and then crashes (access violation at `0x00427A2B`, inside Delphi's `TStringList.InsertItem`, while loading `font1254.lib`). It starts cleanly when `Documents/cossacks` already contains `hardware.info`, `video.info`, a default profile `Cossack` and one named profile. `GameBootstrap` writes exactly those text files (in the game's own format) when they are missing. `hardware.info` reports no optional OpenGL features, which keeps the game on the conservative rendering path that the OpenGL fixes were validated against.
