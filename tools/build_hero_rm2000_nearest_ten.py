#!/usr/bin/env python3
"""圧縮耐性マスターをRPGツクール2000 24x32へnearestで10案化する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, crop_subject
from build_hero_nearest_sweep import nearest_phase


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier" / "hero-compression-safe" / "source-transparent.png"
OUT = ROOT / "atelier" / "hero-rm2000-nearest-ten"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32

# 幅と格子位置を系統的に変える。補間・平均化・手修正は一切しない。
SPECS = [
    ("01-w18-x0-y0",       18, 31,  0.00,  0.00),
    ("02-w18-xm4-ym2",     18, 31, -0.40, -0.20),
    ("03-w18-x0-ym2",      18, 31,  0.00, -0.20),
    ("04-w18-xp4-ym2",     18, 31,  0.40, -0.20),
    ("05-w18-xp4-yp2",     18, 31,  0.40,  0.20),
    ("06-w19-xm4-y0",      19, 31, -0.40,  0.00),
    ("07-w19-xm2-y0",      19, 31, -0.20,  0.00),
    ("08-w19-x0-y0",       19, 31,  0.00,  0.00),
    ("09-w19-xp2-y0",      19, 31,  0.20,  0.00),
    ("10-w19-xp4-y0",      19, 31,  0.40,  0.00),
]


def rows(image: Image.Image) -> list[str]:
    glyphs = "0123456789ABCDE"
    rgb_to_glyph = {tuple(PAL[i]): glyphs[i] for i in range(len(PAL))}
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    return ["".join("." if arr[y, x, 3] == 0 else rgb_to_glyph[tuple(arr[y, x, :3])]
                    for x in range(W)) for y in range(H)]


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    source = crop_subject(Image.open(SOURCE))
    variants: list[tuple[str, Image.Image, int, float, float]] = []
    for name, width, height, phase_x, phase_y in SPECS:
        image = nearest_phase(source, width, height, phase_x, phase_y)
        image.save(OUT / f"{name}.png")
        variants.append((name, image, width, phase_x, phase_y))

    raw = Image.new("RGBA", (W * len(variants), H), (0, 0, 0, 0))
    for n, (_, image, _, _, _) in enumerate(variants):
        raw.alpha_composite(image, (n * W, 0))
    raw.save(OUT / "hero-rm2000-nearest-ten.png")

    glyphs = "0123456789ABCDE"
    doc = {
        "version": 1,
        "note": "圧縮耐性マスターを24x32へ純nearest縮小した10案。幅と格子位相だけが異なる採用前候補。",
        "entityId": "kaidan.hero.rm2000.nearest.ten.v1",
        "palette": {name: {"rgb": [round(v / 255, 8) for v in rgb]}
                    for name, rgb in PALETTE.items()},
        "legend": {glyphs[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            name: {
                "note": f"content={width}x31, nearest phase x={phase_x:+.2f}, y={phase_y:+.2f}",
                "anchor": {"x": 0, "y": 0},
                "frames": {"front": rows(image)},
            }
            for name, image, width, phase_x, phase_y in variants
        },
    }
    (OUT / "hero-rm2000-nearest-ten.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n")

    scale, cols, top = 15, 5, 26
    card_w, card_h = W * scale + 16, H * scale + top + 10
    preview = Image.new("RGBA", (card_w * cols, card_h * 2), (105, 133, 134, 255))
    draw = ImageDraw.Draw(preview)
    for n, (name, image, _, _, _) in enumerate(variants):
        col, row = n % cols, n // cols
        x0, y0 = col * card_w + 8, row * card_h
        draw.text((x0, y0 + 5), name, fill=(255, 248, 225, 255))
        preview.alpha_composite(
            image.resize((W * scale, H * scale), Image.Resampling.NEAREST),
            (x0, y0 + top))
    preview.save(DEBUG / "hero-rm2000-nearest-ten.png")
    print(OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
