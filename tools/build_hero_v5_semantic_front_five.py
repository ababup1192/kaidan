#!/usr/bin/env python3
"""現在のhero-v5マスターを意味色制約つきnearestで24x32へ落とす。"""

from __future__ import annotations

import json
from collections import Counter, deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, normalize


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier/hero-v5-compression-master/front-walk-v4-frame1.png"
REFERENCE = ROOT / "atelier/hero-rm2000-nearest-ten/10-w19-xp4-y0.png"
OUT = ROOT / "atelier/hero-v5-semantic-front-five"
DEBUG = ROOT / "debug/atelier"
W, H = 24, 32
CONTENT_W, CONTENT_H = 19, 31
GLYPHS = "0123456789ABCDE"

SPECS = [
    ("01-base", 0.40, 0.20),
    ("02-xp2", 0.20, 0.20),
    ("03-center", 0.00, 0.20),
    ("04-xm2", -0.20, 0.20),
    ("05-y-p3", 0.40, 0.30),
]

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
RED_COLORS = {SHOE, SHOE_LIGHT, SHOE_SHADE}
PROTECTED = {INK, EYE, EYE_LIGHT, BLUSH, SHOE, SHOE_LIGHT, SHOE_SHADE}


def crop_subject(image: Image.Image) -> Image.Image:
    rgba = image.convert("RGBA")
    box = rgba.getchannel("A").getbbox()
    if box is None:
        raise ValueError("source contains no subject")
    return rgba.crop(box)


def nearest_phase(source: Image.Image, phase_x: float, phase_y: float) -> Image.Image:
    arr = np.asarray(source.convert("RGBA"), dtype=np.uint8)
    sh, sw = arr.shape[:2]
    xs = np.floor((np.arange(CONTENT_W) + 0.5 + phase_x) * sw / CONTENT_W).astype(int)
    ys = np.floor((np.arange(CONTENT_H) + 0.5 + phase_y) * sh / CONTENT_H).astype(int)
    sampled = Image.fromarray(
        arr[np.clip(ys, 0, sh - 1)[:, None], np.clip(xs, 0, sw - 1)[None, :]],
        "RGBA",
    )
    return normalize(sampled, clean=False)


def labels_of(image: Image.Image) -> np.ndarray:
    rgba = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    labels = np.full(rgba.shape[:2], -1, dtype=np.int16)
    rgb_to_index = {tuple(rgb): i for i, rgb in enumerate(PAL)}
    for y, x in zip(*np.where(rgba[..., 3] >= 96)):
        labels[y, x] = rgb_to_index[tuple(rgba[y, x, :3])]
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


def near_value(labels: np.ndarray, y: int, x: int, values: set[int], radius: int = 1) -> bool:
    y0, y1 = max(0, y - radius), min(labels.shape[0], y + radius + 1)
    x0, x1 = max(0, x - radius), min(labels.shape[1], x + radius + 1)
    return any(int(v) in values for v in labels[y0:y1, x0:x1].flat)


def semantic_repair(labels: np.ndarray) -> np.ndarray:
    """領域外の意味色を禁止し、髪が靴の赤へ化けるのを防ぐ。"""
    out = labels.copy()
    edge = boundary(out >= 0)
    h, w = out.shape
    for y in range(h):
        for x in range(w):
            value = int(out[y, x])
            if value < 0:
                continue
            if edge[y, x]:
                out[y, x] = INK
                continue

            # 頭部。赤はすべて髪色へ戻す。内部の過剰な黒は、目・顔際以外を髪影へ戻す。
            if y <= 13:
                if value in RED_COLORS:
                    out[y, x] = HAIR_DEEP if value == SHOE_SHADE else HAIR
                elif value == INK and not near_value(out, y, x, {SKIN, SKIN_SHADE, BLUSH}, 1):
                    out[y, x] = HAIR_DEEP
                continue

            # 胴体では靴色・髪色を禁止。色の明るさに応じて服か肌へ戻す。
            if y <= 25:
                if value in RED_COLORS or value in HAIR_COLORS:
                    out[y, x] = SKIN_SHADE if near_value(out, y, x, {SKIN, SKIN_SHADE}, 1) else WHITE_SHADE
                continue

            # 脚と靴では髪色を禁止。靴の赤はここだけ許可する。
            if value in HAIR_COLORS:
                out[y, x] = SHOE_SHADE if y >= 28 else SKIN_SHADE

    return out


def remove_tiny_clusters(labels: np.ndarray, max_size: int = 1) -> np.ndarray:
    """意味を持たない単独色だけを周囲の多数色へ統合する。"""
    out = labels.copy()
    seen = np.zeros(labels.shape, dtype=bool)
    h, w = labels.shape
    for y in range(h):
        for x in range(w):
            color = int(labels[y, x])
            if color < 0 or color in PROTECTED or seen[y, x]:
                continue
            queue = deque([(y, x)])
            seen[y, x] = True
            group = []
            border = []
            while queue:
                yy, xx = queue.popleft()
                group.append((yy, xx))
                for ny, nx in ((yy - 1, xx), (yy + 1, xx), (yy, xx - 1), (yy, xx + 1)):
                    if not (0 <= ny < h and 0 <= nx < w):
                        continue
                    neighbor = int(labels[ny, nx])
                    if neighbor == color and not seen[ny, nx]:
                        seen[ny, nx] = True
                        queue.append((ny, nx))
                    elif neighbor >= 0 and neighbor != color:
                        border.append(neighbor)
            if len(group) <= max_size and border:
                replacement = Counter(border).most_common(1)[0][0]
                for yy, xx in group:
                    out[yy, xx] = replacement
    return out


def image_of(labels: np.ndarray) -> Image.Image:
    rgba = np.zeros((*labels.shape, 4), dtype=np.uint8)
    mask = labels >= 0
    rgba[mask, :3] = PAL[labels[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def place(content: Image.Image) -> Image.Image:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.alpha_composite(content, ((W - CONTENT_W) // 2, 0))
    return canvas


def build() -> dict[str, Image.Image]:
    source = crop_subject(Image.open(SOURCE))
    result = {}
    for name, phase_x, phase_y in SPECS:
        sampled = nearest_phase(source, phase_x, phase_y)
        labels = labels_of(sampled)
        labels = remove_tiny_clusters(semantic_repair(labels), 1)
        result[name] = place(image_of(labels))
    return result


def rows(image: Image.Image) -> list[str]:
    lookup = {tuple(rgb): GLYPHS[i] for i, rgb in enumerate(PAL)}
    rgba = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    return [
        "".join(
            "." if rgba[y, x, 3] == 0 else lookup[tuple(rgba[y, x, :3])]
            for x in range(W)
        )
        for y in range(H)
    ]


def save(result: dict[str, Image.Image]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    for name, image in result.items():
        image.save(OUT / f"{name}.png")

    scale, label_h = 14, 26
    card_w = W * scale + 12
    sheet = Image.new("RGBA", (card_w * 6, H * scale + label_h), (103, 131, 132, 255))
    draw = ImageDraw.Draw(sheet)
    items = [("REFERENCE", Image.open(REFERENCE).convert("RGBA")), *result.items()]
    for col, (name, image) in enumerate(items):
        x = col * card_w + 6
        draw.text((x, 5), name, fill=(255, 248, 225, 255))
        sheet.alpha_composite(
            image.resize((W * scale, H * scale), Image.Resampling.NEAREST),
            (x, label_h),
        )
    sheet.save(DEBUG / "hero-v5-semantic-front-five.png")

    doc = {
        "version": 1,
        "note": "現在のhero-v5マスターを意味領域制約・固定15色・19x31 nearestで作った正面5案。assets未採用。",
        "entityId": "kaidan.hero.v5.semantic-front-five",
        "palette": {
            name: {"rgb": [round(int(v) / 255, 8) for v in rgb]}
            for name, rgb in PALETTE.items()
        },
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": {
            name: {
                "note": f"phase=({phase_x:+.2f},{phase_y:+.2f})。髪・服・肌・靴の意味色を分離。",
                "anchor": {"x": 0, "y": 0},
                "frames": {"front": rows(result[name])},
            }
            for name, phase_x, phase_y in SPECS
        },
    }
    (OUT / "hero-v5-semantic-front-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    result = build()
    save(result)
    print(OUT)


if __name__ == "__main__":
    main()
