#!/usr/bin/env python3
"""画像生成した正面原画を24×32の意味色スプライトへ落とす。"""

from __future__ import annotations

import json
import colorsys
from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier" / "girl" / "front-master-dotkobo-v1.png"
PALETTE = ROOT / "assets" / "kaidan.palette.json"
SPRITE_SOURCE = ROOT / "assets" / "chars.sprite.json"
PNG = ROOT / "atelier" / "girl" / "front-master-dotkobo-v1-24x32.png"
PREVIEW = ROOT / "debug" / "atelier" / "girl-front-master-dotkobo-v1.png"
JSON_OUT = ROOT / "atelier" / "girl-front-master-dotkobo-v1.sprite.json"
WIDTH = 24
HEIGHT = 32


def distance(a: tuple[int, int, int], b: tuple[int, int, int]) -> int:
    # 人の目が輪郭と明度差を先に読むため、緑より赤・青を少し重くする。
    return 3 * (a[0] - b[0]) ** 2 + 2 * (a[1] - b[1]) ** 2 + 3 * (a[2] - b[2]) ** 2


def classify(color: tuple[int, int, int], x: int, y: int,
             rgb: dict[str, tuple[int, int, int]]) -> str:
    """原画の役割色を、位置と彩度を使って意味色へ絞り込む。"""
    red, green, blue = color
    hue, saturation, value = colorsys.rgb_to_hsv(red / 255, green / 255, blue / 255)
    if value < 0.35:
        choices = ("e",)
    elif y >= 26 and saturation > 0.5 and (hue < 0.08 or hue > 0.94):
        choices = ("b", "_")
    elif saturation < 0.22:
        choices = ("D", "d", "W")
    elif value > 0.68 and saturation < 0.58 and 0.045 < hue < 0.18:
        choices = ("S", "s")
    elif y < 13 and 0.025 < hue < 0.16:
        choices = ("+", "h", "H")
    elif 0.045 < hue < 0.18:
        choices = ("S", "s")
    else:
        choices = ("e", "+", "h", "H", "S", "s", "D", "d", "W", "b", "_")
    return min(choices, key=lambda key: distance(color, rgb[key]))


def main() -> None:
    source = Image.open(SOURCE).convert("RGBA")
    alpha = source.getchannel("A")
    box = alpha.point(lambda value: 255 if value >= 96 else 0).getbbox()
    if box is None:
        raise SystemExit("正面原画に不透明画素がありません")

    # 現行主人公と同じく幅16px前後。上下に1pxずつ余白を残す。
    reduced = source.crop(box).resize((16, 30), Image.Resampling.BOX)
    palette_doc = json.loads(PALETTE.read_text())
    sprite_doc = json.loads(SPRITE_SOURCE.read_text())
    legend = sprite_doc["legend"]
    allowed = ("e", "+", "h", "H", "s", "S", "d", "D", "W", "b", "_")
    rgb = {
        glyph: tuple(round(value * 255) for value in palette_doc[legend[glyph]]["rgb"])
        for glyph in allowed
    }

    rows = [["." for _ in range(WIDTH)] for _ in range(HEIGHT)]
    x0 = (WIDTH - reduced.width) // 2
    y0 = 1
    for y in range(reduced.height):
        for x in range(reduced.width):
            red, green, blue, opacity = reduced.getpixel((x, y))
            if opacity < 112:
                continue
            color = (red, green, blue)
            glyph = classify(color, x, y, rgb)
            rows[y0 + y][x0 + x] = glyph

    # 24×32 PNGは実色、JSONは意味色。どちらも同じ画素配列から作る。
    image = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, glyph in enumerate(row):
            if glyph != ".":
                image.putpixel((x, y), (*rgb[glyph], 255))
    PNG.parent.mkdir(parents=True, exist_ok=True)
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    image.save(PNG)
    image.resize((WIDTH * 12, HEIGHT * 12), Image.Resampling.NEAREST).save(PREVIEW)

    candidate = {
        "version": 1,
        "note": (
            "元絵を参照して正面だけを作り直した24×32マスター候補。"
            "両手を服から分離した大きな色面にし、ディザ・孤立ノイズを使わない。"
        ),
        "paletteFile": "assets/kaidan.palette.json",
        "entityId": "kaidan.sprites",
        "legend": {glyph: legend[glyph] for glyph in allowed},
        "sprites": {
            "girl": {
                "note": "正面立ちdown1だけの造形確認用。採用時はこの1枚を歩行の母体にする。",
                "anchor": {"x": 0, "y": 0},
                "frames": {"down1": ["".join(row) for row in rows]},
            }
        },
    }
    JSON_OUT.write_text(json.dumps(candidate, ensure_ascii=False, indent=1) + "\n")
    print(PNG.relative_to(ROOT))
    print(JSON_OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
