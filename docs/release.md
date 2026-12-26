# Releasing FastPad

## Current signing status

Releases are currently built as **universal binaries (`arm64` + `x86_64`) with ad-hoc signing** and are **not notarized** yet.

- Notarization is only required for apps distributed outside the Mac App Store (such as GitHub Releases or direct downloads) so Gatekeeper does not warn users.
- Until Apple Developer signing and notarization are enabled, macOS will warn when opening a build downloaded through a browser; users can allow it in **System Settings → Privacy & Security → Open Anyway**.
- Local builds remain single-architecture and ad-hoc signed by default (`scripts/build.sh`). Pass `UNIVERSAL=1` for a universal binary and `SIGN_IDENTITY="..."` when signing with a Developer ID certificate.

## Branching model

- `development` is the integration branch for normal feature and fix PRs.
- `main` holds released states only.
- Hotfixes branch from `main`, merge into `main`, and are then back-merged into `development`.

## Release checklist

When `development` is ready and CI is green (for example, releasing `0.3.0`, build `3`):

1. Create a short branch from `development` and bump `Resources/Info.plist`:

   ```bash
   git checkout development && git pull
   git checkout -b release/0.3.0
   ```

   - `CFBundleShortVersionString`: new semver version (e.g. `0.3.0`).
   - `CFBundleVersion`: strictly increasing integer build number (e.g. `3`).
   - Keep `LSMinimumSystemVersion` accurate; both the universal build target and `update.json`'s `minMacOS` are read from it.
2. Commit, push, open a PR into `development`, wait for CI, and merge.
3. Open a release PR from `development` into `main` (list the version, build, and summary of changes). Wait for CI and merge with **Create a merge commit** (do not squash).
4. Create and push an annotated tag on the merge commit of `main`:

   ```bash
   git checkout main && git pull
   git tag -a v0.3.0 -m "FastPad 0.3.0"
   git push origin v0.3.0
   ```

5. GitHub Actions (`.github/workflows/release.yml`) verifies the tag and `Info.plist`, runs `scripts/test.sh`, builds the universal app, verifies architectures and signature, packages `FastPad-X.Y.Z.zip`, `FastPad-X.Y.Z.dmg`, `SHA256SUMS`, and `update.json`, and publishes the GitHub Release.
6. For a dry/test release that does not affect `releases/latest/download/update.json`, push a prerelease tag such as `v0.3.0-rc.1`; it is published with `--prerelease`.
7. Download the release artifact through a browser and verify launch, version number, and basic editing.

## Upcoming: Developer ID signing and notarization

To enable notarization later (so downloaded builds open without Gatekeeper warnings):

1. Add an Apple Developer Program account, a **Developer ID Application** certificate, and an App Store Connect API key for `notarytool`.
2. Add repository/environment secrets in GitHub (`environment: release`):
   - `APPLE_CERTIFICATE_P12`
   - `APPLE_CERTIFICATE_PASSWORD`
   - `APPLE_TEAM_ID`
   - `APP_STORE_CONNECT_API_KEY_ID`
   - `APP_STORE_CONNECT_ISSUER_ID`
   - `APP_STORE_CONNECT_API_KEY_P8`
3. Update `.github/workflows/release.yml` to import the certificate into a temporary keychain (deleted in `always()`), pass `SIGN_IDENTITY` to `scripts/build.sh`, and run notarization in this exact order:
   - **ZIP**: create a temporary zip → `xcrun notarytool submit --wait` → `xcrun stapler staple build/FastPad.app` → repack the final `FastPad-X.Y.Z.zip` with `ditto`.
   - **DMG**: create the DMG → `codesign` the DMG → `xcrun notarytool submit --wait` → `xcrun stapler staple` the DMG.
4. Verify with `spctl -a -vv` on a clean machine before promoting the release.
