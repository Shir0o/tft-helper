# TFT Helper — Domain Glossary

**Helper app** — A native macOS app that runs beside a windowed TFT client. Never an overlay; never reads the game screen to make decisions; never connects to the TFT or League client; never contacts Riot while a match is on or being recorded. From TFT's log it takes only when a match starts and ends.

**Recording** — A local capture of the game window using the hardware encoder. The app's main feature.

**Sidecar** — The JSON file paired with each **Recording**: start and end times, duration, placement (set by hand, or filled in by a **Match result** if unset), whether it is starred, and the match result (`riotMatchSummary`) if there is one. Files from older versions can also hold `stamps`, marks made while recording; they are kept but not shown.

**Match result (戰績)** — The user's own result for a recorded game: placement, final board, active traits, level and last round. Optional and off by default. Looked up in Riot's official API (`account-v1`, `tft-match-v1`) only after the match is over. Never holds other players, augments or legends.

**Game key** — Identifies one game across its files: `gameId`, or the recording's own ID if it has none. All files with the same game key get the same match result.

**Breakpoint** — A unit count at which a trait activates or gets stronger.

**Comp (陣容)** — A team saved as a reference: champions with an optional hex, stars and items, an **Item priority**, a **Component priority**, recommended augments, an **Augment type priority**, and notes. Usually saved by Claude from a screenshot. It stays as saved and never follows the match being played.

**Summon** — A unit that a trait puts on the board instead of the shop: Rock's Infernal Idol (煉獄偶像) and Beach Pop's six instruments, such as Maracas (沙鈴). In a **Comp** it takes a hex like a champion.

**Item priority (裝備優先順序)** — The order in which a **Comp** wants its items made, each optionally for one champion.

**Component priority (散件優先順序)** — The order in which a **Comp** wants item components, each once, with how many it needs if known. The **Item priority** can also hold components, where the source mixes them with finished items.

**Alternative item (替代裝備)** — An item for a **Comp** to use instead of the usual ones, optionally for one champion and with when to take it.

**Early units (前期陣容), late units (後期加入), flex units (彈性替換)** — Champions of a **Comp** beside its board: the ones to open with, the ones who join at a high level, and the ones who can stand in for another. They have no positions, and who they replace is left open when the source doesn't say.

**Augment type priority (增幅裝置類型優先順序)** — The order in which a **Comp** wants types of augment: econ (經濟), items (裝備), combat (戰鬥) and emblem (徽章), as comp guides sort them. Fixed when saved, like the augments themselves; no win rates, and never a suggestion for the match being played.

**Unsure (看不清楚的地方)** — What Claude couldn't read clearly when it saved a **Comp**, shown until the user confirms it.

**Collab (合作)** — A TFT Set 19 trait whose holders are re-rolled every game, so a team saved in TFT's own planner goes out of date.

**Item icons** — Riot's official item art, downloaded once per patch from Data Dragon to `~/Library/Application Support/TFTHelper/ItemIcons` when a **Comp** is first opened, never while a match is on or being recorded. An item without one shows only its name. In a **Comp**'s notes, every champion and item named has its icon before it.

**MCP server** — The app's own program started by Claude with `--mcp`. Saves and reads **Comps** through files, and reaches nothing else.
