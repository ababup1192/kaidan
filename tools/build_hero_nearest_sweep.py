#!/usr/bin/env python3
"""02-nearest の色と処理を固定し、格子位相と収容サイズだけを総当たりする。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, crop_subject, normalize


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier" / "hero-compression-lab" / "source-transparent.png"
REFERENCE = ROOT / "atelier" / "hero-compression-lab" / "02-nearest.png"
OUT = ROOT / "atelier" / "hero-nearest-sweep"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32
WIDTHS = (17, 18, 19)
HEIGHTS = (30, 31)
PHASES = (-0.40, -0.20, 0.00, 0.20, 0.40)


def nearest_phase(source: Image.Image, width: int, height: int,
                  phase_x: float, phase_y: float) -> Image.Image:
    """出力セル中心の位相だけを動かす。平均化・補間・ディザは行わない。"""
    arr = np.asarray(source.convert("RGBA"), dtype=np.uint8)
    sh, sw = arr.shape[:2]
    xs = np.floor((np.arange(width) + 0.5 + phase_x) * sw / width).astype(int)
    ys = np.floor((np.arange(height) + 0.5 + phase_y) * sh / height).astype(int)
    xs = np.clip(xs, 0, sw - 1)
    ys = np.clip(ys, 0, sh - 1)
    sampled = Image.fromarray(arr[ys[:, None], xs[None, :]], "RGBA")
    content = normalize(sampled, clean=False)
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    x = (W - width) // 2
    y = 0 if height == 31 else 1
    canvas.alpha_composite(content, (x, y))
    return canvas


def key(width: int, height: int, ix: int, iy: int) -> str:
    return f"w{width}h{height}-x{ix + 1}y{iy + 1}"


def rows(image: Image.Image) -> list[str]:
    glyphs = "0123456789ABCDE"
    rgb_to_glyph = {tuple(PAL[i]): glyphs[i] for i in range(len(PAL))}
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    return ["".join("." if arr[y, x, 3] == 0 else rgb_to_glyph[tuple(arr[y, x, :3])]
                    for x in range(W)) for y in range(H)]


def group_sheet(width: int, height: int, variants: dict[str, Image.Image]) -> Image.Image:
    scale, card_w, card_h, top = 12, W * 12 + 12, H * 12 + 30, 22
    sheet = Image.new("RGBA", (card_w * 5, card_h * 5), (106, 133, 134, 255))
    draw = ImageDraw.Draw(sheet)
    for iy, py in enumerate(PHASES):
        for ix, px in enumerate(PHASES):
            name = key(width, height, ix, iy)
            x0, y0 = ix * card_w + 6, iy * card_h
            draw.text((x0, y0 + 4), f"x{px:+.1f} y{py:+.1f}", fill=(255, 248, 226, 255))
            sheet.alpha_composite(
                variants[name].resize((W * scale, H * scale), Image.Resampling.NEAREST),
                (x0, y0 + top))
    return sheet


def shortlist_sheet(variants: dict[str, Image.Image]) -> Image.Image:
    """顔・リボン・両手・両足の残り方が異なる読みやすい候補を並べる。"""
    selected = [
        ("02 CURRENT", "w18h31-x3y3"),
        ("17x30 x0 y-.2", "w17h30-x3y2"),
        ("17x31 x-.2 y-.2", "w17h31-x2y2"),
        ("18x30 x0 y-.2", "w18h30-x3y2"),
        ("18x30 x+.4 y-.2", "w18h30-x5y2"),
        ("18x31 x-.2 y-.2", "w18h31-x2y2"),
        ("18x31 x+.4 y+.2", "w18h31-x5y4"),
        ("19x30 x-.2 y-.2", "w19h30-x2y2"),
        ("19x30 x+.4 y-.2", "w19h30-x5y2"),
        ("19x31 x-.2 y-.2", "w19h31-x2y2"),
        ("19x31 x0 y0", "w19h31-x3y3"),
        ("19x31 x+.4 y+.2", "w19h31-x5y4"),
    ]
    scale, cols, card_w, card_h, top = 14, 6, W * 14 + 16, H * 14 + 34, 24
    sheet = Image.new("RGBA", (card_w * cols, card_h * 2), (106, 133, 134, 255))
    draw = ImageDraw.Draw(sheet)
    for n, (label, name) in enumerate(selected):
        col, row = n % cols, n // cols
        x0, y0 = col * card_w + 8, row * card_h
        color = (255, 230, 143, 255) if n == 0 else (255, 248, 226, 255)
        draw.text((x0, y0 + 5), label, fill=color)
        sheet.alpha_composite(
            variants[name].resize((W * scale, H * scale), Image.Resampling.NEAREST),
            (x0, y0 + top))
    return sheet


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    source = crop_subject(Image.open(SOURCE))
    variants: dict[str, Image.Image] = {}
    notes: dict[str, str] = {}
    for width in WIDTHS:
        for height in HEIGHTS:
            for iy, py in enumerate(PHASES):
                for ix, px in enumerate(PHASES):
                    name = key(width, height, ix, iy)
                    image = nearest_phase(source, width, height, px, py)
                    variants[name] = image
                    notes[name] = (f"nearestのみ。収容{width}x{height}、"
                                   f"格子位相x={px:+.2f}, y={py:+.2f}。")
                    image.save(OUT / f"{name}.png")

    for width in WIDTHS:
        for height in HEIGHTS:
            group_sheet(width, height, variants).save(
                DEBUG / f"hero-nearest-sweep-w{width}h{height}.png")
    shortlist_sheet(variants).save(DEBUG / "hero-nearest-sweep-shortlist.png")

    # 全150案の原寸アトラス。並びは w → h → y位相 → x位相。
    atlas = Image.new("RGBA", (W * 25, H * 6), (0, 0, 0, 0))
    group = 0
    for width in WIDTHS:
        for height in HEIGHTS:
            for iy in range(5):
                for ix in range(5):
                    atlas.alpha_composite(variants[key(width, height, ix, iy)],
                                           ((iy * 5 + ix) * W, group * H))
            group += 1
    atlas.save(OUT / "hero-nearest-sweep-150.png")

    glyphs = "0123456789ABCDE"
    doc = {
        "version": 1,
        "note": "02-nearestの色票・黒外周を固定し、収容寸法と最近傍格子の位相だけを変えた150案。",
        "entityId": "kaidan.hero.nearest.sweep.v1",
        "palette": {name: {"rgb": [round(v / 255, 8) for v in rgb]}
                    for name, rgb in PALETTE.items()},
        "legend": {glyphs[i]: name for i, name in enumerate(NAMES)},
        "sprites": {name: {"note": notes[name], "anchor": {"x": 0, "y": 0},
                           "frames": {"front": rows(image)}}
                    for name, image in variants.items()},
    }
    (OUT / "hero-nearest-sweep.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n")
    print(f"{OUT.relative_to(ROOT)}: {len(variants)} variants")


if __name__ == "__main__":
    main()
