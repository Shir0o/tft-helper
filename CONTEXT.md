# TFT Helper — Domain Glossary

**Helper app** — A native macOS app that runs beside a windowed TFT client. Never an overlay; never reads the game screen to make decisions; never connects to the TFT or League client; never contacts Riot while a match is on or being recorded. From TFT's log it takes only when a match starts and ends.

**Recording** — A local capture of the game window using the hardware encoder, with **stamps**. The app's main feature.

**Stamp (標記)** — A timestamped marker on a recording, dropped by hand with a button or, while recording, the global hotkey.

**Sidecar** — The JSON file paired with each **Recording**: start and end times, duration, placement (set by hand, or filled in by a **Match result** if unset), stamps, whether it is starred, and the match result (`riotMatchSummary`) if there is one.

**Match result (戰績)** — The user's own result for a recorded game: placement, final board, active traits, level and last round. Optional and off by default. Looked up in Riot's official API (`account-v1`, `tft-match-v1`) only after the match is over. Never holds other players, augments or legends.

**Game key** — Identifies one game across its files: `gameId`, or the recording's own ID if it has none. All files with the same game key get the same match result.

**Trait builder (羈絆組陣)** — The tab where the player picks a **Team** and sees its trait counts. It counts; it does not recommend.

**Team** — The champions currently picked, up to the team size (人口, 1 to 10), with an optional hex for each.

**Collab (合作)** — A TFT Set 19 trait whose holders are a random group of champions, re-rolled every game. No emblems. Breakpoints at 3 and 5.

**Collab group (本局合作)** — The champions holding Collab in the current game, up to 6. Entered by the player.

**Emblem (徽章)** — An item that adds one to a trait's count. Entered by the player in the trait builder.

**Breakpoint** — A unit count at which a trait activates or gets stronger.
