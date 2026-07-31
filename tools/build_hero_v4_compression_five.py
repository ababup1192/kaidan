#!/usr/bin/env python3
"""高解像度アニメを圧縮耐性マスター経由で24x32へ落とす5方式。"""

from __future__ import annotations

import json
from collections import Counter, deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_v4_nearest_five import GROUPS, union_crop


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "atelier" / "hero-v4-compression-five"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32
EMPTY = -1
GLYPHS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

# 今回の原画に合わせた意味色。橙の髪を赤へ転ばせず、旧10番と同程度の面数に戻す。
COLOR_NAMES = [
    "ink", "hairDeep", "hairShade", "hair", "hairLight",
    "skinShade", "skin", "skinLight",
    "whiteDeep", "whiteShade", "white",
    "shoeDeep", "shoe", "shoeLight",
]
PAL = np.array([
    (35, 15, 10),
    (78, 25, 5),
    (126, 43, 3),
    (194, 75, 2),
    (247, 137, 14),
    (218, 131, 68),
    (255, 204, 145),
    (255, 231, 195),
    (133, 161, 178),
    (204, 219, 227),
    (252, 251, 246),
    (105, 13, 7),
    (210, 30, 8),
    (255, 76, 10),
], dtype=np.uint8)

INK = 0
PROTECTED = {INK, 11, 12, 13}
SUBSET_12 = np.array([0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12], dtype=np.int16)
SUBSET_10 = np.array([0, 1, 3, 4, 5, 6, 9, 10, 11, 12], dtype=np.int16)

SIZES = {
    "front": (19, 31), "side": (15, 31), "back": (18, 31),
    "sit": (23, 25), "lying": (23, 12),
}

METHODS = [
    "01-semantic14",
    "02-master2x-clean",
    "03-flat12",
    "04-outline-lock",
    "05-flat10-cluster",
]


def load_groups() -> dict[str, list[Image.Image]]:
    return {
        name: union_crop([Image.open(path).convert("RGBA") for path in paths])
        for name, paths in GROUPS.items()
    }


def nearest_sample(source: Image.Image, width: int, height: int,
                   phase_x: float = 0.4, phase_y: float = 0.0) -> Image.Image:
    arr = np.asarray(source.convert("RGBA"), dtype=np.uint8)
    sh, sw = arr.shape[:2]
    xs = np.floor((np.arange(width) + 0.5 + phase_x) * sw / width).astype(int)
    ys = np.floor((np.arange(height) + 0.5 + phase_y) * sh / height).astype(int)
    return Image.fromarray(
        arr[np.clip(ys, 0, sh - 1)[:, None], np.clip(xs, 0, sw - 1)[None, :]],
        "RGBA",
    )


def labels_of(image: Image.Image, subset: np.ndarray | None = None) -> np.ndarray:
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    labels = np.full(arr.shape[:2], EMPTY, dtype=np.int16)
    mask = arr[..., 3] >= 96
    choices = np.arange(len(PAL), dtype=np.int16) if subset is None else subset
    rgb = arr[..., :3][mask].astype(np.int32)
    colors = PAL[choices].astype(np.int32)
    distance = ((rgb[:, None, :] - colors[None, :, :]) ** 2).sum(axis=2)
    labels[mask] = choices[distance.argmin(axis=1)]
    return labels


def boundary(mask: np.ndarray) -> np.ndarray:
    padded = np.pad(mask, 1, constant_values=False)
    inside = padded[1:-1, 1:-1]
    surrounded = (padded[:-2, 1:-1] & padded[2:, 1:-1] &
                  padded[1:-1, :-2] & padded[1:-1, 2:])
    return inside & ~surrounded


def lock_outline(labels: np.ndarray) -> np.ndarray:
    out = labels.copy()
    out[boundary(labels != EMPTY)] = INK
    return out


def clean_isolated(labels: np.ndarray, passes: int = 1) -> np.ndarray:
    out = labels.copy()
    for _ in range(passes):
        src = out.copy()
        for y in range(1, src.shape[0] - 1):
            for x in range(1, src.shape[1] - 1):
                value = int(src[y, x])
                if value == EMPTY or value in PROTECTED:
                    continue
                neighbors = [int(src[y - 1, x]), int(src[y + 1, x]),
                             int(src[y, x - 1]), int(src[y, x + 1])]
                neighbors = [n for n in neighbors if n != EMPTY]
                if neighbors and value not in neighbors:
                    out[y, x] = Counter(neighbors).most_common(1)[0][0]
    return out


def remove_tiny_color_clusters(labels: np.ndarray, max_size: int = 2) -> np.ndarray:
    out = labels.copy()
    seen = np.zeros(labels.shape, dtype=bool)
    h, w = labels.shape
    for y in range(h):
        for x in range(w):
            color = int(labels[y, x])
            if color == EMPTY or color in PROTECTED or seen[y, x]:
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
                    elif neighbor != EMPTY and neighbor != color:
                        border.append(neighbor)
            if len(group) <= max_size and border:
                replacement = Counter(border).most_common(1)[0][0]
                for yy, xx in group:
                    out[yy, xx] = replacement
    return out


def image_of(labels: np.ndarray) -> Image.Image:
    rgba = np.zeros((*labels.shape, 4), dtype=np.uint8)
    mask = labels != EMPTY
    rgba[mask, :3] = PAL[labels[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def place(content: Image.Image) -> Image.Image:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    x = (W - content.width) // 2
    y = 0 if content.height == 31 else H - content.height
    canvas.alpha_composite(content, (x, y))
    return canvas


def compress(source: Image.Image, width: int, height: int, method: str) -> Image.Image:
    if method == "01-semantic14":
        labels = labels_of(nearest_sample(source, width, height))
        return place(image_of(lock_outline(labels)))

    master = nearest_sample(source, width * 2, height * 2, 0.0, 0.0)
    subset = SUBSET_12 if method == "03-flat12" else SUBSET_10 if method == "05-flat10-cluster" else None
    labels = labels_of(master, subset)
    if method == "02-master2x-clean":
        labels = clean_isolated(labels, 1)
    elif method == "03-flat12":
        labels = clean_isolated(labels, 1)
    elif method == "04-outline-lock":
        labels = clean_isolated(lock_outline(labels), 2)
    elif method == "05-flat10-cluster":
        labels = remove_tiny_color_clusters(clean_isolated(labels, 2), 3)
    master = image_of(labels)
    final = nearest_sample(master, width, height, 0.4, 0.0)
    return place(image_of(lock_outline(labels_of(final, subset))))


def build() -> dict[str, dict[str, Image.Image]]:
    groups = load_groups()
    result = {}
    for method in METHODS:
        frames = {}
        for group, images in groups.items():
            width, height = SIZES[group]
            for i, image in enumerate(images):
                frames[f"{group}{i}"] = compress(image, width, height, method)
        for i in range(3):
            frames[f"right{i}"] = frames[f"side{i}"].transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        result[method] = frames
    return result


def rows(image: Image.Image) -> list[str]:
    lookup = {tuple(rgb): GLYPHS[i] for i, rgb in enumerate(PAL)}
    arr = np.asarray(image.convert("RGBA"))
    return ["".join("." if arr[y, x, 3] == 0 else lookup[tuple(arr[y, x, :3])]
                    for x in range(W)) for y in range(H)]


def save_outputs(result: dict[str, dict[str, Image.Image]]) -> None:
    order = ["front0", "front1", "front2", "side0", "side1", "side2",
             "sit0", "sit1", "lying0", "back0"]
    scale, label_h = 8, 22
    cw, ch = W * scale + 12, H * scale + label_h + 8
    sheet = Image.new("RGBA", (cw * 5, ch * len(order)), (91, 117, 120, 255))
    draw = ImageDraw.Draw(sheet)
    sprites = {}
    for col, (method, frames) in enumerate(result.items()):
        directory = OUT / method
        directory.mkdir(parents=True, exist_ok=True)
        for name, image in frames.items():
            image.save(directory / f"{name}.png")
        sprites[method] = {
            "note": method,
            "anchor": {"x": 0, "y": 0},
            "frames": {name: rows(image) for name, image in frames.items()},
        }
        for row_index, name in enumerate(order):
            x, y = col * cw + 6, row_index * ch
            draw.text((x, y + 4), method if row_index == 0 else name,
                      fill=(255, 248, 225, 255))
            sheet.alpha_composite(frames[name].resize((W * scale, H * scale), Image.Resampling.NEAREST),
                                  (x, y + label_h))
    sheet.save(DEBUG / "hero-v4-compression-five-contact.png")

    pages = []
    for front_i, side_i, sit_i in ((1, 1, 0), (0, 0, 1), (1, 1, 0), (2, 2, 1)):
        page = Image.new("RGBA", (cw * 5, ch * 3), (91, 117, 120, 255))
        d = ImageDraw.Draw(page)
        for col, (method, frames) in enumerate(result.items()):
            for row_index, name in enumerate((f"front{front_i}", f"side{side_i}", f"sit{sit_i}")):
                x, y = col * cw + 6, row_index * ch
                d.text((x, y + 4), method if row_index == 0 else name,
                       fill=(255, 248, 225, 255))
                page.alpha_composite(frames[name].resize((W * scale, H * scale), Image.Resampling.NEAREST),
                                     (x, y + label_h))
        pages.append(page.convert("RGB"))
    pages[0].save(DEBUG / "hero-v4-compression-five-motion.gif", save_all=True,
                  append_images=pages[1:], duration=[180] * 4, loop=0,
                  disposal=2, optimize=False)

    doc = {
        "version": 1,
        "note": "高解像度アニメを色面整理した2倍圧縮耐性マスター経由でnearest縮小した5案。assets未採用。",
        "entityId": "kaidan.hero.v4.compression-five",
        "palette": {name: {"rgb": [round(int(v) / 255, 8) for v in rgb]}
                    for name, rgb in zip(COLOR_NAMES, PAL)},
        "legend": {GLYPHS[i]: name for i, name in enumerate(COLOR_NAMES)},
        "sprites": sprites,
    }
    (OUT / "hero-v4-compression-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    result = build()
    save_outputs(result)
    print(OUT)


if __name__ == "__main__":
    main()
