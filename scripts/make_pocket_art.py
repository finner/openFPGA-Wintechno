#!/usr/bin/env python3
"""Build Analogue Pocket platform banner + core author icon (.bin).

Outputs:
  dist/Platforms/_images/mcatadv.bin   (521x165, greyscale Pocket format)
  dist/Cores/finn2k1.MCatAdv/icon.bin  (36x36, greyscale Pocket format)

Source PNG previews are written under assets/pocket_art/.
"""
from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageOps

ROOT = Path(__file__).resolve().parents[1]
SHOT = ROOT / "tmp_shots" / "20260814_184201_clean.png"
OUT_ART = ROOT / "assets" / "pocket_art"
BANNER_BIN = ROOT / "dist" / "Platforms" / "_images" / "mcatadv.bin"
ICON_BIN = ROOT / "dist" / "Cores" / "finn2k1.MCatAdv" / "icon.bin"


def encode_pocket_bin(img: Image.Image) -> bytes:
    """Match agg23 Analogue-Pocket-Image-Process create.js."""
    if img.mode != "L":
        img = ImageOps.grayscale(img.convert("RGB"))
    width, height = img.size
    px = img.load()
    image = bytearray(width * height * 2)
    for i in range(width * height):
        col, row = i % width, i // width
        image[i * 2] = 255 - px[col, row]
        image[i * 2 + 1] = 0
    rotated = bytearray(len(image))
    for i in range(width * height):
        prev_column, prev_row = i % width, i // width
        row = width - 1 - prev_column
        column = prev_row
        out_i = row * height + column
        rotated[out_i * 2] = image[i * 2]
        rotated[out_i * 2 + 1] = image[i * 2 + 1]
    return bytes(rotated)


def make_banner() -> Image.Image:
    src = Image.open(SHOT).convert("RGB")
    w, _h = src.size
    crop = src.crop((0, 12, w, 150))
    bw, bh = 521, 165
    scale = min(bw / crop.width, bh / crop.height)
    nw = int(crop.width * scale + 0.5)
    nh = int(crop.height * scale + 0.5)
    fitted = crop.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGB", (bw, bh), (18, 22, 40))
    canvas.paste(fitted, ((bw - nw) // 2, (bh - nh) // 2))
    gray = ImageOps.grayscale(canvas)
    gray = ImageEnhance.Contrast(gray).enhance(1.45)
    gray = ImageEnhance.Brightness(gray).enhance(1.1)
    return gray


def make_icon() -> Image.Image:
    """36x36 author icon — bold cat face (2px grid, inverts cleanly)."""
    icon = Image.new("L", (36, 36), 255)
    d = ImageDraw.Draw(icon)

    def blk(x0, y0, x1, y1):
        d.rectangle((x0, y0, x1, y1), fill=0)

    def wht(x0, y0, x1, y1):
        d.rectangle((x0, y0, x1, y1), fill=255)

    blk(8, 10, 27, 27)
    blk(8, 4, 13, 12)
    blk(22, 4, 27, 12)
    wht(10, 6, 12, 10)
    wht(23, 6, 25, 10)
    wht(11, 14, 15, 18)
    wht(20, 14, 24, 18)
    blk(13, 15, 14, 17)
    blk(22, 15, 23, 17)
    wht(15, 19, 20, 23)
    blk(16, 20, 19, 21)
    blk(17, 21, 18, 22)
    blk(14, 27, 21, 29)
    wht(16, 28, 19, 31)
    blk(17, 29, 18, 30)
    return icon


def main() -> None:
    if not SHOT.exists():
        raise SystemExit(f"Missing title screenshot: {SHOT}")

    OUT_ART.mkdir(parents=True, exist_ok=True)
    BANNER_BIN.parent.mkdir(parents=True, exist_ok=True)
    ICON_BIN.parent.mkdir(parents=True, exist_ok=True)

    banner = make_banner()
    icon = make_icon()
    banner.save(OUT_ART / "banner_521x165.png")
    icon.save(OUT_ART / "icon_36x36.png")
    icon.resize((288, 288), Image.Resampling.NEAREST).save(
        OUT_ART / "icon_36x36_8x.png"
    )

    banner_bytes = encode_pocket_bin(banner)
    icon_bytes = encode_pocket_bin(icon)
    assert len(banner_bytes) == 521 * 165 * 2
    assert len(icon_bytes) == 36 * 36 * 2
    BANNER_BIN.write_bytes(banner_bytes)
    ICON_BIN.write_bytes(icon_bytes)
    print(f"Wrote {BANNER_BIN.relative_to(ROOT)} ({len(banner_bytes)} bytes)")
    print(f"Wrote {ICON_BIN.relative_to(ROOT)} ({len(icon_bytes)} bytes)")


if __name__ == "__main__":
    main()
