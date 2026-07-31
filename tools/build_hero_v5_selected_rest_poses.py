#!/usr/bin/env python3
"""現在の固定15色・黒1px輪郭で、座り込み3コマと倒れを再構成する。"""

from __future__ import annotations

import json
from collections import Counter, deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES


ROOT = Path(__file__).resolve().parents[1]
SIT_SOURCES = [
    ROOT / "atelier/hero-rm2000-pose-candidates/sit-skirt-a.png",
    ROOT / "atelier/hero-rm2000-pose-candidates/sit-skirt-b.png",
    ROOT / "atelier/hero-rm2000-pose-candidates/sit-skirt-c.png",
]
LYING_SOURCE = ROOT / "atelier/hero-rm2000-final10/lying.png"
FRONT_SOURCE = ROOT / "atelier/hero-v5-selected-front-walk-v2/front1.png"
OUT = ROOT / "atelier/hero-v5-selected-rest-poses-v1"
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
BLUSH = IDX["blush"]
EYE = IDX["eye"]
EYE_LIGHT = IDX["eyeLight"]
WHITE = IDX["white"]
WHITE_SHADE = IDX["whiteShade"]
ACCENT = IDX["accent"]
SHOE = IDX["shoe"]
SHOE_LIGHT = IDX["shoeLight"]
SHOE_SHADE = IDX["shoeShade"]
HAIR_COLORS = {HAIR_DEEP, HAIR, HAIR_SHINE}
SHOE_COLORS = {SHOE, SHOE_LIGHT, SHOE_SHADE}


def labels_of(path: Path) -> np.ndarray:
    rgba = np.asarray(Image.open(path).convert("RGBA"), dtype=np.uint8)
    lookup = {tuple(rgb): i for i, rgb in enumerate(PAL)}
    labels = np.full((H, W), -1, dtype=np.int16)
    for y, x in zip(*np.where(rgba[..., 3] > 0)):
        labels[y, x] = lookup[tuple(rgba[y, x, :3])]
    return labels


def boundary(mask: np.ndarray) -> np.ndarray:
    padded = np.pad(mask, 1, constant_values=False)
    surrounded = (
        padded[:-2, 1:-1]
        & padded[2:, 1:-1]
        & padded[1:-1, :-2]
        & padded[1:-1, 2:]
    )
    return mask & ~surrounded


def image_of(labels: np.ndarray) -> Image.Image:
    rgba = np.zeros((H, W, 4), dtype=np.uint8)
    mask = labels >= 0
    rgba[mask, :3] = PAL[labels[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def labels_from_image(image: Image.Image) -> np.ndarray:
    rgba = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    lookup = {tuple(rgb): i for i, rgb in enumerate(PAL)}
    labels = np.full((H, W), -1, dtype=np.int16)
    for y, x in zip(*np.where(rgba[..., 3] > 0)):
        labels[y, x] = lookup[tuple(rgba[y, x, :3])]
    return labels


def rotate_head(selected_head: np.ndarray, angle: float) -> np.ndarray:
    """首の付け根(x=11.5,y=18)を固定し、頭だけを4倍nearestで回転する。"""
    canvas = np.full((H, W), -1, dtype=np.int16)
    canvas[4:18] = selected_head
    if angle == 0.0:
        return canvas
    scale = 4
    large = image_of(canvas).resize((W * scale, H * scale), Image.Resampling.NEAREST)
    rotated = large.rotate(
        angle,
        resample=Image.Resampling.NEAREST,
        center=(11.5 * scale, 18.0 * scale),
        expand=False,
    )
    small = rotated.resize((W, H), Image.Resampling.NEAREST)
    return labels_from_image(small)


def yaw_head(selected_head: np.ndarray, direction: int) -> np.ndarray:
    """外周を固定し、奥側の目・頬・前髪だけを狭めて左右の3/4顔を作る。"""
    head = selected_head.copy()
    if direction < 0:
        # 左向き: 右側が奥。右目と右頬を1px狭め、前髪を1px被せる。
        head[8:11, 14] = SKIN
        head[9:11, 13] = EYE
        head[11, 13] = BLUSH
        head[11, 14] = SKIN
        head[8, 14] = HAIR_DEEP
    elif direction > 0:
        # 右向き: 左側が奥。同じ変更を左右反転する。
        head[8:11, 7] = SKIN
        head[9:11, 8] = EYE
        head[11, 7] = SKIN
        head[11, 8] = BLUSH
        head[8, 7] = HAIR_DEEP
    return head


def clean_sit(source: np.ndarray) -> np.ndarray:
    out = source.copy()
    for y in range(H):
        for x in range(W):
            value = int(out[y, x])
            if value < 0:
                continue
            if y <= 18:
                # 座り原画の髪へ混入した靴の赤・服の青を髪色へ戻す。
                if value in SHOE_COLORS:
                    out[y, x] = HAIR_DEEP if value == SHOE_SHADE else HAIR
                elif value == ACCENT and y <= 17:
                    out[y, x] = HAIR_SHINE if x < 12 else HAIR_DEEP
            else:
                # 座りでは靴を見せない。スカート内の髪色・赤を服影へ統合する。
                if value in SHOE_COLORS or value in HAIR_COLORS:
                    out[y, x] = WHITE_SHADE

    # 頭と体をそれぞれ黒1pxで閉じ、顔内部や服内部まで黒くしない。
    head_edge = boundary((out >= 0) & (np.indices(out.shape)[0] <= 18))
    body_edge = boundary((out >= 0) & (np.indices(out.shape)[0] >= 18))
    out[head_edge | body_edge] = INK

    # 服は大きな影だけを残す。腰帯・左右の折り目・裾線。
    out[19, 8:16] = [INK, ACCENT, WHITE_SHADE, WHITE, WHITE, WHITE_SHADE, ACCENT, INK]
    out[20, 8:16] = [INK, WHITE_SHADE, WHITE, WHITE, WHITE, WHITE, WHITE_SHADE, INK]
    for y in range(21, 27):
        if out[y, 8] >= 0:
            out[y, 8] = ACCENT
        if out[y, 15] >= 0:
            out[y, 15] = WHITE_SHADE
    # スカート外周と裾は黒を優先する。
    yy = np.indices(out.shape)[0]
    skirt = (out >= 0) & (yy >= 20)
    # 上端は胴と連続する内部なので黒くしない。左右と裾だけを縁取る。
    out[boundary(skirt) & (yy > 20)] = INK
    return out


def build_sit() -> dict[str, np.ndarray]:
    body = clean_sit(labels_of(SIT_SOURCES[0]))[19:].copy()
    selected_head = labels_of(FRONT_SOURCE)[:14]
    result = {}
    for name in ("wake0", "wake1", "wake2"):
        frame = np.full((H, W), -1, dtype=np.int16)
        # 採用版は回転なしの静止画。実行側が3コマを送っても見た目は変えない。
        frame[4:18] = selected_head
        # 首は全コマ同じ座標へ固定する。
        frame[18, 9:14] = [INK, SKIN, SKIN, SKIN_SHADE, INK]
        # 首から下は完全固定。
        frame[19:] = body
        result[name] = frame
    return result


def clean_lying(source: np.ndarray) -> np.ndarray:
    out = source.copy()
    for y in range(H):
        for x in range(W):
            value = int(out[y, x])
            if value < 0:
                continue
            if x <= 10:
                # 頭側。赤ノイズだけ髪へ戻し、白い髪飾りと肌・閉じ目は残す。
                if value in SHOE_COLORS:
                    out[y, x] = HAIR_DEEP if value == SHOE_SHADE else HAIR
                elif value == ACCENT and y >= 24:
                    out[y, x] = HAIR_DEEP
            elif x <= 20:
                # 胴・脚。髪色を服影へ、赤を肌影へ整理する。
                if value in HAIR_COLORS:
                    out[y, x] = WHITE_SHADE
                elif value in SHOE_COLORS:
                    out[y, x] = SKIN_SHADE if x >= 16 else WHITE_SHADE
            # x>=21の赤靴だけは保持する。

    # 横倒れ全体の外周を黒1pxで閉じる。
    out[boundary(out >= 0)] = INK

    # 服の色面を白・薄青・濃青に限定。胴中央は白、下面へ影を置く。
    for y in range(24, 30):
        for x in range(10, 17):
            if out[y, x] >= 0 and out[y, x] not in (INK, SKIN, SKIN_SHADE):
                out[y, x] = WHITE_SHADE if y >= 28 or x <= 11 else WHITE
    # 閉じ目は短い黒線として明示する。
    out[27, 6:8] = INK
    return out


def enlarge_lying_height(source: np.ndarray) -> np.ndarray:
    """横幅・接地位置を保ち、13px高の倒れ姿を19px高へnearest拡大する。"""
    box_rows = np.where(np.any(source >= 0, axis=1))[0]
    y0, y1 = int(box_rows[0]), int(box_rows[-1]) + 1
    crop = source[y0:y1]
    target_h = min(19, H)
    ymap = np.floor((np.arange(target_h) + 0.5) * crop.shape[0] / target_h).astype(int)
    scaled = crop[np.clip(ymap, 0, crop.shape[0] - 1)]
    out = np.full_like(source, -1)
    out[H - target_h:H] = scaled
    # 拡大後の最外周だけを黒で閉じ直す。
    out[boundary(out >= 0)] = INK
    # 閉じ目は太らせず、1px高の短い線へ戻す。
    out[24:27, 5:9] = np.where(out[24:27, 5:9] >= 0, SKIN, -1)
    out[25, 6:8] = INK
    return out


def build() -> dict[str, np.ndarray]:
    frames = build_sit()
    frames["lying"] = enlarge_lying_height(clean_lying(labels_of(LYING_SOURCE)))
    return frames


def rows(labels: np.ndarray) -> list[str]:
    return ["".join("." if value < 0 else GLYPHS[int(value)] for value in row) for row in labels]


def save(frames: dict[str, np.ndarray]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    images = {name: image_of(labels) for name, labels in frames.items()}
    for name, image in images.items():
        image.save(OUT / f"{name}.png")

    scale, label_h = 16, 26
    order = ("wake0", "wake1", "wake2", "lying")
    contact = Image.new("RGBA", (W * scale * len(order), H * scale + label_h), (103, 131, 132, 255))
    draw = ImageDraw.Draw(contact)
    for col, name in enumerate(order):
        x = col * W * scale
        draw.text((x + 6, 5), name, fill=(255, 248, 225, 255))
        contact.alpha_composite(images[name].resize((W * scale, H * scale), Image.Resampling.NEAREST), (x, label_h))
    contact.save(DEBUG / "hero-v5-selected-rest-poses-v1.png")

    sequence = [images["wake0"], images["wake1"], images["wake2"], images["wake1"]]
    sequence = [image.resize((W * scale, H * scale), Image.Resampling.NEAREST) for image in sequence]
    sequence[0].save(
        DEBUG / "hero-v5-selected-sit-shake-v1.gif",
        save_all=True,
        append_images=sequence[1:],
        duration=210,
        loop=0,
        disposal=2,
    )

    doc = {
        "version": 1,
        "note": "現在の固定15色・黒1px輪郭で座り込み3コマと閉じ目の倒れを整理した候補。assets未採用。",
        "entityId": "kaidan.hero.v5.selected-rest-poses.v1",
        "palette": {name: {"rgb": [round(int(v) / 255, 8) for v in rgb]} for name, rgb in PALETTE.items()},
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            "selected": {
                "note": "wake0/1/2は同一の座り静止画。lyingは閉じ目。",
                "anchor": {"x": 0, "y": 0},
                "frames": {name: rows(labels) for name, labels in frames.items()},
            }
        },
    }
    (OUT / "hero-v5-selected-rest-poses-v1.sprite.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")


def main() -> None:
    frames = build()
    save(frames)
    print(OUT)


if __name__ == "__main__":
    main()
