#!/usr/bin/env python3
"""顔を拡大せず、髪・服・足を24x32上で意味単位に描き直す横歩行。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import build_hero_v5_selected_side_walk as old
from build_hero_compression_lab import PALETTE, PAL, NAMES


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier/hero-rm2000-pose-candidates/side-hybrid.png"
OUT = ROOT / "atelier/hero-v5-selected-side-walk-v3"
DEBUG = ROOT / "debug/atelier"
W, H = 24, 32
GLYPHS = "0123456789ABCDE"
IDX = {name: i for i, name in enumerate(NAMES)}
INK = IDX["ink"]
HAIR_DEEP = IDX["hairDeep"]
HAIR = IDX["hair"]
HAIR_SHINE = IDX["hairShine"]
SKIN = IDX["skin"]
SKIN_SHADE = IDX["skinShade"]
WHITE = IDX["white"]
WHITE_SHADE = IDX["whiteShade"]
ACCENT = IDX["accent"]
SHOE = IDX["shoe"]
SHOE_LIGHT = IDX["shoeLight"]
SHOE_SHADE = IDX["shoeShade"]


def labels_of(path: Path) -> np.ndarray:
    rgba = np.asarray(Image.open(path).convert("RGBA"), dtype=np.uint8)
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


def head(yoff: int) -> np.ndarray:
    """顔は旧17px版の列を一切拡大せず、そのまま使う。"""
    source = labels_of(SOURCE)
    frame = np.full_like(source, -1)
    frame[yoff:13 + yoff] = source[:13]
    return frame


def put(frame: np.ndarray, y: int, x: int, values: list[int] | np.ndarray) -> None:
    frame[y, x:x + len(values)] = values


def draw_body(frame: np.ndarray, yoff: int, arm_phase: int) -> None:
    """服は輪郭・白・薄青だけで再構成し、混色を持ち込まない。"""
    y = yoff
    # 首と襟。
    put(frame, 13 + y, 8, [INK, SKIN, SKIN, SKIN_SHADE, INK])
    # 首の直下で肩を一気に左右へ広げる。胴体の途中から肩を生やさない。
    put(frame, 14 + y, 6, [INK, ACCENT, WHITE_SHADE, WHITE, WHITE, WHITE, WHITE, WHITE_SHADE, INK])
    put(frame, 15 + y, 6, [INK, ACCENT, WHITE_SHADE, WHITE, WHITE, WHITE, WHITE, WHITE_SHADE, INK])

    # 上半身からスカート。左端の薄青は一続きの影、内部は白一面。
    body_rows = {
        # 肩より胴を1px内側へ戻し、肩→胴の段差を見せる。
        16: (7, [INK, WHITE_SHADE, WHITE, WHITE, WHITE, WHITE, WHITE_SHADE, WHITE, INK]),
        17: (7, [INK, WHITE_SHADE, WHITE, WHITE, WHITE, WHITE, WHITE_SHADE, WHITE, INK]),
        18: (7, [INK, WHITE_SHADE, WHITE_SHADE, WHITE_SHADE, WHITE_SHADE, WHITE_SHADE, WHITE_SHADE, WHITE, INK]),
        19: (7, [INK, WHITE_SHADE, WHITE, ACCENT, WHITE, WHITE, WHITE_SHADE, WHITE, INK]),
        20: (6, [INK, WHITE_SHADE, WHITE, ACCENT, WHITE, WHITE, WHITE, WHITE_SHADE, WHITE, WHITE, INK]),
        21: (6, [INK, WHITE_SHADE, WHITE, ACCENT, WHITE, WHITE, WHITE, WHITE_SHADE, WHITE, WHITE, INK]),
        22: (5, [INK, WHITE_SHADE, WHITE_SHADE, WHITE, ACCENT, WHITE, WHITE, WHITE, WHITE_SHADE, WHITE, WHITE, INK]),
        23: (5, [INK, WHITE_SHADE, WHITE, WHITE, WHITE_SHADE, WHITE, WHITE, WHITE, WHITE_SHADE, WHITE, WHITE, INK]),
        24: (6, [INK, INK, WHITE_SHADE, ACCENT, WHITE_SHADE, WHITE, WHITE_SHADE, ACCENT, INK, INK]),
    }
    for yy, (x, values) in body_rows.items():
        put(frame, yy + y, x, values)

    # 袖は首直下の肩端から始める。そこから上腕→前腕を連続させる。
    put(frame, 14 + y, 12, [ACCENT, WHITE, WHITE, INK])
    put(frame, 15 + y, 12, [ACCENT, WHITE_SHADE, SKIN_SHADE, INK])
    put(frame, 16 + y, 13, [INK, SKIN, INK])
    put(frame, 17 + y, 13, [INK, SKIN, INK])
    hand_x = 12 if arm_phase < 0 else 14 if arm_phase > 0 else 13
    put(frame, 18 + y, hand_x, [INK, SKIN, INK])
    put(frame, 19 + y, hand_x, [INK, SKIN, INK])
    put(frame, 20 + y, hand_x, [INK, SKIN_SHADE, INK])

    # スカート外周は服影でなく黒1px。裾も連続した黒線で閉じる。
    frame[20 + y, 6] = INK
    frame[20 + y, 16] = INK
    frame[21 + y, 6] = INK
    frame[21 + y, 16] = INK
    frame[22 + y, 5] = INK
    frame[22 + y, 16] = INK
    frame[23 + y, 5] = INK
    frame[23 + y, 16] = INK
    frame[24 + y, 6:16] = INK


def draw_neutral_legs(frame: np.ndarray) -> None:
    """輪郭込み4px幅。原画の太い一体感を残す。"""
    put(frame, 25, 10, [INK, SKIN, SKIN, INK])
    put(frame, 26, 10, [INK, SKIN, SKIN, INK])
    put(frame, 27, 10, [INK, WHITE, WHITE, INK])
    put(frame, 28, 9, [INK, SHOE_SHADE, SHOE, SHOE, INK])
    put(frame, 29, 8, [INK, SHOE, SHOE_LIGHT, SHOE, SHOE, SHOE, INK])
    put(frame, 30, 8, [INK] * 7)


def draw_step_legs(frame: np.ndarray, left_near: bool) -> None:
    """両足とも4px幅。輪郭を細くせず、明暗だけ前後交換する。"""
    ls = SKIN if left_near else SKIN_SHADE
    rs = SKIN_SHADE if left_near else SKIN
    lc = SHOE if left_near else SHOE_SHADE
    rc = SHOE_SHADE if left_near else SHOE

    for yy in (25, 26):
        put(frame, yy, 8, [INK, ls, ls, INK])
        put(frame, yy, 12, [INK, rs, rs, INK])
    put(frame, 27, 8, [INK, WHITE, WHITE, INK])
    put(frame, 27, 12, [INK, WHITE_SHADE, WHITE, INK])
    put(frame, 28, 7, [INK, lc, lc, lc, INK])
    put(frame, 28, 12, [INK, rc, rc, rc, INK])
    put(frame, 29, 7, [INK, lc, lc, lc, INK])
    put(frame, 29, 12, [INK, rc, rc, rc, INK])
    put(frame, 30, 7, [INK] * 5)
    put(frame, 30, 12, [INK] * 5)


def build() -> dict[str, np.ndarray]:
    neutral = head(0)
    draw_body(neutral, 0, 0)
    draw_neutral_legs(neutral)

    first = head(1)
    draw_body(first, 1, 1)
    draw_step_legs(first, True)

    second = head(1)
    draw_body(second, 1, -1)
    draw_step_legs(second, False)
    return {"side0": first, "side1": neutral, "side2": second}


def rows(labels: np.ndarray) -> list[str]:
    return ["".join("." if value < 0 else GLYPHS[int(value)] for value in row) for row in labels]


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
    contact.save(DEBUG / "hero-v5-selected-side-walk-v3.png")

    sequence = [images["side1"], images["side0"], images["side1"], images["side2"]]
    sequence = [image.resize((W * scale, H * scale), Image.Resampling.NEAREST) for image in sequence]
    sequence[0].save(
        DEBUG / "hero-v5-selected-side-walk-v3.gif",
        save_all=True,
        append_images=sequence[1:],
        duration=170,
        loop=0,
        disposal=2,
    )

    doc = {
        "version": 1,
        "note": "顔を17px版のまま固定し、後ろ髪・3色の服・4px幅の足を24x32上で直接再構成。assets未採用。",
        "entityId": "kaidan.hero.v5.selected-side-walk.v3",
        "palette": {name: {"rgb": [round(int(v) / 255, 8) for v in rgb]} for name, rgb in PALETTE.items()},
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            "selected": {
                "note": "顔拡大なし。服はink/white/whiteShade、両足は輪郭込み4px幅。",
                "anchor": {"x": 0, "y": 0},
                "frames": {name: rows(labels) for name, labels in frames.items()},
            }
        },
    }
    (OUT / "hero-v5-selected-side-walk-v3.sprite.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")


def main() -> None:
    frames = build()
    save(frames)
    print(OUT)


if __name__ == "__main__":
    main()
