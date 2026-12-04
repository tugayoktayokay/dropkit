#!/usr/bin/env python3
"""Generates DropKit macOS .icns app icon and README hero banner."""
import os
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "assets"
ASSETS.mkdir(exist_ok=True)


def draw_icon(size: int) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    pad = int(size * 0.08)
    r = int(size * 0.22)
    for y in range(pad, size - pad):
        t = (y - pad) / max(1, (size - 2 * pad))
        c = (int(14 + 18 * t), int(32 + 44 * t), int(58 + 56 * t), 255)
        d.line([(pad, y), (size - pad, y)], fill=c)

    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([pad, pad, size - pad, size - pad], radius=r, fill=255)
    img.putalpha(mask)

    d = ImageDraw.Draw(img)
    d.rounded_rectangle(
        [pad + 2, pad + 2, size - pad - 2, size - pad - 2],
        radius=max(1, r - 2),
        outline=(56, 189, 248, 120),
        width=max(2, size // 128),
    )

    # Tray body
    lw = max(3, int(size * 0.055))
    tx1, tx2 = int(size * 0.22), int(size * 0.78)
    ty1, ty2 = int(size * 0.56), int(size * 0.78)
    d.rounded_rectangle([tx1, ty1, tx2, ty2], radius=int(size * 0.09), outline=(224, 242, 254, 245), width=lw)

    # Downward arrow into tray
    cx = size // 2
    ay1, ay2 = int(size * 0.22), int(size * 0.54)
    d.line([(cx, ay1), (cx, ay2)], fill=(56, 189, 248, 255), width=lw)
    ah = int(size * 0.13)
    d.line([(cx - ah, ay2 - ah), (cx, ay2), (cx + ah, ay2 - ah)], fill=(56, 189, 248, 255), width=lw)

    # Mint accent dot
    bx, by = int(size * 0.68), int(size * 0.67)
    br = max(3, int(size * 0.055))
    d.ellipse([bx - br, by - br, bx + br, by + br], fill=(52, 211, 153, 255))
    return img


def build_icns():
    iconset = ASSETS / "DropKit.iconset"
    iconset.mkdir(exist_ok=True)
    for sz in [16, 32, 64, 128, 256, 512]:
        draw_icon(sz).save(iconset / f"icon_{sz}x{sz}.png")
        draw_icon(sz * 2).save(iconset / f"icon_{sz}x{sz}@2x.png")
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(ASSETS / "DropKit.icns")], check=True)
    subprocess.run(["rm", "-rf", str(iconset)], check=True)


def build_hero():
    W, H = 1280, 640
    img = Image.new("RGB", (W, H), (10, 18, 32))
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / H
        d.line([(0, y), (W, y)], fill=(int(10 + 10 * t), int(18 + 20 * t), int(32 + 30 * t)))

    def load_font(size, bold=False):
        for p in [
            "/System/Library/Fonts/SFNS.ttf",
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf" if bold else "/System/Library/Fonts/Supplemental/Arial.ttf",
        ]:
            if os.path.exists(p):
                try:
                    return ImageFont.truetype(p, size)
                except Exception:
                    pass
        return ImageFont.load_default()

    f_title = load_font(62, bold=True)
    f_sub = load_font(23)
    f_pill = load_font(17, bold=True)
    f_card = load_font(20, bold=True)
    f_small = load_font(15)
    f_btn = load_font(14, bold=True)

    icon = draw_icon(96)
    img.paste(icon, (80, 110), icon)
    d.text((196, 118), "DropKit", fill=(248, 250, 252), font=f_title)
    d.text((84, 232), "100% local macOS floating file shelf & universal converter.", fill=(148, 163, 184), font=f_sub)
    d.text((84, 268), "PDF <-> Word  ·  PDF -> PNG/JPG  ·  HEIC/Video  ·  ZIP Archive", fill=(56, 189, 248), font=f_sub)

    row1 = ["PDF <-> Word", "PDF -> PNG/JPG", "Merge & Split", "Word -> PDF"]
    px = 84
    for p in row1:
        tw = int(d.textlength(p, font=f_pill))
        d.rounded_rectangle([px, 336, px + tw + 26, 374], radius=18, fill=(18, 36, 58), outline=(56, 189, 248), width=1)
        d.text((px + 13, 346), p, fill=(224, 242, 254), font=f_pill)
        px += tw + 36

    row2 = ["720p MP4 & M4A", "EXIF Strip", "100% Offline", "TR / EN"]
    px = 84
    for p in row2:
        tw = int(d.textlength(p, font=f_pill))
        d.rounded_rectangle([px, 390, px + tw + 26, 428], radius=18, fill=(16, 42, 46), outline=(52, 211, 153), width=1)
        d.text((px + 13, 400), p, fill=(209, 250, 229), font=f_pill)
        px += tw + 36

    # Right UI Mockup Card
    cx, cy, cw, ch = 815, 65, 390, 510
    d.rounded_rectangle([cx, cy, cx + cw, cy + ch], radius=22, fill=(18, 28, 46), outline=(56, 118, 168), width=2)
    d.text((cx + 24, cy + 20), "DropKit   v1.2", fill=(241, 245, 249), font=f_card)
    d.rounded_rectangle([cx + cw - 76, cy + 16, cx + cw - 20, cy + 44], radius=14, fill=(14, 165, 233))
    d.text((cx + cw - 60, cy + 22), "3 files", fill=(255, 255, 255), font=f_btn)

    # Drop zone box
    d.rounded_rectangle([cx + 20, cy + 62, cx + cw - 20, cy + 126], radius=12, fill=(24, 42, 68), outline=(56, 189, 248), width=1)
    d.text((cx + 38, cy + 76), "Drop files here  (Option + Shift + D)", fill=(224, 242, 254), font=f_small)
    d.text((cx + 38, cy + 100), "Image · PDF · Word · Video · ZIP", fill=(148, 163, 184), font=f_small)

    # Action pills row
    btns = [("-> PNG", (20, 184, 166)), ("-> JPG", (37, 99, 235)), ("-> Word", (79, 70, 229)), ("-> PDF", (220, 38, 38))]
    bw = (cw - 40 - 18) // 4
    for i, (label, col) in enumerate(btns):
        bx = cx + 20 + i * (bw + 6)
        d.rounded_rectangle([bx, cy + 142, bx + bw, cy + 174], radius=8, fill=col)
        d.text((bx + 12, cy + 150), label, fill=(255, 255, 255), font=f_btn)

    # File items
    items = [
        ("Contract_2026.pdf", "1.4 MB  ->  Word (DOCX) / PNG"),
        ("Proposal_v2.docx", "420 KB  ->  PDF / TXT / HTML"),
        ("Product_Demo.mov", "48.2 MB ->  720p MP4 / M4A Audio"),
    ]
    for i, (name, meta) in enumerate(items):
        iy = cy + 196 + i * 96
        d.rounded_rectangle([cx + 20, iy, cx + cw - 20, iy + 82], radius=12, fill=(28, 40, 62))
        d.text((cx + 36, iy + 14), name, fill=(241, 245, 249), font=f_small)
        d.text((cx + 36, iy + 46), meta, fill=(56, 189, 248), font=f_small)

    img.save(ASSETS / "hero.png")


if __name__ == "__main__":
    build_icns()
    build_hero()
    print("Generated DropKit.icns and hero.png")
