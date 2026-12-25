# Riot Third-Party Policy Findings for TFT Helper

Research for [Shir0o/tft-helper#2](https://github.com/Shir0o/tft-helper/issues/2) (context: personal-use native macOS SwiftUI window beside windowed TFT, Set 19, manual unit entry, no overlay, no screen/memory reading).

## Summary Classification

| Feature | Status | Key Condition / Boundary |
| --- | --- | --- |
| **User-triggered flex builder** (manual unit/Collab input, mid-game board & substitute suggestions) | **Gray** (safe if framed as manual planner; **Banned** if auto-reading game state or dictating a single play) | Must stay 100% manual (zero screen/memory/client reading) and present **multiple choices** with trait breakdowns rather than prescriptive *"play this now"* commands. |
| **Item recipe / build count / item priority display** | **Allowed** | Static pre-game reference data is explicitly permitted throughout a match. Manual component tracking is fine; automatic live inventory reading is not. |
| **Optional AI-generated advice layer** | **Gray** (**Allowed** post-game / pre-game; **Gray / High-Risk** live mid-game) | No blanket ban on AI/LLMs, but live mid-game coaching based on current game state conflicts with rules against *"drawing conclusions for you during gameplay"* and dynamic in-game suggestions. Safe for post-game VOD/match review or pre-game comp explanations. |
| **Comp stats / win rates** | **Allowed** (comp/item stats) / **Banned** (Augment & Legend win rates, live lobby scouting) | Aggregate comp/item stats are approved. Legend and Augment win rates are banned across all apps/sites; live opponent/lobby tracking during gameplay is banned. |
| **Recording the game window via ScreenCaptureKit** | **Allowed** | OS-level window capture (like OBS/QuickTime) for personal post-game VOD review is permitted. Must remain **write-only** (never feed live frames into OCR/vision to drive mid-game decisions). |

---

## Primary Riot Sources

1. **Riot Developer Portal — General Policies** (Last updated May 29, 2025): [`developer.riotgames.com/policies/general`](https://developer.riotgames.com/policies/general)
2. **Riot Developer Portal — Game-Specific & Teamfight Tactics Policy** (Game-Specific updated Aug 21, 2026): [`developer.riotgames.com/policies/game-specific`](https://developer.riotgames.com/policies/game-specific) → [`developer.riotgames.com/docs/tft#game-policy`](https://developer.riotgames.com/docs/tft#game-policy)
3. **Riot Developer Portal — League of Legends Policy** (shared Augments rule): [`developer.riotgames.com/docs/lol#game-policy`](https://developer.riotgames.com/docs/lol#game-policy)
4. **Riot Developer Portal — API Terms & Conditions**: [`developer.riotgames.com/terms`](https://developer.riotgames.com/terms)
5. **Riot Games Support — Third Party Applications** (Feb 10, 2025): [`support.riotgames.com/en-us/riot/events/third-party-applications`](https://support.riotgames.com/en-us/riot/events/third-party-applications)
6. **TFT Patch 13.14 Notes (Augment Data Policy)**: [`teamfighttactics.leagueoflegends.com/.../teamfight-tactics-patch-13-14-notes/`](https://teamfighttactics.leagueoflegends.com/en-us/news/game-updates/teamfight-tactics-patch-13-14-notes/)
7. **TFT Patch 14.23 Notes (Match History Augment Removal)**: [`teamfighttactics.leagueoflegends.com/.../teamfight-tactics-patch-14-23-notes/`](https://teamfighttactics.leagueoflegends.com/en-us/news/game-updates/teamfight-tactics-patch-14-23-notes/)
8. **Riot Legal / Legal Jibber Jabber**: [`riotgames.com/en/legal`](https://www.riotgames.com/en/legal)

---

## Feature-by-Feature Analysis

### 1. User-Triggered Flex Builder (Mid-Game Boards & Substitutes) — **Gray**

**Relevant rules:**
- **No dynamic game-state suggestions:** *"Products may not provide information that was not available prior to the game... An app cannot make suggestions based on the player's current game state as that information is dynamic and not readily available prior to the game start."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy))
- **No real-time prescriptions:** *"Issues arise when the recommendations adjust in real time based on the player's actions in game and give direct prescriptions of what to do."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy))
- **No bypassing skill tests or drawing conclusions in-game:** *"Products cannot bypass a skill test for the player. Skill tests can include the tracking of diverse information over a short period of time."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy)); *"Drawing conclusions for you during gameplay (ie we want to see you play the game first, then analyze and reflect later!)"* ([Riot Support: Third Party Applications](https://support.riotgames.com/en-us/riot/events/third-party-applications))
- **Multiple choices vs. removing decisions:** *"Products should not remove game decisions, but may highlight decisions that are important and give multiple choices to help players make good decisions."* ([General Policies — Game Integrity](https://developer.riotgames.com/policies/general), [TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy))

**Assessment:**
Because the flex builder takes the player's manually entered Collab group and held units mid-game and computes candidate boards/substitutes, it sits in a **gray area** under the literal wording of *"suggestions based on the player's current game state."* However, because it is **not** an overlay, **never** reads the game client/screen/memory, and replaces the in-game team planner via manual input, it behaves like an external manual team-builder / trait calculator rather than an automated live coach.

**Design guardrails (for #6):**
- Keep input 100% manual (no screen OCR, no memory reading, no client log parsing).
- Present **multiple valid board/substitute options** with trait/cost tradeoffs rather than a single prescriptive *"play this"* command.
- Avoid real-time action directives (*"buy X now"*, *"pivot now"*).

---

### 2. Item Recipe / Build Count / Item Priority Display — **Allowed**

**Relevant rules:**
- **Static pre-game data is explicitly allowed:** *"Having a static recommendation for a player pre-game is acceptable, even if that same recommendation is available to you the entire game."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy))
- **Approved use case:** *"Game overlays that provide static data that is available prior to the game."* ([TFT Game Policy — Use Cases](https://developer.riotgames.com/docs/tft#game-policy))
- **Item & comp recommendations affirmed:** Riot explicitly allows sites/apps to showcase *"the most popular comps, positioning guides, and item/Augment recommendations."* ([TFT Patch 13.14 Notes](https://teamfighttactics.leagueoflegends.com/en-us/news/game-updates/teamfight-tactics-patch-13-14-notes/))

**Assessment:**
Displaying item recipes, total component build counts for a target comp, and static item priority order is **clearly allowed**. If the app later tracks *held* components, keep it as a manual user toggle/counter rather than reading the in-game item bench automatically.

---

### 3. Optional AI-Generated Advice Layer — **Gray** (Context-Dependent)

**Relevant rules:**
- Riot's policies do not contain a blanket ban on AI or LLMs, but AI output is governed by the same **Game Integrity** and **TFT Policy** rules.
- **Post-game & pre-game learning is encouraged:** *"Products that help players improve their skills over time are encouraged. Pre-game best practices or post-game analysis are great spaces for this."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy))
- **Live in-game coaching is prohibited:** *"Apps and overlays during the game may not include any real-time data that would improve a player's performance immediately by altering player behavior, such as 'go here now' versus altering it upon reflection, learning and coaching the player game over game."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy)); *"Apps that dictate player decisions"* are listed under **Unapproved Use Cases** ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy)).

**Assessment:**
- **Post-game VOD/match analysis or pre-game comp explanation:** **Allowed** (aligned with Riot's explicit encouragement of post-game reflection and skill-building).
- **Live mid-game AI advice** (*"given my current board/gold/HP, what should I do?"*): **Gray / High-Risk** (effectively a real-time decision-making coach, which Riot explicitly discourages/prohibits during gameplay).

---

### 4. Comp Stats / Win Rates — **Allowed** (Comp/Item) / **Banned** (Augments, Legends, Live Scouting)

**Relevant rules:**
- **Aggregate stats allowed:** *"Aggregate player stats (no specific players)"* is an approved Production Key use case ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy)), and Patch 13.14 notes affirm *"most popular comps, positioning guides, and item/Augment recommendations"* ([TFT Patch 13.14 Notes](https://teamfighttactics.leagueoflegends.com/en-us/news/game-updates/teamfight-tactics-patch-13-14-notes/)).
- **Legend & Augment win rates banned:** *"Products cannot display win rates for Legends and Legend-based Augments. This applies to all websites, applications, and overlays."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy)). The LoL Policy similarly states *"Products cannot display win rates for Augments or Arena Mode items"* ([LoL Game Policy](https://developer.riotgames.com/docs/lol#game-policy)), and **Patch 14.23** removed Augments from end-of-game screens and Match History altogether ([TFT Patch 14.23 Notes](https://teamfighttactics.leagueoflegends.com/en-us/news/game-updates/teamfight-tactics-patch-14-23-notes/)).
- **Opponent/lobby tracking banned during gameplay:** *"Apps and Overlays during gameplay (including the loading screen) may not track your opponent's champions/plays or predict their next plays. This includes aggregate stats for both individual players and the lobby."* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy))

**Assessment:**
Static meta comp stats (average placement, top-4 rate, pick rate, item builds) are **Allowed**. Augment win rates, Legend win rates, and any live lobby/opponent scouting stats are **Banned**.

---

### 5. Recording the Game Window via ScreenCaptureKit — **Allowed**

**Relevant rules:**
- **No memory/client tampering:** Riot's enforcement targets tools that *"interact with the game in a nefarious way"* (memory reading, injection, skin hacks, botting) or *"expose information that's intentionally obfuscated"* ([Riot Support: Third Party Applications](https://support.riotgames.com/en-us/riot/events/third-party-applications); [API Terms](https://developer.riotgames.com/terms)).
- **Gameplay recording & post-game review:** Recording gameplay for personal use or content creation is permitted under Riot's [Legal Jibber Jabber](https://www.riotgames.com/en/legal), and TFT Policy explicitly encourages *"post-game analysis"* ([TFT Game Policy](https://developer.riotgames.com/docs/tft#game-policy)).

**Assessment:**
Using macOS `ScreenCaptureKit` + hardware encoding to record the windowed TFT client for personal VOD review and stamps is **Allowed**. It uses the standard OS compositor capture API (the same mechanism as OBS or QuickTime) without touching game memory or processes.

**Hard boundary:** Recording must remain **write-only for post-game review**. Feeding live `ScreenCaptureKit` frames into OCR/vision to detect shops, augments, or boards during a match would convert it into a prohibited real-time game-state reader.

---

## Note on Registration & Personal Use

Riot's [General Policies](https://developer.riotgames.com/policies/general) and [TFT Policy](https://developer.riotgames.com/docs/tft#game-policy) state: *"If your product serves players, you must register it with us regardless of whether or not your product uses official documented APIs."* For a **strictly personal, single-user** local app that does not serve other players and does not use a Production API key (relying on manual input / static Data Dragon assets, or at most a Personal/Development API key for personal projects), distribution/audit rules do not practically apply — though if you ever request a Riot API key or share the app, Developer Portal registration and the required legal boilerplate apply.
