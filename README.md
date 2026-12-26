# tft-helper

Personal macOS helper app for Teamfight Tactics, replacing HexKey. Planning happens on the `wayfinder:map` issue.

See [CONTEXT.md](CONTEXT.md) for the domain glossary.

## Download & Run

Download `TFTHelper-macos.dmg` (drag `TFTHelper.app` to Applications) or `TFTHelper-macos.zip` from the [latest GitHub Release](https://github.com/Shir0o/tft-helper/releases/latest). You can also grab `TFTHelper.app.zip` from the artifacts of a GitHub Actions run.

Signed and notarized releases open normally. Daily builds from `main` are ad-hoc signed, so if Gatekeeper blocks one, right-click `TFTHelper.app` → **Open** the first time.

## Automatic updates

Release builds include [Sparkle 2](https://sparkle-project.org) and check for updates from the release `appcast.xml`. Use **TFT Helper → Check for Updates…** or **Check for Updates…** in the menu bar menu at any time. Auto-updates only run on builds that include the Sparkle public key (signed releases); local and ad-hoc builds leave the updater off.

See [RELEASING.md](RELEASING.md) for the tag-based release process, required GitHub secrets/variables, and Sparkle key setup.
