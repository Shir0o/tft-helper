# Legal Data Sources for TFT Set 19 (Prismatic Tour)

Research for [Shir0o/tft-helper#3](https://github.com/Shir0o/tft-helper/issues/3) (parent map: [#1](https://github.com/Shir0o/tft-helper/issues/1)).

## Summary Matrix

| Source | Covers | License / ToS | Format | Freshness | Integration Effort | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| **CommunityDragon** (`raw.communitydragon.org` / `explore.communitydragon.org`) | Legacy sets (up to Set 18); raw Unreal Set 19 assets | Riot **Legal Jibber Jabber** (non-commercial, no endorsement); acknowledged on Riot Dev Portal | JSON (`23.1 MiB` `en_us.json`), raw `.uexp`/`.png` | `latest` (`2026-12-16`), `pbe` (`2026-12-18`) — **Set 19 missing from `en_us.json`** | Very High today (Unreal `.uexp`), Low once `cdtb` updates | **Blocked for Set 19 today**; watch for `cdtb` Unreal support |
| **Riot Data Dragon** (`ddragon.leagueoflegends.com`) | Set 19 IDs, names, costs, icons (`94` champs, `50` traits, `170` items) | Official Riot CDN; Riot Dev Portal Policies & Legal Jibber Jabber | Versioned JSON + `.png` (`16.24.1`) | Per-patch (`16.24.1`) | Very Low | **Use for IDs, costs, & icons** (insufficient alone: no traits/recipes) |
| **Riot API** (`tft-match-v1`, `tft-league-v1`, `account-v1`) | Live match boards, traits, items, placements | Riot Developer Portal General & TFT Policies | REST JSON | Real-time | Medium (24h personal key expiry; `20 req/1s`, `100 req/2m`) | **Optional** for personal match history / post-game review |
| **Meta Sites** (MetaTFT, tactics.tools, TFTAcademy, Mobalytics) | Meta comps, item priority, curated guides | Proprietary ToS; automated scraping prohibited | HTML / private frontend APIs | Patch / daily | N/A (scraping prohibited) | **Do not scrape**; use manual/human-in-the-loop import |

---

## 1. CommunityDragon

- **Primary URLs checked**:
  - `https://raw.communitydragon.org/latest/cdragon/tft/en_us.json` (`HTTP 200`, `23.1 MiB`, `last-modified: Wed, 16 Dec 2026 03:54:22 GMT`)
  - `https://raw.communitydragon.org/pbe/cdragon/tft/en_us.json` (`HTTP 200`, `23.1 MiB`, `last-modified: Fri, 18 Dec 2026 22:00:18 GMT`)
  - `https://raw.communitydragon.org/latest/plugins/rcp-be-lol-game-data/global/default/v1/tftchampions-teamplanner.json` (`HTTP 200`, `64 KiB`)
  - `https://explore.communitydragon.org/tft/pbe/cdragon/export.json` (`pin: tft-pbe-windows-rls-19.1.0-6045507-339ECD6561FD00ED`)
- **License / ToS**: Operated under Riot Games' [Legal Jibber Jabber](https://www.riotgames.com/en/legal) policy (non-commercial community use, not endorsed by Riot). CommunityDragon notes it has been acknowledged via the Riot Developer Portal and non-malicious usage does not endanger developer API keys ([communitydragon.org](https://www.communitydragon.org/)).
- **Critical Finding — Set 19 Missing from `cdragon/tft/en_us.json`**:
  - Inspecting `latest/cdragon/tft/en_us.json`, `pbe/cdragon/tft/en_us.json`, and `16.24/cdragon/tft/en_us.json` shows `setData` only up to **`TFTSet18` (`Set10`)**. There are **0 occurrences** of `TFTSet19`, `DA_Leona19`, `DA_DrMundo19`, `Collab`, or `Prismatic Tour`.
  - Likewise, `v1/tftchampions-teamplanner.json` only contains `TFTSet17` and `TFTSet18`.
  - **Cause**: Riot migrated TFT to Unreal Engine (`DA_*19` data assets). The new Unreal explorer (`explore.communitydragon.org/tft/pbe/set_19/`) currently exports raw cooked assets (`.uexp`, `.ubulk`, `.binka`, `.png`, localization `.json`), not a parsed `en_us.json` with champion traits, trait breakpoints, item recipes, or the ~40 Collab groups.
  - Note: `cdragon/tft/en_us.json` still contains `4,231` legacy `items` entries (with `composition` arrays for standard recipes), which can seed standard component combinations, though Set 19-specific items/traits are absent.

## 2. Riot Data Dragon

- **Primary URLs checked**:
  - `https://ddragon.leagueoflegends.com/api/versions.json` (latest: `16.24.1`)
  - `https://ddragon.leagueoflegends.com/cdn/16.24.1/data/en_US/tft-champion.json` (`94` champions)
  - `https://ddragon.leagueoflegends.com/cdn/16.24.1/data/en_US/tft-trait.json` (`50` traits, including `DA_Collab19` `"Collab"`)
  - `https://ddragon.leagueoflegends.com/cdn/16.24.1/data/en_US/tft-item.json` (`170` items)
- **License / ToS**: Official Riot Games static CDN, governed by [Riot Developer Portal Policies](https://developer.riotgames.com/policies/general) and Legal Jibber Jabber. Permitted for personal and compliant third-party apps.
- **Format & Coverage**:
  - **Does** include Set 19 (`DA_Leona19` cost 4, `DA_DrMundo19` cost 5, `DA_KSante19` cost 3, `DA_Collab19`, etc.) and `.png` icon references.
  - **Critical Gap**: Data Dragon's TFT JSONs only include `id`, `name`, `tier`/`cost`, and `image`. They **omit** champion-to-trait mappings, trait breakpoints/descriptions, item `composition` recipes, and the Collab group pool.

## 3. Riot API (`tft-match-v1`, `tft-league-v1`, `account-v1`)

- **Primary Source**: [Riot Developer Portal](https://developer.riotgames.com/) (`tft-match-v1`, General & TFT Policies).
- **License / ToS**: Personal/Development API keys are permitted for personal projects and prototypes. TFT policy prohibits displaying win rates for Legends/Legend augments or providing real-time scouting/unfair-advantage overlays. A non-overlay personal helper app is compliant.
- **Rate Limits & Key Lifecycle**:
  - **Personal/Development Key**: **20 requests / 1 second** and **100 requests / 2 minutes** (enforced per routing region, e.g., `americas`, `asia`, `europe`).
  - **24-hour expiry**: Must be manually regenerated daily on the Developer Portal (unless approved for a Production Key, which is out of scope for a personal app).
  - HTTP `429` responses include a `Retry-After` header.
- **Usefulness**:
  - `GET /tft/match/v1/matches/by-puuid/{puuid}/ids` + `GET /tft/match/v1/matches/{matchId}` return each participant's final units, active traits, items, and placement.
  - Good for **on-demand personal match history / post-game review**, but 24h key expiry and 100 req/2m make continuous meta-comp aggregation impractical for a lightweight personal app.

## 4. Meta Sites (MetaTFT, tactics.tools, TFTAcademy, Mobalytics)

| Site | Public Data API? | `robots.txt` (checked `2026-12-25`) | Terms of Service / Scraping |
| --- | --- | --- | --- |
| **MetaTFT** (`metatft.com`) | No | `Disallow:` (empty) | Proprietary aggregated stats & Data Explorer; automated scraping/republication restricted by ToS ([metatft.com](https://www.metatft.com/terms)). |
| **tactics.tools** (`tactics.tools`) | No | `Disallow:` (empty) | Proprietary stats built on Riot API; automated harvesting/infrastructure burdening prohibited by Terms and Conditions. |
| **TFTAcademy** (`tftacademy.com`) | No | Disallows `/dashboard/`, `/_app/`, `/tools/tierlist_maker/*` | Curated tier lists & guides; ToS prohibits interfering/overloading or unauthorized reproduction of curated content. |
| **Mobalytics** (`mobalytics.gg`) | No (UI widgets only) | Explicitly `Disallow: /api/tft` | ToS prohibits automated scraping, crawling, or harvesting of compiled stats/guides ([mobalytics.gg/terms](https://www.mobalytics.gg/terms)). |

**Takeaway**: Do **not** automate scraping of any meta site. For a personal-use app, maintain a local comp/item-priority library via manual curation or paste/import from what you read in your browser.

---

## 5. Verified Set 19 Champion Traits (Spot Check)

Verified across Set 19 databases (Mobalytics, TFT.ninja, PivotTFT) and Data Dragon `16.24.1` IDs:

- **Leona** (`DA_Leona19`, 4-cost): **K/DA**, **Bodyguard**, **Manager**
- **Dr. Mundo** (`DA_DrMundo19`, 5-cost): **Record Mogul**, **Manager**
- **K'Sante** (`DA_KSante19`, 3-cost): **Heartsteel**, **Bodyguard**

---

## 6. Recommended Source Stack for v1

1. **Champion IDs, Names, Costs, & Icons**: **Riot Data Dragon** (`ddragon.leagueoflegends.com/cdn/<patch>/data/en_US/tft-*.json` + `.png` assets). Official, lightweight, already on Set 19 (`16.24.1`).
2. **Champion Traits, Breakpoints, Item Recipes, & ~40 Collab Groups**: **Bundled versioned local JSON** (`set19_static.json` in-repo, ~94 champs, ~50 traits, 36 core recipes, ~40 Collab groups) curated/verified once per set/patch—because Data Dragon omits traits/recipes and CommunityDragon's `cdragon/tft/en_us.json` is currently blocked at Set 18 due to Riot's Unreal migration. Keep an optional importer hook for `cdragon/tft/en_us.json` once `cdtb` adds Set 19 Unreal support.
3. **Meta Comps & Item Priority**: **Local user-curated JSON / paste-import** from TFTAcademy / MetaTFT / tactics.tools viewed in a browser (zero scraping, zero ToS risk, zero background CPU/RAM).
4. **Personal Match History (Optional / Post-Game)**: **Riot API (`tft-match-v1` + `account-v1`)** on-demand with a user-supplied 24h Personal Development Key.
