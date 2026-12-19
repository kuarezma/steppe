# Releasing

## What is signed, and with what

| Thing | Signature | Why |
| --- | --- | --- |
| Update feed entries (`appcast.xml`) | **Sparkle EdDSA** key | Lets installed copies trust updates without Apple's help |
| `Steppe.app` | **ad hoc** (`codesign -s -`) | No Apple Developer ID certificate. Never sign public builds with a personal "Apple Development" certificate: its subject contains your e-mail address |
| Downloads | `SHA256SUMS.txt` | Users can verify the DMG |

Because the app is not notarized, first-time users need the *Open Anyway* step described in the README. Sparkle updates do not carry the quarantine flag, so they install without prompts. If the maintainers later enrol in the Apple Developer Program, set `CODESIGN_IDENTITY` and `NOTARY_PROFILE` (see the header of `Scripts/release.sh`); that path is optional and untested.

## The EdDSA key

The public key is committed (`Config/sparkle_public_key.txt`) and embedded in the app. The **private key must never be committed.** Create or export it with Sparkle's tool:

```bash
.build/artifacts/sparkle/Sparkle/bin/generate_keys        # creates the key in the login keychain, prints the public key
.build/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/secure/steppe-sparkle.key   # export a backup (keep it in a password manager)
```

If the private key is lost, installed copies can never be updated (they would have to download a new build), so back it up. To let GitHub Actions publish releases, store the exported key's contents as the repository secret `SPARKLE_PRIVATE_KEY`.

## The graphics library copy

Upstream ([Sikarugir-App/Template](https://github.com/Sikarugir-App/Template/releases)) keeps only its newest templates, so a pinned archive returns HTTP 404 within weeks. Steppe therefore keeps its own copy in a separate `runtime-<version>` release. When `template` in `RuntimeManifest.swift` changes:

1. Build the copy from the verified upstream archive. It must contain **only** `Contents/Frameworks`: the full template also includes Apple's D3DMetal, which must not be redistributed.

   ```bash
   /usr/bin/tar --options xz:compression-level=9 -cJf Steppe-frameworks-1.0.31.tar.xz --include='Template-1.0.31.app/Contents/Frameworks*' @Template-1.0.31.tar.xz
   ```

2. Put its SHA-256 and size in `templateMirror`, and add the previous template's SHA-256 to `supersededTemplateSHA256` if existing installs can keep it.
3. Upload it **before** releasing the app. `--latest=false` is essential: the update feed is read from the *latest* release.

   ```bash
   gh release create runtime-1.0.31 Steppe-frameworks-1.0.31.tar.xz --repo kuarezma/steppe --latest=false --title "Runtime libraries 1.0.31" --notes "Unmodified Contents/Frameworks from Sikarugir Template 1.0.31, used by Steppe when the original is no longer available."
   ```

Never delete a `runtime-*` release that a published Steppe version points to.

## Cutting a release

1. Update `CHANGELOG.md` and add `docs/release-notes/<version>.md`. `Scripts/build-app.sh` derives `CFBundleVersion` deterministically from semantic `VERSION` (`((MAJOR * 1000000 + MINOR * 1000 + PATCH) * 1000 + PRERELEASE_OFFSET)`, where pre-releases `-alpha*`/`-beta*`/`-rc*` use `< 999` and final releases use `999`, e.g. `0.2.0-rc1` -> `2000501`, `0.2.0` -> `2000999`), keeping Sparkle builds strictly monotonic without depending on CI run numbers or git commit counts.
2. Make sure `swift test`, `python3 Scripts/extract-strings.py --check`, `python3 Scripts/verify-appcast.py --selftest`, `make -C Native/glfix clean test`, `make -C Native/vorbis-fast clean test`, and `make -C Native/dialog-helper clean test` pass and that you have played a match on a clean install (`steppe-cli setup`, then Play).
3. **Locally:** `VERSION=0.2.0 Scripts/release.sh` (which also embeds release notes and verifies `appcast.xml` via `Scripts/verify-appcast.py`) and then the `gh release create …` command it prints.
   **Or with CI:** push a tag `v0.2.0`; `.github/workflows/release.yml` runs all tests, signs the feed, verifies `appcast.xml`, uploads a draft release, verifies every asset, and publishes atomically.
4. Install the previous release, then use *Check for Updates…* to confirm that the update path works.

The app looks for updates at `https://github.com/kuarezma/steppe/releases/latest/download/appcast.xml`, so every release must upload `appcast.xml` as an asset.
