# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

### Fixed
- **Cossacks 3 crashed at `00427A2B` on every start after choosing Turkish or Ukrainian in the game's settings** ([#1](https://github.com/kuarezma/steppe/issues/1)): the game could not load that language together with its own font list while starting. Before each launch Steppe now selects the font list that starts, and the game switches to the right one by itself.

## [0.1.14]

### Fixed
- **Fresh installs failed with HTTP 404 at the graphics libraries step** ([#5](https://github.com/kuarezma/steppe/issues/5)): upstream deleted `Template-1.0.18`. Steppe now uses `Template-1.0.31` and falls back to its own checksum-pinned copy when upstream no longer has the file. Existing installs keep the libraries they have.

## [0.1.13]

### Fixed & Hardened
- **Process draining & Wine discovery (`ProcessKit`, `WinePatcher`)**:
  - Added bounded `outputDrainGrace` (`Accumulator` with `seal()` / `markEOF()`) in `ProcessRunner.run` so descendants such as `wineserver` keeping output pipes open cannot stall timeouts/cancellations or retain buffers.
  - Propagated `CancellationError` in `WinePatcher.sign` and matched canonical `realpath` paths under `/private` in `ProcessScanner.processesChecked`.
- **Lifecycle, Force Quit & uninstall safety (`SteppeController`)**:
  - Detached `shutDownSteam()` and `stopPrefix()` for cancelled and failed tasks so Steam/Wine cleanup finishes cleanly instead of aborting under caller cancellation.
  - Added `stopTask` (`isStopping` / `isBusy`) tracking for *Force Quit* to block concurrent launches and make `uninstall()` wait before touching disk, plus `openSteamTask`/`openSteamGeneration` gating so cancelling setup cannot launch Steam afterwards.
  - Guarded `loadSettingsIfNeeded()` with `!settingsLoaded`, preserved `.steppe.lock` if owned target deletion fails, and removed empty install roots atomically with `Darwin.rmdir`.
- **Data, downloads & native shims (`AppSettings`, `Diagnostics`, `ProfileTuner`, `Downloader`, `glfix`, `vorbis-fast`)**:
  - Switched `AppSettings.init(from:)` to independent per-field fallback decoding, capped `Diagnostics` log ingestion via tail-only `logTail` (`262 KiB`), skipped unreadable or unwritable `profile.cfg` profiles in `ProfileTuner.apply`, and discarded unpinned (`.part`/`.meta`) downloads across fresh starts and retries.
  - Added full pixel-store save/neutralize/restore (`tight_store_begin` / `tight_store_end` covering PBO bindings, alignment, row length, and skips) in `Native/glfix/pbemu.c` and `--retry 5 --retry-all-errors` in `Native/vorbis-fast/fetch-sources.sh`.

### Improvements & Verification
- **`GameProfile` isolation (`GameProfile`, `Paths`, `PrefixBuilder`, `WineEnvironment`)**:
  - Added `Integration` (`.cossacks3` / `.none`), `profilesSubpath`, optional `documentsSubpath`, `GameProfile.validated(...)` identity/path safety checks, multi-user `drive_c/users/*` save detection, and `.cossacks3`-gated injection in `WineEnvironment.game(settings:)`.
- **Hardware GL & privacy gates (`test_runner.py`, `verify-mac.sh`, `build-app.sh`, `ci.yml`, `docs/ACCEPTANCE.md`, `CONTRIBUTING.md`)**:
  - Added `STEPPE_REQUIRE_GL=1` failure enforcement when hardware OpenGL is unavailable, `Scripts/verify-mac.sh`, `docs/ACCEPTANCE.md`, binary-aware `grep -rla` privacy scanning across `dist/Steppe.app`, and expanded Swift/native coverage (`127` XCTest cases).

## [0.1.12]

### Fixed & Hardened
- **Process, download & logging resilience (`ProcessKit`, `Downloader`, `Logger`)**:
  - Redact `stderr` before `.suffix(400)` truncation in `ProcessFailure.nonZeroExit`; lock-protect pipe draining (`PipeDrain`) and process state (`ProcessState`) so task cancellation propagates `CancellationError` instead of misleading exit codes.
  - Synchronize `DownloadDelegate` with `NSLock` across attach/cancel/completion and guard non-positive `expectedContentLength` responses; add synchronous `Log.shared.detachAndFlush()` before uninstall cleanup.
- **Launch lifecycle, Steam & prefix safety (`SteppeController`, `GameFiles`, `SteamKit`, `WinePatcher`, `ProfileTuner`, `WineEnvironment`, `Diagnostics`, `GameProfile`)**:
  - Detect rapid game non-start (`SetupError.gameDidNotStart`) in `runPlay()`, show `.steamClosedReopen` when Steam closes after sign-in, and harden `forceStop()` / `attachToRunningGame()` recovery so the UI never stalls in `.playing`.
  - Cap `frames.ns.<pid>` logs by mtime, file count (`5`), and total size (`20 MB`); reset Steam download speed telemetry accurately on restart or lower byte counts; run pre-repair free-space checks (`16 GB` initial / `11 GB` after engine via `GameProfile`) before deleting repair markers.
  - Extend hash-guarded restores to audio DLLs (`ogg.dll`, `vorbis.dll`, `vorbisfile.dll`) and clear `patchLogFile` on restore; block `appmanifest` `installdir` path traversal; verify audio entitlements with `codesign --verify --strict`; insert missing `UseMultithreadedMode` cleanly inside the `Engine` block preserving LF/CRLF; run `dismiss-dialog.exe` and `list-modes.exe` under `WineEnvironment.tool()`; move `Diagnostics.export` off the main actor.
- **Native shims (`glfix`, `vorbis-fast`, `dialog-helper`)**:
  - Replace fixed global bone array in `pbemu.c` with a mutex-protected share-group-aware `BoneLocEntry` cache, save/restore `GL_PACK_ALIGNMENT` and `GL_READ_BUFFER` in `pb_CGLTexImagePBuffer`, guard cross-sharegroup FBO attachments, cache `GLFIX_BUSHTEST` with dynamic multi-match `patch_bush_shader` allocation, and call `dispatch_release` under MRC in `cmdfilter.m`.
  - Make `ambient` file bypass case-insensitive, enforce single-stream checks and bounded `OV_HOLE` retries (`16`), enforce full `channels * word` frame alignment in `ov_read`, and guard zero-length vectors in `fast_plane_dist_sse` (`vorbisfile_fast.c`); validate `GetClientRect` in `dismiss_dialog.c`.

### Improvements & Tests
- **UI, localization, CLI, scripts & docs (`Steppe`, `steppe-cli`, `Scripts`, `docs`)**:
  - Disable *Check for Updates…* while busy, remove duplicate folder-picker refreshes, add a missing-folder toast and zero/singular/plural restore messages (EN/TR), and filter `resolutionChoices` by height.
  - Validate per-command flags in `steppe-cli`; enforce non-overlapping prerelease `CFBundleVersion` offsets in `Scripts/build-app.sh` and exact filename matching in `Scripts/install.sh`; keep `README.md`, `README.tr.md`, `CONTRIBUTING.md`, and `docs/TROUBLESHOOTING.md` synced.
  - Expanded `AuditFixesTests` by 10 regression tests (104 XCTest cases total) and added native test coverage for share-group isolation, `GL_PACK_ALIGNMENT`, multi-match shader patching, and stereo/ambient `vorbis-fast` paths.

## [0.1.11]

### Added
- **Swift 6 strict concurrency & testability (`Package.swift`, `GameProfile`, `SteppeRuntime`)**:
  - Enabled Swift 6 language mode (`swiftLanguageModes: [.v6]`) across `SteppeCore`, `Steppe`, `steppe-cli`, and `SteppeCoreTests`.
  - Extracted `GameProfile` and the `SteppeRuntime` protocol, enabling deterministic mock-based lifecycle tests (`AuditFixesTests`, expanding the suite to 94 XCTest cases).
- **Real Ed25519 appcast verification & deterministic release builds (`Scripts/verify-appcast.py`, `Scripts/build-app.sh`)**:
  - Added cryptographic Ed25519 signature verification against `Config/sparkle_public_key.txt` (`cryptography` with `CryptoKit` fallback) and `--embed-release-notes` checks.
  - Switched `CFBundleVersion` generation to a monotonic semantic-version formula with pre-release support (`--prerelease` flag in `release.yml`).
- **CLI & maintenance improvements (`steppe-cli`, `SteppeController`)**:
  - Added `repair`, `disk status`, and `--help` support in `steppe-cli`, plus lock-aware `repair()`, `restoreOriginalGameFiles()`, and `uninstall()` cleanup in `SteppeController`.

### Security & Stability
- **Minimal app entitlements (`Config/Steppe.entitlements`)**: stripped unused `com.apple.security.cs.*` entitlements, retaining only `com.apple.security.device.audio-input`.
- **Lifecycle & race-condition hardening (`SteppeController`, `InstallLock`)**:
  - Guarded `refresh()`, `loadSettingsIfNeeded()`, and `reloadPatchReport()` with `operationGeneration` and path checks; moved `acquireLock` after external-volume validation; bounded Steam update polling (3600 s) with stalled sign-in hints and `Task.checkCancellation()`.
  - Deferred `dismiss-dialog.exe` startup until `cossacks.exe` is actually running so long Steam updates cannot exhaust its 600 s timeout before the game launches.
  - Separated `LockFailure.directoryError` from POSIX `errno` handling.
- **Privacy redaction & leak checks (`Redaction`, `Diagnostics`, `build-app.sh`)**:
  - Hardened IPv4 and `/Volumes/<volume>` redaction (including spaces, apostrophes, and end-of-line matches) as well as external volume names in `Diagnostics.sanitizedReport`.
  - Fixed `pipefail` + `grep -q` SIGPIPE handling in `Scripts/build-app.sh` `/Users/` host-path leak checks.
- **Native shim fixes (`glfix`, `vorbis-fast`, `dialog-helper`)**:
  - Interposed `CGLReleaseContext` alongside `CGLDestroyContext` in `pbemu.c` to reclaim PBuffer slots on context release.
  - Added `-mstackrealign`, full 25-export wrapping, and aligned `ov_raw_seek` frame-byte handling in `vorbisfile_fast.c`.
  - Updated `dismiss-dialog.exe` default timeout to 600 s and main-window stability dwell check to 10 s (`MAIN_WINDOW_STABLE_MS = 10000`).

## [0.1.10]

### Fixed
- Preserve custom resolution (`AppSettings.resolution(for:modes:)`): custom resolutions (such as `1600×900` on a notched built-in MacBook display) are now written directly to `profile.cfg` without being snapped to Windows `DisplayModes`, giving users full manual control over game dimensions.
- Skip redundant display-mode probe before launch (`SteppeController.runPlay`): `list-modes.exe` is no longer spawned before launching `cossacks.exe` when custom resolution is enabled, and cached `displayModes` are reused across launches unless the macOS display topology changes (`handleDisplayChange`), noticeably speeding up launch times.
- Startup environment diagnostics (`SteppeController.seedFirstRunFiles`): logs the selected Windows user folder, directory listing under `drive_c/users`, and `cossacks.ini` `UseMultithreadedMode` setting on startup to streamline troubleshooting and prefix analysis.

## [0.1.9]

### Fixed
- MacBook camera notch HUD layout (`GameFiles.applyNotchHUD`): splits the top 6-resource bar left and right of the camera notch at the very top edge (**Wood, Food, Stone** on the left; **Gold, Iron, Coal** on the right) while shifting the left-side status column (**Population/House icon and text**, **Idle Peasants**, **Idle Mines**, and **Scenario Objectives**) down onto the row directly below the left resource bar (`notchLeftDropY = 48`). This keeps the resource bar docked cleanly at the top edge beside the notch while completely preventing any overlap with the top-left population text.

## [0.1.8]

### Added
- In-app **Updates** section in *Settings* and quick **Check for Updates…** button on the Welcome and Ready screens: shows the current Steppe version and last update check timestamp, lets users check for updates with one click, toggle automatic update checks and automatic background update installation, and open GitHub release notes directly.

## [0.1.7]

### Fixed
- Refined MacBook camera notch HUD layout (`GameFiles.applyNotchHUD`): instead of splitting the top resource bar horizontally at `y = 0` (where the left half could overlap long localized Population strings such as Turkish `"18 üzerinden 0"` on 14″ MacBooks), Steppe now keeps **Population** (top-left) and **Game Menu** (top-right) in the auxiliary areas beside the notch and lowers the complete, unbroken 6-resource bar (`1159×58`) cleanly below the camera notch (`notchDropY = Max(46, round(GetViewerHeight * 0.042 / dpiscale))`), while leaving `data/hud/hud.mat`, windowed mode, and non-notched displays completely untouched.

## [0.1.6]

### Added
- Automatic MacBook camera notch HUD layout (`GameFiles.applyNotchHUD` & `DisplayInfo.hasNotch`): on MacBooks with a camera notch (`safeAreaInsets.top > 0`), the top resource bar (`ShowResourcePanel`) is automatically split around the notch — **Wood, Food, Stone** sit cleanly to the left of the notch and **Gold, Iron, Coal** sit to the right. Non-notched Macs, external monitors, and 16:10/16:9 display modes keep the original single-piece bar untouched, and `.steppe-orig` backups are automatically restored when switching to a non-notched display or running *Restore original game files*.

## [0.1.5]

### Added
- Early-crash detection (`LaunchOutcome`): detects rapid exits (< 15 seconds), classifies crash signatures (including Delphi `00427A2B` access violations), and surfaces actionable recovery hints on the Ready screen.
- Screen topology and wake detection: monitors display changes, clamshell transitions, and system wake events, re-querying display modes so game configurations never target detached screens.
- Resumable download resiliency: automatic retry and corruption recovery in engine and tool downloaders with exponential backoff and pinned SHA-256 hash checks.
- External volume protection: detects detached or unmounted drives (`0 bytes free`) and halts safely before write operations, preventing prefix corruption or phantom local directories.
- Comprehensive native test suites for `vorbis-fast` and `dialog-helper` in CI.

### Fixed
- Multi-monitor and ultrawide display mode snapping (`DisplayModes.snap`): falls back gracefully to standard aspect-ratio modes (including 16:9 on 21:9 ultrawide screens) within the preset pixel budget without triggering Delphi's `TStringList` crash.
- Lossless Delphi profile encoding (`ProfileTuner`): uses ISO-Latin-1 byte preservation when rewriting `profile.cfg`, protecting Cyrillic, Turkish, and extended 8-bit ANSI player names from UTF-8 corruption.
- OpenGL PBuffer emulation memory lifecycle (`pbemu.c`): reference-counted pbuffer table reclamation (`gc_pb_locked`) prevents table exhaustion (`MAXPB = 4096`) and memory leaks across prolonged play sessions.

### Documentation
- Fixed Markdown table syntax in compatibility matrix and added a verified multi-display Apple M3 report.
- Comprehensive troubleshooting guide covering macOS Sequoia (15+) Gatekeeper overrides, manual log inspection, external volume unmounts, and display crash recovery.
- Updated architectural documentation and contribution guides reflecting expanded test suites (75+ unit tests).

## [0.1.4]

### Fixed
- Crash at `00427A2B` (null write) with an external display: the resolution was planned for the screen Steppe's window was on, and could be a size Windows cannot list as a display mode. Steppe now asks Windows for its display modes before each launch (`list-modes.exe`), plans for the monitor the game runs on and writes only a listed mode. The custom-resolution picker offers those modes. ([#1](https://github.com/kuarezma/steppe/issues/1))

## [0.1.3]

### Fixed
- Microphone permission for Steam and voice chat on MacBooks: added `NSMicrophoneUsageDescription`, `com.apple.security.device.audio-input` entitlements (for both `Steppe.app` and the Wine engine binaries), proactive macOS TCC authorization before Steam starts, automatic TCC signature recovery after ad-hoc updates, and microphone permission controls in *Settings → Game*.

## [0.1.2]

### Added
- Language setting (Automatic, English, Türkçe) in Settings. English is the default unless macOS is set to Turkish.

## [0.1.1]

First release built by the automated release workflow; no functional changes.

## [0.1.0]

First public version.

### Added
- One-click installer for Cossacks 3 on Apple silicon: verified Wine engine, isolated Windows environment, Steam, game download through the user's own Steam account.
- Automatic graphics tuning for the current display (Performance, Balanced, Quality, Native presets).
- OpenGL fixes (`glfix`), audio cache (`vorbis-fast`), startup dialog helper and first-run files.
- English and Turkish interface; diagnostics export with personal data removed.
- In-app updates with Sparkle (EdDSA-signed).
