#!/usr/bin/env python3
"""v1の鮮明さを保ち、全コマ共通の列変換で横の量感を17pxから19pxへ戻す。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import build_hero_v5_selected_side_walk as v1
from build_hero_compression_lab import PALETTE, NAMES


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "atelier/hero-v5-selected-side-walk-v2"
DEBUG = ROOT / "debug/atelier"
W, H = 24, 32
GLYPHS = "0123456789ABCDE"


def widen(frame: np.ndarray) -> np.ndarray:
    """全コマで同じ17→19列写像を使い、輪郭をぼかさず横幅だけ戻す。"""
    result = np.full_like(frame, -1)
    source = frame[:, 3:20]
    # 端を伸ばすのではなく、頭・胴の内部列を2列だけ複製する。
    # 顔の前端と髪の後端、足の接地中心は全コマで同じ写像になる。
    xmap = np.floor((np.arange(19) + 0.5) * 17 / 19).astype(int)
    result[:, 2:21] = source[:, xmap]
    # 腕の後ろにあった服の補完列は、拡幅すると白い四角として露出する。
    # 上半身の背面だけを削り、スカート裾の量感は残す。
    result[15:22, 16:] = -1
    return result


def image_of(labels: np.ndarray) -> Image.Image:
    return v1.image_of(labels)


def rows(labels: np.ndarray) -> list[str]:
    return ["".join("." if value < 0 else GLYPHS[int(value)] for value in row) for row in labels]


def build() -> dict[str, np.ndarray]:
    return {name: widen(frame) for name, frame in v1.build().items()}


def save(frames: dict[str, np.ndarray]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    images = {name: image_of(labels) for name, labels in frames.items()}
    for name, image in images.items():
        image.save(OUT / f"{name}.png")

    scale, label_h = 16, 26
    contact = Image.new("RGBA", (W * scale * 3, H * scale + label_h), (103, 131, 132, 255))
    draw = ImageDraw.Draw(contact)
    for col, name in enumerate(("side0", "side1", "side2")):
        x = col * W * scale
        draw.text((x + 6, 5), name, fill=(255, 248, 225, 255))
        contact.alpha_composite(images[name].resize((W * scale, H * scale), Image.Resampling.NEAREST), (x, label_h))
    contact.save(DEBUG / "hero-v5-selected-side-walk-v2.png")

    sequence = [images["side1"], images["side0"], images["side1"], images["side2"]]
    sequence = [image.resize((W * scale, H * scale), Image.Resampling.NEAREST) for image in sequence]
    sequence[0].save(
        DEBUG / "hero-v5-selected-side-walk-v2.gif",
        save_all=True,
        append_images=sequence[1:],
        duration=170,
        loop=0,
        disposal=2,
    )

    doc = {
        "version": 1,
        "note": "横向き原画の量感を残すため、鮮明なv1へ全コマ共通の17→19列写像を適用。再量子化・補間なし。assets未採用。",
        "entityId": "kaidan.hero.v5.selected-side-walk.v2",
        "palette": {name: {"rgb": [round(int(v) / 255, 8) for v in rgb]} for name, rgb in PALETTE.items()},
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            "selected": {
                "note": "立ち→片足→立ち→反対足。全コマ同一の横幅19px、頭部固定、上下動1px。",
                "anchor": {"x": 0, "y": 0},
                "frames": {name: rows(labels) for name, labels in frames.items()},
            }
        },
    }
    (OUT / "hero-v5-selected-side-walk-v2.sprite.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")


def main() -> None:
    frames = build()
    save(frames)
    print(OUT)


if __name__ == "__main__":
    main()
