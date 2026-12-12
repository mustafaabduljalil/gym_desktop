"""Builds windows/runner/resources/app_icon.ico (16..256px) from assets/images/logo.png.

Usage:  pip install pillow && python tools/make_icon.py
"""
from pathlib import Path

from PIL import Image

root = Path(__file__).resolve().parent.parent
src = root / "assets" / "images" / "logo.png"
dst = root / "windows" / "runner" / "resources" / "app_icon.ico"

img = Image.open(src).convert("RGBA")
side = max(img.size)
canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
canvas.paste(img, ((side - img.width) // 2, (side - img.height) // 2))

dst.parent.mkdir(parents=True, exist_ok=True)
canvas.save(dst, format="ICO", sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print(f"Wrote {dst}")
