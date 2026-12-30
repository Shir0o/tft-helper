#!/usr/bin/env python3
"""Checks the MCP server in a built app the way Claude uses it, and saves two sample comps.

For CI: it writes to ~/Library/Application Support/TFTHelper, so don't run it on a Mac with
comps of your own.

Usage: python3 scripts/check_mcp.py dist/TFTHelper.app/Contents/MacOS/TFTHelperApp
"""

import json
import subprocess
import sys
import time
from pathlib import Path

COMPS = Path.home() / "Library/Application Support/TFTHelper/Comps"

SAMPLES = [
    {
        "name": "古典樂 薇恩",
        "units": [
            {"champion": "Nasus", "row": 1, "column": 3},
            {"champion": "Thresh", "row": 1, "column": 4, "items": ["Warmog's Armor"]},
            {"champion": "Vayne", "row": 4, "column": 7, "stars": 2, "items": ["Infinity Edge", "Last Whisper"]},
            {"champion": "Samira", "row": 4, "column": 6},
        ],
    },
    {
        "name": "海灘流行樂 柔依",
        "units": [
            {"champion": "Zac", "row": 1, "column": 4, "stars": 2,
             "items": ["Warmog's Armor", "Gargoyle Stoneplate", "Dragon's Claw"]},
            {"champion": "塔里克", "row": 1, "column": 3, "stars": 3},
            {"champion": "Renekton", "row": 1, "column": 5, "stars": 2},
            {"champion": "Gragas", "row": 2, "column": 3},
            {"champion": "Syndra", "row": 3, "column": 2, "stars": 2, "items": ["Morellonomicon"]},
            {"champion": "Ashe", "row": 4, "column": 7},
            {"champion": "柔依", "row": 4, "column": 1, "stars": 3,
             "items": ["Blue Buff", "Jeweled Gauntlet", "Rabadon's Deathcap"]},
            {"champion": "Taliyah", "row": 4, "column": 2},
            {"champion": "Maracas", "row": 3, "column": 1},
            {"champion": "Infernal Idol", "row": 2, "column": 5},
        ],
        "item_priority": [
            {"item": "Blue Buff", "champion": "Zoe"},
            {"item": "Jeweled Gauntlet", "champion": "Zoe"},
            {"item": "Warmog's Armor", "champion": "Zac"},
            {"item": "Morellonomicon", "champion": "Syndra"},
            {"item": "Tear of the Goddess"},
        ],
        "component_priority": [
            {"component": "Tear of the Goddess", "count": 2},
            {"component": "Needlessly Large Rod", "count": 3},
            {"component": "Sparring Gloves"},
            {"component": "Giant's Belt"},
            {"component": "Chain Vest"},
        ],
        "alternative_items": [
            {"item": "Dawncore", "champion": "Zoe"},
            {"item": "Lich Bane", "champion": "Zoe", "when": "拿到神器時"},
            {"item": "Bramble Vest", "champion": "Zac"},
        ],
        "early_units": [
            {"champion": "Annie", "items": ["Blue Buff"]},
            {"champion": "Taric"},
            {"champion": "Renekton"},
        ],
        "late_units": [
            {"level": 9, "champion": "Smeech", "replaces": "Gragas", "items": ["Titan's Resolve"]},
            {"level": 10, "champion": "Sona"},
        ],
        "flex_units": [{"champion": "Ziggs", "replaces": "Ashe", "note": "沒有合適的合作英雄時"}],
        "augments": ["Pandora's Bench", "Solo Plate", "Worth the Wait"],
        "augment_types": ["combat", "items", "emblem", "econ"],
        "notes": "範例陣容。合作英雄每場不同，有合適的就換掉艾希。",
        "source": "範例",
        "patch": "16.24",
        "unsure": ["塔莉雅的位置有一半被遮住"],
    },
]


def main() -> int:
    if any(COMPS.glob("*.json")):
        print("error: comps already exist here; this check is for CI", file=sys.stderr)
        return 1

    server = subprocess.Popen([sys.argv[1], "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, encoding="utf-8")

    def ask(request_id: int, method: str, params: dict) -> dict:
        server.stdin.write(json.dumps({"jsonrpc": "2.0", "id": request_id, "method": method, "params": params}) + "\n")
        server.stdin.flush()
        answer = json.loads(server.stdout.readline())
        assert answer["id"] == request_id and "result" in answer, answer
        return answer["result"]

    hello = ask(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                  "clientInfo": {"name": "ci", "version": "1"}})
    assert hello["serverInfo"]["name"] == "tft-helper", hello
    server.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
    assert len(ask(2, "tools/list", {})["tools"]) == 4

    for number, sample in enumerate(SAMPLES):
        saved = ask(3 + number, "tools/call", {"name": "save_comp", "arguments": sample})
        print(saved["content"][0]["text"], end="\n\n")
        assert not saved["isError"]
        time.sleep(1.1)  # Saved times are in whole seconds, and the app lists the newest first.
    wrong = ask(9, "tools/call", {"name": "save_comp", "arguments": {"name": "x", "units": [{"champion": "Nobody"}]}})
    assert wrong["isError"], wrong

    server.stdin.close()
    assert server.wait(timeout=10) == 0, "The server must stop when Claude closes it"
    assert len(list(COMPS.glob("*.json"))) == len(SAMPLES)
    print("The MCP server works.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
