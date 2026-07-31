#!/usr/bin/env python3
"""選定顔05-y-p3と選定体05-thick-legsから正面歩行を機械生成する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES


ROOT = Path(__file__).resolve().parents[1]
FACE = ROOT / "atelier/hero-v5-semantic-front-five/05-y-p3.png"
BODY = ROOT / "atelier/hero-v5-feet-five/05-thick-legs.png"
STEP_LEFT = ROOT / "atelier/hero-v5-fixed15-nearest-five/01-exact/front0.png"
STEP_RIGHT = ROOT / "atelier/hero-v5-fixed15-nearest-five/01-exact/front2.png"
OUT = ROOT / "atelier/hero-v5-selected-front-walk-v2"
DEBUG = ROOT / "debug/atelier"
W, H = 24, 32
GLYPHS = "0123456789ABCDE"
IDX = {name: i for i, name in enumerate(NAMES)}
INK = IDX["ink"]
SKIN = IDX["skin"]
WHITE = IDX["white"]
SHOE = IDX["shoe"]
HAIR_DEEP = IDX["hairDeep"]
HAIR = IDX["hair"]
WHITE_SHADE = IDX["whiteShade"]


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


def selected_neutral() -> np.ndarray:
    face = labels_of(FACE)
    body = labels_of(BODY)
    result = body.copy()
    # 0..13行は選定顔、14行目以降は選定体。首は体側に含める。
    result[:14] = face[:14]
    refine_hair(result)
    draw_neutral_legs(result)
    draw_arms(result, 17, 17)
    return result


def refine_hair(frame: np.ndarray) -> None:
    """元のボブ輪郭を保ったまま、大きな白塊だけを小さな髪飾りへ直す。"""
    # 旧アクセサリーの白面をいったん髪色へ戻す。
    for y in range(1, 6):
        for x in range(13, 19):
            if frame[y, x] in (WHITE, WHITE_SHADE):
                frame[y, x] = HAIR
    # 小さな白い結び飾り。黒1pxで髪から分離する。
    frame[2, 16:19] = [INK, WHITE, INK]
    frame[3, 15:19] = [INK, WHITE, WHITE_SHADE, INK]
    frame[4, 16:19] = [INK, WHITE, INK]


def shift_down(labels: np.ndarray) -> np.ndarray:
    shifted = np.full_like(labels, -1)
    shifted[1:] = labels[:-1]
    return shifted


def clear_box(labels: np.ndarray, x0: int, y0: int, x1: int, y1: int) -> None:
    labels[y0:y1, x0:x1] = -1


def draw_arms(frame: np.ndarray, left_y: int, right_y: int) -> None:
    """参照画像のように、肌1px＋外縁1pxで細い両腕を明示する。"""
    clear_box(frame, 4, 18, 6, 25)
    clear_box(frame, 16, 18, 18, 25)
    # 左腕は外側が黒、内側が肌。x=6の服輪郭へ接続する。
    frame[left_y:left_y + 4, 4] = INK
    frame[left_y:left_y + 4, 5] = SKIN
    frame[left_y + 4, 4:6] = INK
    # 右腕は左右を反転。x=15の服輪郭へ接続する。
    frame[right_y:right_y + 4, 16] = SKIN
    frame[right_y:right_y + 4, 17] = INK
    frame[right_y + 4, 16:18] = INK


def draw_left_step(frame: np.ndarray) -> None:
    """脚は垂直のまま、左靴だけ1px低くして前足を表す。"""
    clear_box(frame, 5, 26, 17, 32)

    # 左脚: 選定体と同じ4px幅。前足でも横へは広げない。
    frame[26, 6:10] = [INK, SKIN, SKIN, INK]
    frame[27, 6:10] = [INK, SKIN, SKIN, INK]
    frame[28, 6:10] = [INK, WHITE, WHITE, INK]
    frame[29, 6:10] = [INK, SHOE, SHOE, INK]
    frame[30, 6:10] = [INK, SHOE, SHOE, INK]
    frame[31, 6:10] = INK

    # 右脚: 奥足なので1px高く終わる。
    frame[26, 12:16] = [INK, SKIN, SKIN, INK]
    frame[27, 12:16] = [INK, WHITE, WHITE, INK]
    frame[28, 12:16] = [INK, SHOE, SHOE, INK]
    frame[29, 12:16] = [INK, SHOE, SHOE, INK]
    frame[30, 12:16] = INK


def draw_neutral_legs(frame: np.ndarray) -> None:
    """左足コマと同じ脚列を使い、左右同じ高さの立ち足を作る。"""
    clear_box(frame, 5, 25, 17, 32)
    for x0 in (6, 12):
        frame[25, x0:x0 + 4] = [INK, SKIN, SKIN, INK]
        frame[26, x0:x0 + 4] = [INK, SKIN, SKIN, INK]
        frame[27, x0:x0 + 4] = [INK, WHITE, WHITE, INK]
        frame[28, x0:x0 + 4] = [INK, SHOE, SHOE, INK]
        frame[29, x0:x0 + 4] = [INK, SHOE, SHOE, INK]
        frame[30, x0:x0 + 4] = INK


def draw_right_step(frame: np.ndarray) -> None:
    """脚列を動かさず、左足コマの上下関係だけを左右交換する。"""
    clear_box(frame, 5, 26, 17, 32)

    # 左脚: 奥足なので1px高く終わる。
    frame[26, 6:10] = [INK, SKIN, SKIN, INK]
    frame[27, 6:10] = [INK, WHITE, WHITE, INK]
    frame[28, 6:10] = [INK, SHOE, SHOE, INK]
    frame[29, 6:10] = [INK, SHOE, SHOE, INK]
    frame[30, 6:10] = INK

    # 右脚: 前足なので1px低い。X位置は立ち足と同じ。
    frame[26, 12:16] = [INK, SKIN, SKIN, INK]
    frame[27, 12:16] = [INK, SKIN, SKIN, INK]
    frame[28, 12:16] = [INK, WHITE, WHITE, INK]
    frame[29, 12:16] = [INK, SHOE, SHOE, INK]
    frame[30, 12:16] = [INK, SHOE, SHOE, INK]
    frame[31, 12:16] = INK


def build() -> dict[str, np.ndarray]:
    neutral = selected_neutral()
    left = shift_down(neutral)
    # 体の基準位置は+1px。右手だけさらに1px下げて小さく逆位相を付ける。
    draw_arms(left, 18, 19)
    draw_left_step(left)

    right = shift_down(neutral)
    draw_arms(right, 19, 18)
    draw_right_step(right)

    return {"front0": left, "front1": neutral, "front2": right}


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
    for col, name in enumerate(("front0", "front1", "front2")):
        x = col * W * scale
        draw.text((x + 6, 5), name, fill=(255, 248, 225, 255))
        contact.alpha_composite(
            images[name].resize((W * scale, H * scale), Image.Resampling.NEAREST),
            (x, label_h),
        )
    contact.save(DEBUG / "hero-v5-selected-front-walk-v2.png")

    sequence = [images["front1"], images["front0"], images["front1"], images["front2"]]
    sequence = [im.resize((W * scale, H * scale), Image.Resampling.NEAREST) for im in sequence]
    sequence[0].save(
        DEBUG / "hero-v5-selected-front-walk-v2.gif",
        save_all=True,
        append_images=sequence[1:],
        duration=170,
        loop=0,
        disposal=2,
    )

    doc = {
        "version": 1,
        "note": "顔05-y-p3と体05-thick-legsを合成し、腕・脚・縦1pxだけを機械変形した正面歩行。assets未採用。",
        "entityId": "kaidan.hero.v5.selected-front-walk.v2",
        "palette": {
            name: {"rgb": [round(int(v) / 255, 8) for v in rgb]}
            for name, rgb in PALETTE.items()
        },
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            "selected": {
                "note": "立ち→左足→立ち→右足。顔形状固定、踏み出し時は縦+1px。",
                "anchor": {"x": 0, "y": 0},
                "frames": {name: rows(labels) for name, labels in frames.items()},
            }
        },
    }
    (OUT / "hero-v5-selected-front-walk-v2.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    frames = build()
    save(frames)
    print(OUT)


if __name__ == "__main__":
    main()
