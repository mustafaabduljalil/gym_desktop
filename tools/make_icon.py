"""Builds Windows (.ico) and macOS (AppIcon.appiconset) icons from assets/images/logo.png.

Usage:  pip install pillow && python tools/make_icon.py
"""
import json
import sys
from pathlib import Path

from PIL import Image

root = Path(__file__).resolve().parent.parent
src = root / "assets" / "images" / "logo.png"

img = Image.open(src).convert("RGBA")
side = max(img.size)
canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
canvas.paste(img, ((side - img.width) // 2, (side - img.height) // 2))

if "--macos" not in sys.argv:
    dst = root / "windows" / "runner" / "resources" / "app_icon.ico"
    dst.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(dst, format="ICO", sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print(f"Wrote {dst}")

if "--macos" in sys.argv or "--all" in sys.argv:
    iconset = root / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    iconset.mkdir(parents=True, exist_ok=True)
    specs = [
        (16, 1), (16, 2),
        (32, 1), (32, 2),
        (128, 1), (128, 2),
        (256, 1), (256, 2),
        (512, 1), (512, 2),
    ]
    images_json = []
    for pt, scale in specs:
        px = pt * scale
        fname = f"app_icon_{px}.png"
        canvas.resize((px, px), Image.Resampling.LANCZOS).save(iconset / fname, format="PNG")
        images_json.append({
            "size": f"{pt}x{pt}",
            "idiom": "mac",
            "filename": fname,
            "scale": f"{scale}x",
        })
    (iconset / "Contents.json").write_text(
        json.dumps({"images": images_json, "info": {"version": 1, "author": "xcode"}}, indent=2)
    )
    print(f"Wrote macOS iconset at {iconset}")
