# TFT Helper — Domain Glossary

**Helper app** — A native macOS window that runs beside a windowed TFT client. Replaces the in-game planner. Never an overlay; never reads the game screen to make decisions.

**Collab (合作)** — A TFT Set 19 trait whose holders are a random group of 5–6 champions, re-rolled every game. No emblems. Breakpoints at 3 and 5.

**Collab group** — The specific set of champions holding Collab in the current game. Entered by the player at game start.

**Comp** — A target final board: champions, their positions, and item assignments.

**Match plan** — Per-game working state (current Collab group, held units, and pinned target comp/substitutes), distinct from a saved reusable **Comp** template.

**Team code** — A TFT team planner code copied by the user and pasted into the local database to import a **Comp** (no web comp scraping).

**Flex builder** — Given the current Collab group and the units the player holds, proposes boards that maximize active traits while favoring higher-cost units, and suggests **substitutes**.

**Substitute** — A unit that can replace a planned unit while keeping or improving trait activations (e.g., Leona for Dr. Mundo).

**Item recipe** — Which two components combine into a completed item.

**Build count** — How many of each component a comp's full item build needs.

**Item priority** — The order in which a comp's completed items should be made.

**Recording** — A capture of every game using the hardware encoder, with **stamps**.

**Stamp** — A timestamped marker on a recording (manual hotkey or automatic event).

**Sidecar** — The machine-readable JSON file paired with each **Recording**, holding match timestamps, LCU placement, `TFT-MATCH-V1` summary (final board, items, traits, `last_round`), and manual **Stamp** timestamps for post-game AI review.
