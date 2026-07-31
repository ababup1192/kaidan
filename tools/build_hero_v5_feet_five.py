#!/usr/bin/env python3
"""採用前の正面候補に対し、脚・靴だけを24x32格子上で5案化する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier/hero-v5-semantic-front-five/01-base.png"
REFERENCE = ROOT / "atelier/hero-rm2000-nearest-ten/10-w19-xp4-y0.png"
OUT = ROOT / "atelier/hero-v5-feet-five"
DEBUG = ROOT / "debug/atelier"
W, H = 24, 32
GLYPHS = "0123456789ABCDE"
IDX = {name: i for i, name in enumerate(NAMES)}
INK = IDX["ink"]
SKIN = IDX["skin"]
WHITE = IDX["white"]
SHOE = IDX["shoe"]


def labels_of(image: Image.Image) -> np.ndarray:
    rgba = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    lookup = {tuple(rgb): i for i, rgb in enumerate(PAL)}
    labels = np.full((H, W), -1, dtype=np.int16)
    for y, x in zip(*np.where(rgba[..., 3] > 0)):
        labels[y, x] = lookup[tuple(rgba[y, x, :3])]
    return labels


def image_of(labels: np.ndarray) -> Image.Image:
    rgba = np.zeros((H, W, 4), dtype=np.uint8)
    mask = labels >= 0
    rgba[mask, :3] = PAL[labels[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def put(labels: np.ndarray, y: int, xs: range | tuple[int, ...], color: int) -> None:
    for x in xs:
        labels[y, x] = color


def clear(labels: np.ndarray, y: int, xs: range | tuple[int, ...]) -> None:
    for x in xs:
        labels[y, x] = -1


def build() -> dict[str, np.ndarray]:
    base = labels_of(Image.open(SOURCE))
    result: dict[str, np.ndarray] = {}

    # 1: 成功画像と同じ8px連続の黒い靴底。変更は中央2pxだけ。
    a = base.copy()
    put(a, 30, (10, 11), INK)
    result["01-reference-sole"] = a

    # 2: 左右の靴底を外へ1px。中央の2px間隔は残す。
    a = base.copy()
    put(a, 30, (6, 15), INK)
    result["02-wide-separated"] = a

    # 3: 外へ1px広げ、中央もつないだ最も安定した10px靴底。
    a = base.copy()
    put(a, 30, (6, 10, 11, 15), INK)
    result["03-wide-bridge"] = a

    # 4: 靴全体を外へ1px。足首は元の3pxを維持する。
    a = base.copy()
    put(a, 28, (6, 15), INK)
    put(a, 29, (6, 15), INK)
    put(a, 30, (6, 15), INK)
    result["04-wide-shoes"] = a

    # 5: 脚も3pxから4pxへ。左右の靴も外へ1px広げる。
    a = base.copy()
    for y, fill in ((25, SKIN), (26, SKIN), (27, WHITE)):
        clear(a, y, range(6, 16))
        put(a, y, (6, 9, 12, 15), INK)
        put(a, y, (7, 8, 13, 14), fill)
    put(a, 28, (6, 15), INK)
    put(a, 29, (6, 15), INK)
    put(a, 30, (6, 15), INK)
    # 靴の赤い面も左右1pxずつ広げ、黒枠だけの肥大化を避ける。
    put(a, 29, (7, 8, 9, 12, 13, 14), SHOE)
    result["05-thick-legs"] = a

    return result


def rows(labels: np.ndarray) -> list[str]:
    return ["".join("." if value < 0 else GLYPHS[int(value)] for value in row) for row in labels]


def save(result: dict[str, np.ndarray]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    for name, labels in result.items():
        image_of(labels).save(OUT / f"{name}.png")

    scale, label_h = 14, 26
    card_w = W * scale + 12
    sheet = Image.new("RGBA", (card_w * 7, H * scale + label_h), (103, 131, 132, 255))
    draw = ImageDraw.Draw(sheet)
    items = [
        ("REFERENCE", Image.open(REFERENCE).convert("RGBA")),
        ("UNEDITED", Image.open(SOURCE).convert("RGBA")),
        *((name, image_of(labels)) for name, labels in result.items()),
    ]
    for col, (name, image) in enumerate(items):
        x = col * card_w + 6
        draw.text((x, 5), name, fill=(255, 248, 225, 255))
        sheet.alpha_composite(
            image.resize((W * scale, H * scale), Image.Resampling.NEAREST),
            (x, label_h),
        )
    sheet.save(DEBUG / "hero-v5-feet-five.png")

    doc = {
        "version": 1,
        "note": "hero-v5正面01-baseの顔・髪・服・手を固定し、脚・靴だけを24x32上で再構築した5候補。assets未採用。",
        "entityId": "kaidan.hero.v5.feet-five",
        "palette": {
            name: {"rgb": [round(int(v) / 255, 8) for v in rgb]}
            for name, rgb in PALETTE.items()
        },
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            name: {
                "note": name,
                "anchor": {"x": 0, "y": 0},
                "frames": {"front": rows(labels)},
            }
            for name, labels in result.items()
        },
    }
    (OUT / "hero-v5-feet-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    result = build()
    save(result)
    print(OUT)


if __name__ == "__main__":
    main()
