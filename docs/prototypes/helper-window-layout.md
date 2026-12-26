# Helper Window Layout Prototype

## 1. Menu Bar Extra (always-on, zero-window mode)

Allows running strictly as a background recorder with the helper window closed:

```text
[● REC 14:22]  (or ○ Idle)
 ├─ Drop Stamp (⌘⇧M)
 ├─ Open Helper Window
 └─ Quit
```

## 2. Separate Helper Window (~340 × 760 pt)

Sits beside windowed TFT; never an overlay.

```text
┌──────────────────────────────────────────┐
│ ● REC 14:22      [+ Stamp]   [⚙]        │  ← Persistent status bar
├──────────────────────────────────────────┤
│ [Recordings]  Comp & Items   Flex        │  ← Default tab = Recordings (P0)
├──────────────────────────────────────────┤
│  #2  Set19 · 34m · 3 stamps   ★ [Copy]  │  ← Copy .mp4+JSON path for Gemini skill
│  #5  Set19 · 29m · 1 stamp    ☆ [Copy]  │    + Reveal in Finder / Delete
│  #1  Set19 · 38m · 4 stamps   ★ [Copy]  │
│  ... (rolling 20-game cap)              │
├──────────────────────────────────────────┤
│ 14.2 GB / 20 games  │  LCU ●  API Key ●  │
└──────────────────────────────────────────┘
```

### `Recordings` tab (default / P0)
- Rolling 20-game list with placement badge (`#1`–`#8`), duration, stamp count, `★` keep toggle, and 1-click `Copy Path` / `Reveal in Finder` / `Delete` for the user's Gemini review skill.
- Footer showing disk usage, LCU connection status, and Riot Personal API key status, plus Settings (API key, hotkey, retention).

### `Comp & Items` tab (secondary)
- Pinned Comp dropdown + `Paste Team Code` button (local DB, no web scraping).
- **Priority Items** (ordered list with 2-component recipes).
- **Build Count** (static component totals, e.g., `Bow ×2 · Rod ×2 · Belt ×1`; interactive held-component tracking deferred out of v1).
- Collapsible **Item Recipe Matrix**.

### `Flex` tab (secondary)
- Manual per-game `Collab Units` picker (enter this game's 5–6 units) + `Level` stepper (default 8).
- 3-preset toggle: `Collab Max` | `High-Cost Flex` | `Balanced`.
- `Held Units` chips + collapsed `Emblems / Unlockables`.
- **Top 3–5 Boards** (1-click `Pin` to `Comp & Items`) + click any slot for **Substitutes** with exact trait deltas (e.g., `Leona (4g): +Manager 2, +Bodyguard 2`).

## 3. Patch / Set Data Updates
- Handled via a small repo update script that pulls Riot Data Dragon icons/IDs and validates the bundled local Set JSON (keeping the Mac app simple and offline).
