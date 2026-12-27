# Releasing TFT Helper

The release pipeline ships macOS builds to GitHub Releases:

- `TFTHelper-macos.dmg` — drag-to-Applications installer image (`TFTHelper.app` + `/Applications` shortcut).
- `TFTHelper-macos.zip` — ZIP of `TFTHelper.app`, also used as the Sparkle update enclosure.
- `appcast.xml` — written once in-app updates are enabled, so existing installs can update themselves.

## How a release happens

1. Merge the work you want to ship to `main`, with [titles release-please can read](#pull-request-titles).
2. `.github/workflows/release-please.yml` opens a release pull request, or updates the open one. It
   sets the next version in `.release-please-manifest.json` and adds to `CHANGELOG.md`. Nothing is
   released yet.
3. Merge the release pull request when you want to release. That makes the `vMAJOR.MINOR.PATCH` tag
   and a draft GitHub Release, and calls `.github/workflows/release.yml`:
   - **Create the GitHub Release** — keeps the draft release and notes that release-please made.
     The build number is derived from the tag (`major*10000 + minor*100 + patch`, e.g. `v1.0.0` →
     `10000`) and is never stored in source.
   - **macOS** — runs `scripts/package_app.sh` with the tag's version, optionally signs and notarizes
     the app with a Developer ID certificate, builds `TFTHelper-macos.dmg` and `TFTHelper-macos.zip`,
     optionally signs the ZIP with the Sparkle key and writes `appcast.xml`, then attaches the
     artifacts and publishes the GitHub Release so `releases/latest/download/appcast.xml` never
     404s while the build is running.

If a build fails, open the failed run and choose **Re-run failed jobs**.

### One-time setting

release-please uses the built-in `GITHUB_TOKEN`, so it needs no secret. It does need
**Settings → Actions → General → Workflow permissions → Allow GitHub Actions to create and approve
pull requests** to be on. Without it, the Release Please run fails and no release pull request opens.

GitHub doesn't run CI by itself on a pull request opened with `GITHUB_TOKEN`. The release pull
request changes only `CHANGELOG.md` and `.release-please-manifest.json`, and CI has already run on
`main` for the rest.

### Pull request titles

`.github/workflows/pr-title-lint.yml` checks that each title starts with one of these, followed by a
lowercase subject, e.g. `fix: stop recording when the match ends`:

| Prefix | Effect |
| ------ | ------ |
| `feat:` | Minor version, listed under "Features" |
| `fix:`, `perf:`, `refactor:` | Patch version, listed under "Bug Fixes", "Performance" or "Refactoring" |
| `docs:`, `test:`, `build:`, `ci:`, `chore:`, `revert:` | Not listed, and no release |

A `!` before the colon, e.g. `feat!:`, makes it a major version.

### Releasing by hand

Pushing a tag still works:

```bash
git tag v1.0.0
git push origin v1.0.0
```

It must be `vMAJOR.MINOR.PATCH`; anything else fails the workflow before a build starts. The release
gets generated notes. Set the same version in `.release-please-manifest.json` afterwards, so the next
release pull request counts from it.

## Required GitHub secrets and variables

Under **Settings → Secrets and variables → Actions**. Everything is optional: without them the
release still builds an ad-hoc signed app and attaches the DMG/ZIP, but Gatekeeper will ask users
to right-click → Open on first launch and in-app updates stay off.

| Name | Kind | Purpose |
| ---- | ---- | ------- |
| `MACOS_CERTIFICATE_BASE64` | Secret | Base64 of the exported Developer ID Application `.p12`. Turns on Developer ID signing and notarization. |
| `MACOS_CERTIFICATE_PASSWORD` | Secret | Password for the `.p12`. |
| `MACOS_SIGNING_IDENTITY` | Secret (optional) | Exact `Developer ID Application: …` identity to use; otherwise the workflow picks the imported certificate. |
| `NOTARY_KEY_P8` | Secret | App Store Connect API key `.p8` (notarization route A). |
| `NOTARY_KEY_ID` | Secret | Key ID for the `.p8`. |
| `NOTARY_ISSUER_ID` | Secret | Issuer ID for the `.p8`. |
| `APPLE_ID` | Secret | Apple ID email (notarization route B). |
| `APPLE_APP_PASSWORD` | Secret | App-specific password for the Apple ID. |
| `APPLE_TEAM_ID` | Secret | 10-character Apple Developer Team ID. |
| `SPARKLE_PRIVATE_KEY` | Secret | EdDSA private key exported by Sparkle's `generate_keys -x`; signs the update ZIP. |
| `SPARKLE_PUBLIC_ED_KEY` | Variable | 44-character base64 Sparkle public key built into the app; turns on in-app updates. |

Signing/notarization uses either route A (`NOTARY_KEY_ID` + `NOTARY_KEY_P8` + `NOTARY_ISSUER_ID`)
or route B (`APPLE_ID` + `APPLE_APP_PASSWORD` + `APPLE_TEAM_ID`). If both are present, route A
wins. In-app updates only run when the signing certificate, `SPARKLE_PRIVATE_KEY`, and
`SPARKLE_PUBLIC_ED_KEY` are all set.

The workflow validates the secrets it needs, fails fast naming anything missing, never prints
secret values, and removes the throwaway keychain and temporary `.p12`/`.p8` files under
`if: always()`.

## macOS signing

You need a paid **Apple Developer Program** membership. The certificate must be **Developer ID
Application** — "Apple Development" and "Apple Distribution" certificates are for development
and the Mac App Store, not a DMG downloaded from GitHub.

### 1. Create the Developer ID Application certificate

Either Xcode:

1. Xcode → Settings → Accounts → select the team → **Manage Certificates…** → **+** →
   **Developer ID Application**.

Or the developer website:

1. Keychain Access → **Keychain Access** → **Certificate Assistant** → **Request a Certificate
   From a Certificate Authority…** → *Saved to disk* → save `CertificateSigningRequest.certSigningRequest`.
   Create the certificate from this Mac so the private key matches.
2. developer.apple.com/account → **Certificates, Identifiers & Profiles** → **Certificates** →
   **+** → **Developer ID Application** → choose the team → upload the CSR → **Download**.
3. Double-click the downloaded `.cer` to install it, pairing it with the private key.
4. Check it is there:

   ```bash
   security find-identity -v -p codesigning | grep "Developer ID Application"
   ```

5. Export it: Keychain Access → **My Certificates** → right-click the Developer ID Application
   certificate → **Export…** → save `DeveloperID.p12` with a password. The export must include the
   private key.

### 2. Pick a notarization credential

**Route A — App Store Connect API key (recommended for CI).**

1. appstoreconnect.apple.com → **Users and Access** → **Integrations** → **App Store Connect API**
   → **Team Keys**.
2. Note the **Issuer ID** shown above the key list.
3. **+** → name it `tft-helper-notary`, role **Developer** → **Generate**.
4. Download the `.p8` immediately (it can only be downloaded once) and note its **Key ID**.
5. Set the secrets:

   ```bash
   gh secret set NOTARY_KEY_P8 --repo Shir0o/tft-helper < AuthKey_XXXXXXXXXX.p8
   gh secret set NOTARY_KEY_ID --repo Shir0o/tft-helper --body "<10-character key id>"
   gh secret set NOTARY_ISSUER_ID --repo Shir0o/tft-helper --body "<issuer uuid>"
   ```

**Route B — Apple ID + app-specific password.**

1. appleid.apple.com → Sign-In and Security → **App-Specific Passwords** → create one named
   `tft-helper-ci`.
2. developer.apple.com/account → **Membership details** → *Team ID*.
3. Set the secrets:

   ```bash
   gh secret set APPLE_ID --repo Shir0o/tft-helper --body "<your Apple ID email>"
   gh secret set APPLE_APP_PASSWORD --repo Shir0o/tft-helper --body "<app-specific password>"
   gh secret set APPLE_TEAM_ID --repo Shir0o/tft-helper --body "<10-character team id>"
   ```

### 3. Add the certificate secrets

```bash
base64 -i DeveloperID.p12 | tr -d '\n' | \
  gh secret set MACOS_CERTIFICATE_BASE64 --repo Shir0o/tft-helper
gh secret set MACOS_CERTIFICATE_PASSWORD --repo Shir0o/tft-helper --body "<p12 password>"
```

`MACOS_SIGNING_IDENTITY` is optional and only needed to pin an exact identity string.

### What the signed release does

- Imports the `.p12` into a throwaway keychain (`$RUNNER_TEMP/signing.keychain-db`) and resolves
  the Developer ID Application identity.
- Re-signs inside-out with `--force --options runtime --timestamp`: Sparkle's `Autoupdate` (if
  present), `Updater.app` (if present), `Sparkle.framework`, then `dist/TFTHelper.app`. Sparkle's
  sandbox-only XPC services were already stripped when packaging.
- Verifies with `codesign --verify --deep --strict --verbose=2 dist/TFTHelper.app`.
- Zips the app and submits it to `xcrun notarytool submit … --wait`, then staples and validates
  the app.
- Builds `TFTHelper-macos.zip` and `TFTHelper-macos.dmg`, signs the DMG, and notarizes, staples,
  and validates the DMG.

### Checking the signature yourself

```bash
hdiutil attach TFTHelper-macos.dmg
codesign -dvvv /Volumes/TFT\ Helper/TFTHelper.app   # expect Authority=Developer ID Application: … and flags=…(runtime)
spctl --assess --type execute -vv /Volumes/TFT\ Helper/TFTHelper.app
xcrun stapler validate /Volumes/TFT\ Helper/TFTHelper.app
xcrun stapler validate TFTHelper-macos.dmg
```

## In-app updates on the Mac

The app updates itself with [Sparkle 2](https://sparkle-project.org). It reads
`https://github.com/Shir0o/tft-helper/releases/latest/download/appcast.xml`, downloads a newer
release's `TFTHelper-macos.zip`, and installs it. Use **TFT Helper → 檢查更新…** or
**檢查更新…** in the menu bar menu to check right away.

Each update is signed twice: by the Developer ID certificate and by a Sparkle EdDSA key whose
public half is built into the app (`SUPublicEDKey`). Local and ad-hoc builds have no public key,
so the updater is disabled there.

### One-time Sparkle key setup

On the Mac, with the GitHub CLI signed in:

1. Download `Sparkle-2.10.1.tar.xz` from the
   [Sparkle releases](https://github.com/sparkle-project/Sparkle/releases) and unpack it.
2. Generate the key pair under the `tft-helper` account so it does not collide with other apps'
   Sparkle keys in your login Keychain:

   ```bash
   ./bin/generate_keys --account tft-helper
   ```

   `./bin/generate_keys --account tft-helper -p` prints just the public key (44 characters,
   ending in `=`). The private key stays in your login Keychain, which is its backup.
3. Give the workflow both halves:

   ```bash
   gh variable set SPARKLE_PUBLIC_ED_KEY -R Shir0o/tft-helper \
     --body "$(./bin/generate_keys --account tft-helper -p)"
   ./bin/generate_keys --account tft-helper -x sparkle-private-key.txt
   gh secret set SPARKLE_PRIVATE_KEY -R Shir0o/tft-helper < sparkle-private-key.txt
   rm sparkle-private-key.txt
   ```

The next signed release builds the public key into the app and attaches `appcast.xml`. Install
that release from the DMG once; from then on the app updates itself.

Keep the key in the Keychain. An app built with one key accepts updates signed only with that key,
so a new key means installing from the DMG once more.

### What the release does

- `Validate Sparkle public key` checks that `SPARKLE_PUBLIC_ED_KEY` is 44-character base64 and
  passes it to `scripts/package_app.sh`, which writes it into `Info.plist` as `SUPublicEDKey`
  along with `SUFeedURL` and `SUEnableAutomaticChecks`.
- `Sign the app` strips Sparkle's XPC services during packaging and signs Sparkle inside-out before
  the outer app.
- `Sign the update and write the appcast` downloads Sparkle's tools (pinned by version and
  SHA-256), signs `TFTHelper-macos.zip` with `sign_update --ed-key-file -`, and writes a one-item
  `appcast.xml` with `sparkle:minimumSystemVersion` `14.0`, the version/build number, release notes
  link, and enclosure URL.

None of the updater steps run unless the signing certificate, `SPARKLE_PRIVATE_KEY`, and
`SPARKLE_PUBLIC_ED_KEY` are all set.

## Packaging locally

`scripts/package_app.sh` builds with `swift build -c release --arch arm64` and packages
`dist/TFTHelper.app`. It supports:

- `VERSION_NAME` (default `1.0.0`), `VERSION_CODE` (default `1`)
- `SPARKLE_PUBLIC_ED_KEY` (default empty; when set, baked into `Info.plist`)
- `SKIP_ADHOC_SIGN` (default `0`; set to `1` when CI will Developer ID sign afterward)
- `SKIP_ZIP` (default `0`; set to `1` to skip `dist/TFTHelper.app.zip`)

## Notes and limitations

- **Tags are data.** The tag reaches shell steps through `TAG`/`VERSION_*` environment variables
  and is validated as `vMAJOR.MINOR.PATCH` before use.
- **Pre-release tags** (`-rc`, `-beta`) are not special-cased yet; don't tag them.
