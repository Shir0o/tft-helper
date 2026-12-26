#!/usr/bin/env python3
"""Build assets/AppIcon.icns and assets/AppIcon.png from assets/AppIcon.svg.

Both outputs are checked in, so CI never runs this. Rerun it after editing the SVG.

  python3 scripts/make_icon.py            # render with Node Playwright (Chromium), then pack
  python3 scripts/make_icon.py PNG_DIR    # pack existing <size>.png files, no Node needed
"""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ASSETS = Path(__file__).resolve().parent.parent / "assets"
SIZES = (16, 32, 64, 128, 256, 512, 1024)
# icns element type -> pixel size (ic11..ic14 are the @2x variants)
TYPES = (
    ("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256),
    ("ic09", 512), ("ic10", 1024), ("ic11", 32), ("ic12", 64), ("ic13", 256),
    ("ic14", 512),
)

RENDER_JS = """
const { chromium } = require('playwright');
const fs = require('fs');
const [svgPath, outDir, ...sizes] = process.argv.slice(1);
(async () => {
  const svg = fs.readFileSync(svgPath, 'utf8').replace(/<\\?xml[^>]*\\?>/, '');
  const browser = await chromium.launch();
  const page = await browser.newPage();
  for (const size of sizes.map(Number)) {
    await page.setViewportSize({ width: size, height: size });
    await page.setContent('<style>html,body{margin:0}svg{display:block;width:100vw;height:100vh}</style>' + svg);
    await page.screenshot({ path: `${outDir}/${size}.png`, omitBackground: true });
  }
  await browser.close();
})().catch((e) => { console.error(e); process.exit(1); });
"""


def read_png(path: Path, size: int) -> bytes:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", data[16:24]) != (size, size):
        sys.exit(f"{path}: not a {size}x{size} PNG")
    return data


def pack(png_dir: Path) -> None:
    pngs = {size: read_png(png_dir / f"{size}.png", size) for size in SIZES}
    body = b"".join(
        kind.encode("ascii") + struct.pack(">I", len(pngs[size]) + 8) + pngs[size]
        for kind, size in TYPES
    )
    (ASSETS / "AppIcon.icns").write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
    (ASSETS / "AppIcon.png").write_bytes(pngs[512])


def main() -> None:
    if len(sys.argv) > 1:
        pack(Path(sys.argv[1]))
        return
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(
            ["node", "-e", RENDER_JS, str(ASSETS / "AppIcon.svg"), tmp, *map(str, SIZES)],
            check=True,
        )
        pack(Path(tmp))


if __name__ == "__main__":
    main()
