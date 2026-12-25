# Live TFT Game Data on macOS (No Memory or Screen Reading)

Research for [Shir0o/tft-helper#4](https://github.com/Shir0o/tft-helper/issues/4) (blocking [#8](https://github.com/Shir0o/tft-helper/issues/8)).

## Summary Matrix

| Data / Event | Port 2999 (Live Client Data API) | LCU API (`lockfile`) | `TFT-MATCH-V1` (Web API) | `SPECTATOR-TFT-V5` (Web API) |
| --- | --- | --- | --- | --- |
| **Game start** | Yes (`GameStart` event / `gameTime` > 0) | Yes (`gameflow-phase` → `InProgress`) | Post-game only (`game_datetime`) | Yes (`gameStartTime`, polled) |
| **Game end / client exit** | Partial (`GameEnd` if staying to end; connection drops on early exit) | Yes (`InProgress` → `PreEndOfGame` / `EndOfGame` / `None`) | Post-game only (after entire lobby finishes) | No (disappears when lobby ends) |
| **Confirm mode is TFT** | Yes (`gameData.gameMode == "TFT"`, `mapNumber == 22`) | Yes (`/lol-gameflow/v1/session` queue/gameMode) | Yes (`tft_game_type`, `tft_set_number`) | Yes (`gameMode` / queue) |
| **Stage / round** | **No** | **No** | Post-game only (`last_round` integer) | **No** |
| **Player HP** | **No** (LoL schema; not Tactician HP) | **No** | **No** | **No** |
| **Placement (1–8)** | **No** | Post-game (`PreEndOfGame` / `EndOfGame` via `tft-eog-stats`) | Post-game (`placement` 1–8) | **No** |
| **Live board / bench / gold / augments** | **No** (`currentGold` is buggy/unscaled) | **No** | Post-game (`units`, `traits`, `augments`) | **No** |
| **Works on macOS** | Yes | Yes | Yes (HTTP) | Yes (HTTP) |

**Bottom line:** Without memory reading or screen reading, **no API on macOS provides live TFT stage/round or live Tactician HP** during a match. However, **auto start/stop recording** and **elapsed-time stamps** (`gameTime` in seconds) work reliably via the local LCU API + Port 2999, and **final placement / `last_round` / board metadata** can be attached post-game via LCU (`tft-eog-stats`) or `TFT-MATCH-V1`.

---

## 1. Live Client Data API (Port 2999)

- **Endpoint:** `https://127.0.0.1:2999/liveclientdata/allgamedata` (and sub-endpoints `/gamestats`, `/activeplayer`, `/playerlist`, `/eventdata`).
- **macOS support & TLS:** Runs inside the League of Legends game client binary on macOS as well as Windows whenever a match is active. Uses a self-signed certificate (`riotgames.pem` from the Riot Developer Portal); local clients must trust `riotgames.pem` or explicitly allow the local self-signed cert for `127.0.0.1:2999` ([Riot Game Client API docs](https://developer.riotgames.com/docs/lol#game-client-api)).
- **TFT support status:** **Unofficial / unsupported.** Riot documents the Live Client Data API for League of Legends, not TFT ([RiotGames/developer-relations#865](https://github.com/RiotGames/developer-relations/issues/865)). Because TFT shares the underlying LoL game engine, port 2999 responds, but returns a recycled LoL schema ([RiotGames/developer-relations#373](https://github.com/RiotGames/developer-relations/issues/373)).
- **What actually works in TFT:**
  - `/liveclientdata/gamestats`: Reports `gameMode: "TFT"`, `mapName: "Map22"`, `mapNumber: 22`, and `gameTime` (elapsed match seconds as a float). Useful for confirming a live TFT match is running and computing exact elapsed timestamps (`gameTime`) for manual or hotkey recording stamps.
  - `/liveclientdata/eventdata`: Emits `GameStart` (`EventTime: 0.0`). Emits `GameEnd` only if the client remains connected until match end; if the player is eliminated and clicks "Exit Now", the game binary terminates and port 2999 immediately stops responding.
- **What does NOT work in TFT:**
  - **Stage / round:** Not exposed.
  - **Tactician HP / placement:** Not exposed.
  - **Gold / board / shop / augments:** `activeplayer.currentGold` reports unscaled/buggy values from LoL's gold tick logic; `championName`, `runes`, and `scores` are empty/zeroed.

---

## 2. League Client Update (LCU) API (`lockfile`)

- **How it works on macOS:** The out-of-game `LeagueClient` process (Chromium Embedded Framework) hosts a local HTTPS + WebSocket server on a dynamic port. Credentials are written on startup to the `lockfile` inside the macOS app bundle:
  - Typical path: `/Applications/League of Legends.app/Contents/LoL/lockfile`
  - Format: `processName:PID:port:password:protocol` (HTTP Basic Auth with username `riot` and the `password` field).
  - Community docs ([Hextechdocs](https://hextechdocs.dev/)) note that if the bundle path varies, apps can alternatively read `--app-port=` and `--remoting-auth-token=` from the running `LeagueClientUx` / `LeagueClient` process arguments.
- **What it exposes for TFT:**
  - `GET /lol-gameflow/v1/gameflow-phase` (and WebSocket subscription): Transitions through `None` → `Lobby` → `Matchmaking` → `ReadyCheck` → `InProgress` → `PreEndOfGame` → `EndOfGame`. This is the cleanest signal for **auto-starting** (`→ InProgress`) and **auto-stopping** (`InProgress → PreEndOfGame/EndOfGame/None`) a recording.
  - `GET /lol-gameflow/v1/session`: Confirms the active queue/mode (`gameData.queue.gameMode == "TFT"`, `gameData.gameId`) so the helper does not record Summoner's Rift or ARAM games.
  - `GET /lol-end-of-game/v1/tft-eog-stats` (community-documented LCU endpoint, e.g., [kebs.dev LCU docs](https://kebs.dev/)): Available during `PreEndOfGame` / `EndOfGame`, returning `gameId`, final **placement (1–8)**, PUUIDs, and end-of-game board/traits/augments immediately when the player exits the match.
- **What it does NOT expose:** Live in-game stage/round or Tactician HP during `InProgress` (the LCU is the lobby client, separate from the game engine).

### Riot Policy on LCU

- **Unsupported & unguaranteed:** Riot Developer Relations explicitly states that the LCU API is **not officially supported**; endpoints are undocumented by Riot and can change or break without notice ([Riot Developer Portal](https://developer.riotgames.com/), [Hextechdocs](https://hextechdocs.dev/)).
- **Policy constraints:** Apps using LCU must still obey Riot's General & Game-Specific Developer Policies (no unfair competitive advantage, no automation of gameplay/ready-check/actions, no hidden info). Riot also restricts LCU usage in certain regions (e.g., Korea) and requires using official Web APIs when equivalent data exists there. For a **personal-read-only** macOS tool that only observes `gameflow-phase`, `session`, and `tft-eog-stats` to start/stop local screen recording, it does not automate gameplay or surface hidden info, though it remains "use at your own risk" without official support.

---

## 3. Riot Web API (`TFT-MATCH-V1` and `SPECTATOR-TFT-V5`)

Note: Ticket #4 mentions "Riot Match-V5"; `match-v5` is for League of Legends. The TFT equivalent is **`TFT-MATCH-V1`** ([Riot Developer Portal — TFT-MATCH-V1](https://developer.riotgames.com/apis#tft-match-v1)).

- **`TFT-MATCH-V1`** (`GET /tft/match/v1/matches/by-puuid/{puuid}/ids` and `/tft/match/v1/matches/{matchId}`):
  - **Timing:** Post-game only, and **only available after the entire 8-player lobby finishes**. If you finish 8th, the match record will not appear until 1st place finishes (often 15–25 minutes later).
  - **Data returned (`MatchDto` → `InfoDto` / `ParticipantDto`):**
    - `game_datetime`, `game_length`, `tft_set_number`, `tft_game_type`
    - Per participant: `placement` (1–8), `last_round` (absolute integer round counter, e.g., `5` for Stage 2-1, not a `"2-1"` string), `time_eliminated` (seconds), `level`, `players_eliminated`, `total_damage_to_players`, `augments`, `traits`, `units` (with `character_id`, `tier`, `itemNames`).
- **`SPECTATOR-TFT-V5`** (`GET /lol/spectator/tft/v5/active-games/by-puuid/{encryptedPUUID}`, [Riot Developer Portal](https://developer.riotgames.com/apis#spectator-tft-v5)):
  - Live Web API returning `gameId`, `gameStartTime`, `gameLength`, `gameMode`, and `participants`. Does **not** include live stage/round, Tactician HP, or live placement.
- **API Key constraint for personal use:**
  - **Development API Key:** Expires every **24 hours** (must be manually regenerated on the Developer Portal).
  - **Personal API Key:** Does **not** expire every 24 hours, intended for small personal tools, and requires submitting an application for review on the Riot Developer Portal ([Riot Developer Portal — App Types](https://developer.riotgames.com/)).

---

## 4. Note on Overwolf

Overwolf's Game Events Provider (GEP) for TFT (Game ID `28164`) is how Windows overlays get live stage/round, HP, and board state without OCR ([Overwolf TFT GEP](https://overwolf.github.io/)). **Overwolf does not support macOS**, so it is not available for this app.

---

## Implications for Recording & Stamps (#8)

1. **Auto start/stop:** Watch LCU `/lol-gameflow/v1/gameflow-phase` + `/lol-gameflow/v1/session` (filtered to `gameMode == "TFT"`), with Port 2999 `/liveclientdata/gamestats` (`gameMode == "TFT"`) as a lightweight fallback/confirmation signal. Stop recording when `gameflow-phase` leaves `InProgress` (or when port 2999 closes).
2. **Stamps:** Automatic round/HP stamps are **not** possible via APIs on macOS without screen reading. Stamps must be **manual hotkeys** (or manual UI clicks) anchored to elapsed recording time (or Port 2999 `gameTime`).
3. **Post-game metadata:** Attach `placement` immediately at `EndOfGame` via LCU `/lol-end-of-game/v1/tft-eog-stats` (no API key needed), or optionally enrich later via `TFT-MATCH-V1` (if a Personal API key is obtained) to get `last_round`, `time_eliminated`, `augments`, `traits`, and `units`.
