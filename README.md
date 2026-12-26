# tft-helper

A small native macOS app for Teamfight Tactics that does two things:

- **錄影 (recordings):** a lightweight local recorder for the game window, with timestamped markers.
- **羈絆組陣 (trait builder):** pick champions and see which Set 19 traits they activate. Placing them on the board is optional.

The interface is in Traditional Chinese and uses Riot's official Taiwan names.

## What it does and doesn't touch

- It records only the game window, through macOS screen capture. Files stay in `~/Movies/TFTHelper`.
- Automatic recording starts when macOS reports that the game app is open. The app can't tell TFT from other League modes this way, so automatic recording can be turned off in settings.
- It does not connect to the League client or to any Riot service. The only network access is the update check in signed release builds.
- The trait builder only counts what you enter. It gives no recommendations or in-game advice.

## Download and run

Download `TFTHelper-macos.dmg` (drag `TFTHelper.app` to Applications) or `TFTHelper-macos.zip` from the [latest GitHub Release](https://github.com/Shir0o/tft-helper/releases/latest). You can also grab `TFTHelper.app.zip` from the artifacts of a GitHub Actions run.

Signed and notarized releases open normally. Daily builds from `main` are ad-hoc signed, so if Gatekeeper blocks one, right-click `TFTHelper.app` → **Open** the first time. macOS asks for Screen Recording permission the first time you record.

## Automatic updates

Release builds include [Sparkle 2](https://sparkle-project.org) and check for updates from the release `appcast.xml`. Use **TFT Helper → 檢查更新…** or **檢查更新…** in the menu bar menu at any time. Auto-updates only run on builds that include the Sparkle public key (signed releases); local and ad-hoc builds leave the updater off.

See [RELEASING.md](RELEASING.md) for the tag-based release process, required GitHub secrets/variables, and Sparkle key setup.

## Development

```bash
swift test
```

```bash
bash scripts/package_app.sh
```

- `scripts/update_set_data.py` checks the bundled Set 19 data against Riot Data Dragon.
- `scripts/make_icon.py` rebuilds `assets/AppIcon.icns` from `assets/AppIcon.svg`.
- [CONTEXT.md](CONTEXT.md) is the glossary.

## Legal

TFT Helper isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games and all associated properties are trademarks or registered trademarks of Riot Games, Inc.
