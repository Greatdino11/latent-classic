"""Builds docs/films.jpg from one photo printed on every stock.

    make prints PHOTO=photo.jpg OUT=prints
    uv run --with pillow python3 Tools/readme_images.py photo.jpg prints
"""
import plistlib
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[1]
photo, prints = Path(sys.argv[1]), Path(sys.argv[2])
BG, INK, AMBER = (18, 18, 20), (235, 235, 235), (244, 152, 50)
STOCKS = {s["id"]: s for s in plistlib.loads((ROOT / "Resources/Stocks.plist").read_bytes())}


def upright(path: Path, size: tuple[int, int]) -> Image.Image:
    img = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    return ImageOps.fit(img, size, Image.LANCZOS, centering=(0.5, 0.12))


def font(size: int, weight: str) -> ImageFont.FreeTypeFont:
    f = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", size)
    f.set_variation_by_name(weight)
    return f


cols, w, h, gap, label, margin = 8, 226, 262, 14, 42, 40
rows = -(-len(STOCKS) // cols)
big_w = 3 * h + 2 * (label + gap)          # the untouched photo, as tall as the grid
big = (round(big_w * 0.74), big_w)
W = 2 * margin + big[0] + 34 + cols * w + (cols - 1) * gap
H = 2 * margin + rows * (h + label) + (rows - 1) * gap
sheet = Image.new("RGB", (W, H), BG)
d = ImageDraw.Draw(sheet)
sheet.paste(upright(photo, big), (margin, margin))
d.text((margin, margin + big[1] + 24), "Straight from the iPhone 4S", font=font(25, "Semibold"), fill=AMBER, anchor="lm")
for i, (stock_id, stock) in enumerate(STOCKS.items()):
    x = margin + big[0] + 34 + (i % cols) * (w + gap)
    y = margin + (i // cols) * (h + label + gap)
    sheet.paste(upright(prints / f"{stock_id}.jpg", (w, h)), (x, y))
    d.text((x, y + h + 24), f"{stock['name']} {stock['iso']}", font=font(23, "Semibold"), fill=INK, anchor="lm")
(ROOT / "docs").mkdir(exist_ok=True)
sheet.save(ROOT / "docs/films.jpg", quality=88)          # a fresh file: none of the photo's metadata comes along
print(sheet.size, f"{(ROOT / 'docs/films.jpg').stat().st_size / 1e6:.1f} MB")
