# tft-helper

A small native macOS app for Teamfight Tactics that does two things:

- **錄影 (recordings):** records the game window locally with little load on the Mac.
- **陣容 (saved comps):** keeps comps as a reference, with positions, items, alternatives, early and late champions, item and component priority, and augments. [Claude can fill them in from a screenshot](#saved-comps).

To review a game with another tool, 拷貝路徑 copies the paths of its video and its data file (times, placement and result).

The interface is in Traditional Chinese and uses Riot's official Taiwan names.

## What it does and doesn't touch

- It records only the game window, through macOS screen capture. Files stay in `~/Movies/TFTHelper`.
- Automatic recording starts when a match starts and stops when you leave it. It can be turned off in settings.
  - **TFT's own app** (since patch 18.7) keeps the lobby and the match in one window, so the helper reads TFT's log on your Mac, `~/Library/Logs/TFT/TFT.log`, every 3 seconds while TFT is open. It looks only for the lines about joining and leaving a match, changes nothing, and keeps and sends nothing from the log.
  - **League of Legends** opens a separate app for each match, and macOS reports when that app opens and closes. The helper can't tell the League modes apart, so it records all of them.
- It never connects to the TFT or League client, and never contacts Riot while a match is on or a recording is being made.
- The first time you open a saved comp, it downloads Riot's item icons once per patch from [Data Dragon](https://developer.riotgames.com/docs/tft), Riot's public files for apps, and keeps them on your Mac. This sends nothing about you, and waits while a match is on or a recording is being made.
- Otherwise it contacts no Riot service by default. The only other network access is the update check in signed release builds.
- If you turn on [post-game results](#post-game-results-optional), it asks Riot's official API for your own match after the match is over.
- Saved comps stay as you saved them. They never change with the match being played, and the app gives no recommendations or in-game advice.
- It fetches nothing from comp sites.

## Saved comps

Give Claude on your Mac a screenshot of a comp and ask it to save it to TFT Helper. Claude reads the picture and saves the champions, their hexes, stars and items, which items to make and which components to take first, alternative items, the early board, who joins at level 9 or 10, who can be swapped in, the recommended augments and which types of augment (econ, items, combat or emblem) come first. What it couldn't read clearly is marked for you to check. In the app you can look at, edit and delete comps. Champions, items and components named in the notes have their icons.

**Connect Claude once**

- **Claude app:** in 陣容, press 連接 Claude (or 用 Claude 新增), then 加到 Claude, and install the extension Claude shows. It also works in the Claude app's Code tab.
- **Claude Code in Terminal:** press 拷貝指令 there and paste the command:

  ```bash
  claude mcp add --scope user tft-helper -- '/Applications/TFTHelper.app/Contents/MacOS/TFTHelperApp' --mcp
  ```

Keep TFT Helper in Applications: the connection starts it from there, and it keeps working after updates.

**How it works**

- Claude starts TFT Helper's own program with `--mcp`, a [Model Context Protocol](https://modelcontextprotocol.io) server over standard input and output. It opens no port and no window, and works whether or not the app is open.
- It can save, list and read comps and look up names. It can't delete, and it can't reach recordings, settings or the game.
- Units that a trait puts on the board count as champions here: Rock's Infernal Idol and Beach Pop's instruments.
- Champion and item names must match this set's. An unclear name is sent back to Claude to fix, so nothing is saved by guesswork. Augment names are kept as the source writes them, because the app has no list to check them against.
- Comps are JSON files in `~/Library/Application Support/TFTHelper/Comps`. Deleted ones go to the Trash.

## Post-game results (optional)

Off by default. When it is on, each recording of a TFT game gets your placement, final board with stars and items, active traits, level and last round.

To turn it on, open settings and enter your Riot ID (`name#tag`), your region and a personal API key from the [Riot Developer Portal](https://developer.riotgames.com). Development keys stop working after 24 hours, and the app then asks for a new one.

**What it contacts, and when**

- Two Riot API services, over HTTPS: `account-v1` (your Riot ID to your player ID) at `americas`, `asia` or `europe.api.riotgames.com`, and `tft-match-v1` (your recent TFT matches) at one of those or `sea.api.riotgames.com`. For Taiwan these are `asia` and `sea`.
- Only after a recording has been saved and you have left the match, or when you press 取得戰績. If a match or a recording starts, any request under way is cancelled and the lookup continues after that game.
- Results can take a while to appear, so the app tries up to five times over about 50 minutes, with at most 16 requests per game. It keeps trying only while the app is open; later, use the button.

**What it keeps**

- The key is stored in the macOS Keychain and sent only to Riot, in a request header. You can remove it in settings.
- Match data from Riot includes all players. The app reads your own entry, discards the rest and saves the result in the recording's JSON file.
- A placement you set by hand is never replaced.
- It shows no augments, no legends, no win rates and no advice.

A match is chosen by how much of it overlaps with the recording. If none does, as after a normal League game, nothing is added.

Ad-hoc builds have no lasting signature, so macOS may ask for access to the Keychain again after every update. If you refuse, enter the key again in settings.

## Download and run

Download `TFTHelper-macos.dmg` (drag `TFTHelper.app` to Applications) or `TFTHelper-macos.zip` from the [latest GitHub Release](https://github.com/Shir0o/tft-helper/releases/latest). You can also grab `TFTHelper.app.zip` from the artifacts of a GitHub Actions run.

Signed and notarized releases open normally. Daily builds from `main` are ad-hoc signed, so if Gatekeeper blocks one, right-click `TFTHelper.app` → **Open** the first time. macOS asks for Screen Recording permission the first time you record.

## Automatic updates

Release builds include [Sparkle 2](https://sparkle-project.org) and check for updates from the release `appcast.xml`. Use **TFT Helper → 檢查更新…** or **檢查更新…** in the menu bar menu at any time. Auto-updates only run on builds that include the Sparkle public key (signed releases); local and ad-hoc builds leave the updater off.

See [RELEASING.md](RELEASING.md) for the release process, required GitHub secrets/variables, and Sparkle key setup.

## Development

```bash
swift test
```

```bash
bash scripts/package_app.sh
```

- `scripts/check_mcp.py` checks the MCP server in a built app. It is for CI, because it saves sample comps.
- `scripts/update_set_data.py` checks the bundled Set 19 data against Riot Data Dragon.
- `scripts/make_icon.py` rebuilds `assets/AppIcon.icns` from `assets/AppIcon.svg`.
- [CONTEXT.md](CONTEXT.md) is the glossary.

## Legal

TFT Helper isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games and all associated properties are trademarks or registered trademarks of Riot Games, Inc.
