#!/usr/bin/env python3
"""鮮明な24x32横向き骨格から、再縮小せず横歩行3コマを作る。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier/hero-rm2000-pose-candidates/side-hybrid.png"
OUT = ROOT / "atelier/hero-v5-selected-side-walk-v1"
DEBUG = ROOT / "debug/atelier"
W, H = 24, 32
GLYPHS = "0123456789ABCDE"
IDX = {name: i for i, name in enumerate(NAMES)}
INK = IDX["ink"]
SKIN = IDX["skin"]
SKIN_SHADE = IDX["skinShade"]
WHITE = IDX["white"]
WHITE_SHADE = IDX["whiteShade"]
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


def shift_down(labels: np.ndarray) -> np.ndarray:
    shifted = np.full_like(labels, -1)
    shifted[1:] = labels[:-1]
    return shifted


def clear(frame: np.ndarray, x0: int, y0: int, x1: int, y1: int) -> None:
    frame[y0:y1, x0:x1] = -1


def clean_neutral() -> np.ndarray:
    """既存の鮮明な横向き輪郭を保持し、腕と足だけ明示的に描き直す。"""
    frame = labels_of(SOURCE)
    draw_arm(frame, phase=0)
    draw_neutral_legs(frame)
    return frame


def draw_arm(frame: np.ndarray, phase: int, yoff: int = 0) -> None:
    """袖から切れない1本の腕。手先だけ左右へ1px振る。"""
    # 元の腕だけを消し、背後を服色で埋める。外側の輪郭は下で描き直す。
    y = yoff
    frame[17 + y:23 + y, 10:16] = WHITE
    frame[17 + y:23 + y, 10] = WHITE_SHADE

    # 袖は全コマで肩に固定する。
    frame[16 + y, 11:15] = [WHITE_SHADE, WHITE, WHITE, INK]
    frame[17 + y, 12:15] = [WHITE, WHITE, INK]

    if phase < 0:
        # 手先が進行方向（左）へ1px。上腕は同じ位置なので外れない。
        frame[18 + y, 11:15] = [INK, SKIN, SKIN, INK]
        frame[19 + y, 11:15] = [INK, SKIN, SKIN, INK]
        frame[20 + y, 10:14] = [INK, SKIN, SKIN, INK]
        frame[21 + y, 10:14] = [INK, SKIN_SHADE, SKIN, INK]
    elif phase > 0:
        # 手先が後ろ（右）へ1px。振幅は合計2pxに抑える。
        frame[18 + y, 12:15] = [SKIN, SKIN, INK]
        frame[19 + y, 12:15] = [SKIN, SKIN, INK]
        frame[20 + y, 12:16] = [INK, SKIN, SKIN, INK]
        frame[21 + y, 12:16] = [INK, SKIN, SKIN_SHADE, INK]
    else:
        frame[18 + y:21 + y, 12:15] = [SKIN, SKIN, INK]
        frame[21 + y, 12:15] = [SKIN_SHADE, SKIN, INK]


def draw_neutral_legs(frame: np.ndarray) -> None:
    """横向き立ち。脚を細線にせず、前後を重ねた5px塊にする。"""
    clear(frame, 5, 24, 18, 32)
    frame[24, 8:15] = [INK, INK, WHITE_SHADE, WHITE_SHADE, WHITE_SHADE, INK, INK]
    frame[25, 10:14] = [INK, SKIN, SKIN, INK]
    frame[26, 10:14] = [INK, SKIN, SKIN, INK]
    frame[27, 10:14] = [INK, WHITE, WHITE, INK]
    frame[28, 9:15] = [INK, SHOE_SHADE, SHOE, SHOE, SHOE, INK]
    frame[29, 8:15] = [INK, SHOE, SHOE_LIGHT, SHOE, SHOE, SHOE, INK]
    frame[30, 8:15] = INK


def draw_step_legs(frame: np.ndarray, near_forward: bool) -> None:
    """同じ開脚輪郭の中で前後脚の明暗を交換し、足の組み替えを見せる。"""
    clear(frame, 5, 25, 18, 32)

    # 左へ出た足。
    left_skin = SKIN if near_forward else SKIN_SHADE
    left_shoe = SHOE if near_forward else SHOE_SHADE
    frame[25, 9:12] = [INK, left_skin, INK]
    frame[26, 9:12] = [INK, left_skin, INK]
    frame[27, 9:12] = [INK, WHITE, INK]
    frame[28, 8:12] = [INK, left_shoe, left_shoe, INK]
    frame[29, 8:12] = [INK, SHOE, SHOE, INK]
    frame[30, 8:12] = INK

    # 右へ残る足。奥足のときは1px短くする。
    right_skin = SKIN_SHADE if near_forward else SKIN
    right_shoe = SHOE_SHADE if near_forward else SHOE
    frame[25, 12:15] = [INK, right_skin, INK]
    frame[26, 12:15] = [INK, right_skin, INK]
    frame[27, 12:15] = [INK, WHITE, INK]
    frame[28, 12:16] = [INK, right_shoe, right_shoe, INK]
    frame[29, 12:16] = [INK, right_shoe, right_shoe, INK]
    frame[30, 12:16] = INK


def build() -> dict[str, np.ndarray]:
    neutral = clean_neutral()

    left = shift_down(neutral)
    draw_arm(left, phase=1, yoff=1)
    draw_step_legs(left, near_forward=True)

    right = shift_down(neutral)
    draw_arm(right, phase=-1, yoff=1)
    draw_step_legs(right, near_forward=False)

    return {"side0": left, "side1": neutral, "side2": right}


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
    contact.save(DEBUG / "hero-v5-selected-side-walk-v1.png")

    sequence = [images["side1"], images["side0"], images["side1"], images["side2"]]
    sequence = [image.resize((W * scale, H * scale), Image.Resampling.NEAREST) for image in sequence]
    sequence[0].save(
        DEBUG / "hero-v5-selected-side-walk-v1.gif",
        save_all=True,
        append_images=sequence[1:],
        duration=170,
        loop=0,
        disposal=2,
    )

    doc = {
        "version": 1,
        "note": "鮮明な24x32横向き骨格へ、再縮小せず腕・足・縦1pxだけを機械変形した候補。assets未採用。",
        "entityId": "kaidan.hero.v5.selected-side-walk.v1",
        "palette": {name: {"rgb": [round(int(v) / 255, 8) for v in rgb]} for name, rgb in PALETTE.items()},
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            "selected": {
                "note": "立ち→片足→立ち→反対足。頭部固定、踏み出し時は縦+1px、腕は袖へ常時接続。",
                "anchor": {"x": 0, "y": 0},
                "frames": {name: rows(labels) for name, labels in frames.items()},
            }
        },
    }
    (OUT / "hero-v5-selected-side-walk-v1.sprite.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")


def main() -> None:
    frames = build()
    save(frames)
    print(OUT)


if __name__ == "__main__":
    main()
