#!/usr/bin/env python3
"""Validate the bundled Set 19 JSON against official data, or refresh it.

Usage:
    python3 scripts/update_set_data.py
    python3 scripts/update_set_data.py --version 16.24.1
    python3 scripts/update_set_data.py --latest
    python3 scripts/update_set_data.py --write

Data Dragon (en_US and zh_TW) supplies champion and trait ids, names and costs;
item names come from it too, and show which traits have an emblem. Data Dragon has no
breakpoints or champion traits, so those come from the official TFT site of
Tencent, the game's publisher in China. --write copies them into set19.json;
without it the script only reports differences. Each champion
and trait must have its bundled .webp next to set19.json. Units that a trait summons
("summons") are kept by hand, because Data Dragon's champion list leaves them out.
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.request
from pathlib import Path

DEFAULT_VERSION = "16.24.1"
DEFAULT_SET_FILE = (
    Path(__file__).resolve().parent.parent
    / "Sources"
    / "TFTHelperCore"
    / "Resources"
    / "set19.json"
)
ITEMS_FILE = "items-zh-tw.json"
# Data Dragon leaves these in English; the game's own zh_TW text has them.
ITEM_NAME_FIXES = {"DA_IonicSpark": "離子星火", "DA_IonicSparkRadiant": "聖光離子星火"}
DDRAGON_BASE = "https://ddragon.leagueoflegends.com"
TENCENT_BASE = "https://game.gtimg.cn/images/lol/act/img/tft/js"
# In Data Dragon but on no champion: a leftover, and later stages of Seraphine's trait.
UNUSED_TRAITS = {
    "DA_MysticInstrument19",
    "DA_Seraphine19_RisingStarTrait",
    "DA_Seraphine19_SuperstarTrait",
}
USER_AGENT = "tft-helper-set-validator/1.0"


def fetch_json(url: str) -> dict:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def fetch_official() -> dict:
    """Champion traits, trait breakpoints and which traits are bands."""
    champions, races, jobs = (fetch_json(f"{TENCENT_BASE}/{name}.js") for name in ("chess", "race", "job"))
    if not all(source.get("season", "").endswith("S19") for source in (champions, races, jobs)):
        raise RuntimeError("The official site no longer serves Set 19")
    breakpoints = {
        trait["characterid"]: sorted(int(level) for level in trait["level"])
        for trait in races["data"] + jobs["data"]
    }
    return {
        "patch": champions.get("version"),
        "breakpoints": breakpoints,
        "bands": {t["characterid"] for t in races["data"] if breakpoints[t["characterid"]] != [1]},
        "champions": {
            c["hero_EN_name"]: [t for t in f"{c['raceIds']},{c['jobIds']}".split(",") if t]
            for c in champions["data"]
        },
    }


def apply_official(set_data: dict, official: dict) -> None:
    set_data["traits"] = [t for t in set_data["traits"] if t["id"] not in UNUSED_TRAITS]
    for trait in set_data["traits"]:
        trait["breakpoints"] = official["breakpoints"][trait["id"]]
        trait["isBand"] = trait["id"] in official["bands"]
    for champion in set_data["champions"]:
        champion["traits"] = official["champions"][champion["id"]]


def write_set_data(set_data: dict, path: Path) -> None:
    def rows(entries: list) -> str:
        return ",\n".join("    " + json.dumps(entry, ensure_ascii=False) for entry in entries)

    head = "".join(
        f"  {json.dumps(key)}: {json.dumps(set_data[key], ensure_ascii=False)},\n"
        for key in ("setNumber", "name", "patch")
    )
    path.write_text(
        "{\n" + head
        + '  "champions": [\n' + rows(set_data["champions"]) + "\n  ],\n"
        + '  "summons": [\n' + rows(set_data["summons"]) + "\n  ],\n"
        + '  "traits": [\n' + rows(set_data["traits"]) + "\n  ]\n}\n",
        encoding="utf-8",
    )


def item_names(items_tw: dict) -> dict:
    names = {identifier: items_tw[identifier]["name"] for identifier in sorted(items_tw)}
    return {identifier: ITEM_NAME_FIXES.get(identifier, name) for identifier, name in names.items()}


def latest_version() -> str:
    versions = fetch_json(f"{DDRAGON_BASE}/api/versions.json")
    if not versions:
        raise RuntimeError("Data Dragon returned an empty versions list")
    return versions[0]


def image_name(prefix: str, identifier: str) -> str:
    slug = identifier.removeprefix("DA_").replace("19_", "").replace("19", "")
    return f"{prefix}-{slug.lower().replace('_', '-')}"


def emblem_trait_ids(set_traits: list, traits_tw: dict, items_tw: dict) -> set[str]:
    """Traits that have an emblem item, matched by item id, else by zh_TW name."""
    by_id = {str(t.get("id")).lower(): t.get("id") for t in set_traits}
    # The 搖滾徽章 item belongs to the trait 搖滾樂.
    aliases = {"搖滾": "搖滾樂"}
    found: set[str] = set()
    for item_id, item in items_tw.items():
        name = item.get("name", "")
        if not name.endswith("徽章"):
            continue
        tid = by_id.get(item_id.removesuffix("_Emblem").lower())
        if not tid:
            base = name.removesuffix("徽章")
            base = aliases.get(base, base).lower()
            tid = next(
                (i for i in by_id.values() if traits_tw.get(i, {}).get("name", "").lower() == base),
                None,
            )
        if tid:
            found.add(tid)
    return found


def check_names(kind: str, entry: dict, en: dict, tw: dict, version: str) -> list[str]:
    errors: list[str] = []
    identifier = entry.get("id")
    for key, locale, source in (("name", "en_US", en), ("nameZh", "zh_TW", tw)):
        if identifier not in source:
            errors.append(f"{kind} id {identifier!r} is not in Data Dragon {version} {locale}")
        elif entry.get(key) != source[identifier].get("name"):
            errors.append(
                f"{kind} {identifier} {key} {entry.get(key)!r} != {locale} {source[identifier].get('name')!r}"
            )
    return errors


def check_image(kind: str, prefix: str, entry: dict, resources: Path) -> list[str]:
    expected = image_name(prefix, str(entry.get("id")))
    if entry.get("image") != expected:
        return [f"{kind} {entry.get('id')} image {entry.get('image')!r} != {expected!r}"]
    if not (resources / f"{expected}.webp").is_file():
        return [f"{kind} {entry.get('id')} image file {expected}.webp is missing"]
    return []


def validate_set_data(set_data: dict, version: str, resources: Path, dd: dict, official: dict) -> list[str]:
    errors: list[str] = []

    if set_data.get("setNumber") != 19:
        errors.append(f"Expected setNumber 19, got {set_data.get('setNumber')!r}")
    if not set_data.get("name"):
        errors.append("Missing set name")

    set_champions = set_data.get("champions", [])
    set_traits = set_data.get("traits", [])
    emblems = emblem_trait_ids(set_traits, dd["trait", "zh_TW"], dd["item", "zh_TW"])

    # Traits first so champion trait references can be checked.
    trait_ids: set[str] = set()
    for trait in set_traits:
        tid = trait.get("id")
        if not tid or tid in trait_ids:
            errors.append(f"Missing or duplicate trait id: {tid!r}")
            continue
        trait_ids.add(tid)
        errors += check_names("Trait", trait, dd["trait", "en_US"], dd["trait", "zh_TW"], version)
        errors += check_image("Trait", "t", trait, resources)
        breakpoints = trait.get("breakpoints")
        if (
            not isinstance(breakpoints, list)
            or not breakpoints
            or any(not isinstance(bp, int) or bp < 1 for bp in breakpoints)
            or breakpoints != sorted(set(breakpoints))
        ):
            errors.append(f"Trait {tid} has invalid breakpoints: {breakpoints!r}")
        if breakpoints != official["breakpoints"].get(tid):
            errors.append(f"Trait {tid} breakpoints {breakpoints!r} != official {official['breakpoints'].get(tid)!r}")
        if trait.get("isBand") is not (tid in official["bands"]):
            errors.append(f"Trait {tid} isBand {trait.get('isBand')!r} != {tid in official['bands']}")
        if trait.get("hasEmblem") is not (tid in emblems):
            errors.append(f"Trait {tid} hasEmblem {trait.get('hasEmblem')!r} != {tid in emblems}")

    missing = set(dd["trait", "en_US"]) - trait_ids - UNUSED_TRAITS
    if missing:
        errors.append(f"Data Dragon traits missing from set data: {sorted(missing)}")

    for summon in set_data.get("summons", []):
        if summon.get("trait") not in trait_ids:
            errors.append(f"Summoned unit {summon.get('id')} has unknown trait {summon.get('trait')!r}")

    # Champions.
    champion_ids: set[str] = set()
    for champion in set_champions:
        cid = champion.get("id")
        if not cid or cid in champion_ids:
            errors.append(f"Missing or duplicate champion id: {cid!r}")
            continue
        champion_ids.add(cid)
        en = dd["champion", "en_US"]
        errors += check_names("Champion", champion, en, dd["champion", "zh_TW"], version)
        errors += check_image("Champion", "c", champion, resources)
        cost = champion.get("cost")
        if cid in en:
            dd_cost = en[cid].get("cost", en[cid].get("tier"))
            if cost != dd_cost:
                errors.append(f"Champion {cid} cost {cost!r} != Data Dragon {dd_cost!r}")
        if not isinstance(cost, int) or cost < 1:
            errors.append(f"Champion {cid} has invalid cost {cost!r}")
        champ_traits = champion.get("traits")
        if not isinstance(champ_traits, list) or not champ_traits:
            errors.append(f"Champion {cid} has no traits")
        else:
            errors += [
                f"Champion {cid} references unknown trait {tid!r}"
                for tid in champ_traits
                if tid not in trait_ids
            ]
            expected = official["champions"].get(cid)
            if champ_traits != expected:
                errors.append(f"Champion {cid} traits {champ_traits} != official {expected}")

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default=None, help=f"Data Dragon version (default {DEFAULT_VERSION})")
    parser.add_argument("--latest", action="store_true", help="Resolve and use the latest Data Dragon version")
    parser.add_argument("--set-file", type=Path, default=DEFAULT_SET_FILE, help="Path to set19.json")
    parser.add_argument("--write", action="store_true", help="Copy official traits and breakpoints into the set file")
    args = parser.parse_args()

    version = args.version or DEFAULT_VERSION
    if args.latest:
        version = latest_version()

    print(f"Fetching Riot Data Dragon {version} TFT metadata (en_US, zh_TW)...")
    dd = {
        (kind, locale): fetch_json(f"{DDRAGON_BASE}/cdn/{version}/data/{locale}/tft-{kind}.json").get("data", {})
        for kind, locale in (
            ("champion", "en_US"),
            ("champion", "zh_TW"),
            ("trait", "en_US"),
            ("trait", "zh_TW"),
            ("item", "zh_TW"),
        )
    }
    # Index by the entry id, which is what set19.json stores.
    dd = {key: {v.get("id", k): v for k, v in data.items()} for key, data in dd.items()}

    set_data = json.loads(args.set_file.read_text(encoding="utf-8"))
    items_path = args.set_file.parent / ITEMS_FILE
    official = fetch_official()
    print(f"Official trait data is for patch {official['patch']}.")
    if args.write:
        apply_official(set_data, official)
        write_set_data(set_data, args.set_file)
        items_path.write_text(
            json.dumps(item_names(dd["item", "zh_TW"]), ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
    errors = validate_set_data(set_data, version, args.set_file.parent, dd, official)
    if not items_path.is_file() or json.loads(items_path.read_text(encoding="utf-8")) != item_names(dd["item", "zh_TW"]):
        errors.append(f"{ITEMS_FILE} is missing or differs from Data Dragon {version} zh_TW")

    if errors:
        print(f"Validation failed with {len(errors)} error(s):", file=sys.stderr)
        for error in errors:
            print(f"  - {error}", file=sys.stderr)
        return 1

    traits = set_data.get("traits", [])
    print(
        "Validated set19.json: "
        f"{len(set_data.get('champions', []))} champions, "
        f"{len(traits)} traits, "
        f"{sum(1 for t in traits if t.get('hasEmblem'))} with emblems, "
        f"{len(set_data.get('champions', [])) + len(traits)} images present."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
