"""Composes the page art from the canvases tools/make_art.sh captured.

Usage: make_art.py RAW_DIR FONT_PNG ASSETS_DIR ZOOM

The screenshots are the canvas at ZOOM (whole pixels). The cover (630x500, the Release standard's size) is
the series cases at 2x under a band with the title in m5x7.
"""

import base64
import re
import sys
from pathlib import Path

from PIL import Image

BG = (0x05, 0x0A, 0x07)
WOOD = (0xD0, 0x8A, 0x4A)
TEXT = (0xD8, 0xF5, 0xDC)
SHOTS = {1: "01-title", 2: "02-camera-stand", 3: "03-terminals", 4: "04-series-cases", 5: "05-standalones", 6: "06-book-boxes", 7: "07-house-catalogued"}
COVER_SCENE = 4


def canvas(raw: Path, scene: int, zoom: int) -> Image.Image:
    dom = (raw / f"dom-{scene}.html").read_text()
    m = re.search(r'<pre id="art">data:image/png;base64,([A-Za-z0-9+/=]+)</pre>', dom)
    if not m:
        sys.exit(f"make_art.py: scene {scene} drew nothing")
    out = raw / f"canvas-{scene}.png"
    out.write_bytes(base64.b64decode(m.group(1)))
    img = Image.open(out).convert("RGB")
    if img.size != (320 * zoom, 200 * zoom):
        sys.exit(f"make_art.py: scene {scene} is {img.size}, not {320 * zoom}x{200 * zoom}")
    return img


class Font:
    """m5x7 as the page draws it: ASCII 32..126 in a 16x6 grid of 8x9 cells, baseline 7 down."""

    def __init__(self, path: Path):
        self.sheet = Image.open(path).convert("RGBA")
        self.adv = []
        for i in range(95):
            cx, cy = (i % 16) * 8, (i // 16) * 9
            right = -1
            for x in range(8):
                for y in range(9):
                    if self.sheet.getpixel((cx + x, cy + y))[3] > 0:
                        right = max(right, x)
            self.adv.append(3 if right < 0 else right + 2)

    def width(self, s: str, scale: int) -> int:
        return sum(self.adv[ord(c) - 32] for c in s) * scale

    def draw(self, img: Image.Image, x: int, y: int, s: str, rgb, scale: int) -> None:
        for c in s:
            i = ord(c) - 32
            cell = self.sheet.crop(((i % 16) * 8, (i // 16) * 9, (i % 16) * 8 + 8, (i // 16) * 9 + 9))
            cell = cell.resize((8 * scale, 9 * scale), Image.NEAREST)
            ink = Image.new("RGBA", cell.size, rgb + (255,))
            img.paste(ink, (x, y), cell)
            x += self.adv[i] * scale


def main() -> None:
    raw, font_path, assets, zoom = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), int(sys.argv[4])
    shots = assets / "screenshots"
    shots.mkdir(parents=True, exist_ok=True)
    for scene, name in SHOTS.items():
        canvas(raw, scene, zoom).save(shots / f"{name}.png")
    # The cover: the scene at 2x without its HUD rows (they end near y 24 of 200), under the title.
    scene = canvas(raw, COVER_SCENE, zoom).resize((640, 400), Image.NEAREST).crop((5, 50, 635, 400))
    cover = Image.new("RGBA", (630, 500), BG + (255,))
    cover.paste(scene, (0, 150))
    font = Font(font_path)
    for text, scale, y, rgb in (("STACKED LIBRARIAN", 5, 30, WOOD), ("of SPLORR!!", 3, 95, TEXT)):
        font.draw(cover, (630 - font.width(text, scale)) // 2, y, text, rgb, scale)
    cover.convert("RGB").save(assets / "cover.png")


if __name__ == "__main__":
    main()
