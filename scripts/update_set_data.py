#!/usr/bin/env python3
"""Fetch Riot Data Dragon TFT metadata and validate the bundled Set 19 JSON.

Usage:
    python3 scripts/update_set_data.py
    python3 scripts/update_set_data.py --version 16.24.1
    python3 scripts/update_set_data.py --latest

The script is intentionally read-only with respect to Riot's meta-game data:
Data Dragon only supplies champion/item/trait IDs, names, costs, and icons.
Traits/recipes/comp priorities remain locally curated in set19.json.
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.request
from itertools import combinations_with_replacement
from pathlib import Path

DEFAULT_VERSION = "16.24.1"
DEFAULT_SET_FILE = (
    Path(__file__).resolve().parent.parent
    / "Sources"
    / "TFTHelperCore"
    / "Resources"
    / "set19.json"
)
DDRAGON_BASE = "https://ddragon.leagueoflegends.com"
USER_AGENT = "tft-helper-set-validator/1.0"


def fetch_json(url: str) -> dict:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def latest_version() -> str:
    versions = fetch_json(f"{DDRAGON_BASE}/api/versions.json")
    if not versions:
        raise RuntimeError("Data Dragon returned an empty versions list")
    return versions[0]


def validate_set_data(set_data: dict, version: str, champions: dict, traits: dict, items: dict) -> list[str]:
    errors: list[str] = []

    if set_data.get("setNumber") != 19:
        errors.append(f"Expected setNumber 19, got {set_data.get('setNumber')!r}")
    if not set_data.get("name"):
        errors.append("Missing set name")

    set_champions = set_data.get("champions", [])
    set_traits = set_data.get("traits", [])
    components = set_data.get("components", [])
    recipes = set_data.get("items", [])

    # Traits first so champion trait references can be checked.
    seen_trait_ids: set[str] = set()
    known_trait_names: set[str] = set()
    for trait in set_traits:
        tid = trait.get("id")
        name = trait.get("name")
        breakpoints = trait.get("breakpoints")
        if not tid or tid in seen_trait_ids:
            errors.append(f"Missing or duplicate trait id: {tid!r}")
            continue
        seen_trait_ids.add(tid)
        if tid not in traits:
            errors.append(f"Trait id {tid!r} is not present in Data Dragon {version} tft-trait.json")
        else:
            dd_name = traits[tid].get("name")
            if name != dd_name:
                errors.append(f"Trait {tid} name {name!r} != Data Dragon {dd_name!r}")
        if not isinstance(name, str) or not name:
            errors.append(f"Trait {tid} has no name")
        else:
            known_trait_names.add(name)
        if (
            not isinstance(breakpoints, list)
            or not breakpoints
            or any(not isinstance(bp, int) or bp < 1 for bp in breakpoints)
            or breakpoints != sorted(set(breakpoints))
        ):
            errors.append(f"Trait {tid} has invalid breakpoints: {breakpoints!r}")

    # Required verified Set 19 traits and breakpoints.
    expected_breakpoints = {
        "Collab": [3, 5],
        "Manager": [2],
        "Bodyguard": [2, 4],
        "K/DA": [3, 5, 7],
        "Heartsteel": [3, 5, 7],
        "Record Mogul": [1],
    }
    traits_by_name = {t.get("name"): t for t in set_traits}
    for name, expected in expected_breakpoints.items():
        actual = traits_by_name.get(name, {}).get("breakpoints")
        if actual != expected:
            errors.append(f"Trait {name} breakpoints {actual!r} != expected {expected!r}")

    missing_dd_traits = {t.get("name") for t in traits.values()} - known_trait_names
    if missing_dd_traits:
        errors.append(f"Data Dragon traits missing from set data: {sorted(missing_dd_traits)}")

    # Champions.
    seen_champion_ids: set[str] = set()
    champions_by_name: dict[str, dict] = {}
    for champion in set_champions:
        cid = champion.get("id")
        name = champion.get("name")
        cost = champion.get("cost")
        champ_traits = champion.get("traits")
        if not cid or cid in seen_champion_ids:
            errors.append(f"Missing or duplicate champion id: {cid!r}")
            continue
        seen_champion_ids.add(cid)
        if cid not in champions:
            errors.append(f"Champion id {cid!r} is not present in Data Dragon {version} tft-champion.json")
        else:
            dd = champions[cid]
            if name != dd.get("name"):
                errors.append(f"Champion {cid} name {name!r} != Data Dragon {dd.get('name')!r}")
            dd_cost = dd.get("cost", dd.get("tier"))
            if cost != dd_cost:
                errors.append(f"Champion {cid} cost {cost!r} != Data Dragon {dd_cost!r}")
        if not isinstance(cost, int) or cost < 1:
            errors.append(f"Champion {cid} has invalid cost {cost!r}")
        if not isinstance(champ_traits, list) or not champ_traits:
            errors.append(f"Champion {cid} has no traits")
        else:
            for trait_name in champ_traits:
                if trait_name not in known_trait_names:
                    errors.append(f"Champion {cid} references unknown trait {trait_name!r}")
        if name:
            champions_by_name.setdefault(name, champion)

    for cid in ("DA_Leona19", "DA_DrMundo19", "DA_KSante19", "DA_Sona19"):
        if cid not in seen_champion_ids:
            errors.append(f"Verified Set 19 champion missing: {cid}")

    verified_traits = {
        "Leona": {"K/DA", "Bodyguard", "Manager"},
        "Dr. Mundo": {"Record Mogul", "Manager"},
        "K'Sante": {"Heartsteel", "Bodyguard"},
        "Sona": {"Collab", "Producer"},
    }
    for name, expected in verified_traits.items():
        champ = champions_by_name.get(name)
        if not champ:
            errors.append(f"Verified champion missing: {name}")
            continue
        actual = set(champ.get("traits", []))
        if actual != expected:
            errors.append(f"Verified champion {name} traits {sorted(actual)} != {sorted(expected)}")
        if name == "Sona" and not champ.get("isUnlockable"):
            errors.append("Sona must be marked isUnlockable")

    # Components and 36 completed recipes.
    component_ids = [c.get("id") for c in components]
    if len(component_ids) != 8 or len(set(component_ids)) != 8:
        errors.append(f"Expected 8 unique components, got {component_ids!r}")
    for component in components:
        cid = component.get("id")
        if cid not in items:
            errors.append(f"Component id {cid!r} is not present in Data Dragon {version} tft-item.json")
        elif (component.get("name") or "").lower() != (items[cid].get("name") or "").lower():
            errors.append(
                f"Component {cid} name {component.get('name')!r} != Data Dragon {items[cid].get('name')!r}"
            )

    if len(recipes) != 36:
        errors.append(f"Expected 36 completed item recipes, got {len(recipes)}")
    seen_pairs: set[tuple[str, ...]] = set()
    seen_item_ids: set[str] = set()
    for recipe in recipes:
        iid = recipe.get("id")
        if not iid or iid in seen_item_ids:
            errors.append(f"Missing or duplicate item id: {iid!r}")
            continue
        seen_item_ids.add(iid)
        if iid not in items:
            errors.append(f"Item id {iid!r} is not present in Data Dragon {version} tft-item.json")
        elif recipe.get("name") != items[iid].get("name"):
            errors.append(f"Item {iid} name {recipe.get('name')!r} != Data Dragon {items[iid].get('name')!r}")
        comps = recipe.get("components")
        if not isinstance(comps, list) or len(comps) != 2:
            errors.append(f"Item {iid} must have exactly 2 components, got {comps!r}")
            continue
        if any(comp not in component_ids for comp in comps):
            errors.append(f"Item {iid} uses unknown component(s): {comps!r}")
            continue
        pair = tuple(sorted(comps))
        if pair in seen_pairs:
            errors.append(f"Duplicate item recipe for component pair {pair}")
        seen_pairs.add(pair)

    expected_pairs = {
        tuple(sorted(pair))
        for pair in combinations_with_replacement(sorted(component_ids), 2)
    }
    missing_pairs = expected_pairs - seen_pairs
    extra_pairs = seen_pairs - expected_pairs
    if missing_pairs:
        errors.append(f"Missing component recipes: {sorted(missing_pairs)}")
    if extra_pairs:
        errors.append(f"Unexpected component recipes: {sorted(extra_pairs)}")

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default=None, help=f"Data Dragon version (default {DEFAULT_VERSION})")
    parser.add_argument("--latest", action="store_true", help="Resolve and use the latest Data Dragon version")
    parser.add_argument("--set-file", type=Path, default=DEFAULT_SET_FILE, help="Path to set19.json")
    args = parser.parse_args()

    version = args.version or DEFAULT_VERSION
    if args.latest:
        version = latest_version()

    print(f"Fetching Riot Data Dragon {version} TFT metadata...")
    champions_payload = fetch_json(f"{DDRAGON_BASE}/cdn/{version}/data/en_US/tft-champion.json")
    traits_payload = fetch_json(f"{DDRAGON_BASE}/cdn/{version}/data/en_US/tft-trait.json")
    items_payload = fetch_json(f"{DDRAGON_BASE}/cdn/{version}/data/en_US/tft-item.json")

    set_data = json.loads(args.set_file.read_text(encoding="utf-8"))
    errors = validate_set_data(
        set_data,
        version,
        champions_payload.get("data", {}),
        traits_payload.get("data", {}),
        items_payload.get("data", {}),
    )

    if errors:
        print(f"Validation failed with {len(errors)} error(s):", file=sys.stderr)
        for error in errors:
            print(f"  - {error}", file=sys.stderr)
        return 1

    print(
        "Validated set19.json: "
        f"{len(set_data.get('champions', []))} champions, "
        f"{len(set_data.get('traits', []))} traits, "
        f"{len(set_data.get('components', []))} components, "
        f"{len(set_data.get('items', []))} completed recipes."
    )
    print(f"Icon base: {DDRAGON_BASE}/cdn/{version}/img/tft-item/")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
