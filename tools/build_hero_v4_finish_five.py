#!/usr/bin/env python3
"""05-flat10-clusterを下絵に、24x32専用の意味領域仕上げを5案作る。"""

from __future__ import annotations

import json
from collections import Counter, deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_v4_compression_five import COLOR_NAMES, EMPTY, GLYPHS, PAL


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier" / "hero-v4-compression-five" / "05-flat10-cluster"
OUT = ROOT / "atelier" / "hero-v4-finish-five"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32

INK = COLOR_NAMES.index("ink")
HAIR_DEEP = COLOR_NAMES.index("hairDeep")
HAIR = COLOR_NAMES.index("hair")
HAIR_LIGHT = COLOR_NAMES.index("hairLight")
WHITE_SHADE = COLOR_NAMES.index("whiteShade")
WHITE = COLOR_NAMES.index("white")
SHOE_DEEP = COLOR_NAMES.index("shoeDeep")
SHOE = COLOR_NAMES.index("shoe")
HAIR_COLORS = {HAIR_DEEP, HAIR, HAIR_LIGHT}
DRESS_COLORS = {WHITE_SHADE, WHITE}

METHODS = [
    "01-hair-clean",
    "02-dress-clean",
    "03-outline-rebuild",
    "04-temporal-lock",
    "05-all-finish",
]

FRAME_NAMES = [
    "front0", "front1", "front2",
    "side0", "side1", "side2",
    "right0", "right1", "right2",
    "sit0", "sit1", "lying0", "back0",
]


def labels_of(path: Path) -> np.ndarray:
    arr = np.asarray(Image.open(path).convert("RGBA"), dtype=np.uint8)
    labels = np.full((H, W), EMPTY, dtype=np.int16)
    mask = arr[..., 3] != 0
    rgb = arr[..., :3][mask].astype(np.int32)
    distance = ((rgb[:, None, :] - PAL[None, :, :].astype(np.int32)) ** 2).sum(axis=2)
    labels[mask] = distance.argmin(axis=1)
    return labels


def image_of(labels: np.ndarray) -> Image.Image:
    rgba = np.zeros((H, W, 4), dtype=np.uint8)
    mask = labels != EMPTY
    rgba[mask, :3] = PAL[labels[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def components_of_color(labels: np.ndarray, color: int) -> list[list[tuple[int, int]]]:
    mask = labels == color
    seen = np.zeros_like(mask)
    groups = []
    for y in range(H):
        for x in range(W):
            if not mask[y, x] or seen[y, x]:
                continue
            queue = deque([(y, x)])
            seen[y, x] = True
            group = []
            while queue:
                yy, xx = queue.popleft()
                group.append((yy, xx))
                for ny, nx in ((yy - 1, xx), (yy + 1, xx), (yy, xx - 1), (yy, xx + 1)):
                    if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        queue.append((ny, nx))
            groups.append(group)
    return groups


def replace_small(labels: np.ndarray, color: int, min_size: int,
                  allowed_replacements: set[int]) -> np.ndarray:
    out = labels.copy()
    for group in components_of_color(labels, color):
        if len(group) >= min_size:
            continue
        neighbors = []
        for y, x in group:
            for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                if 0 <= ny < H and 0 <= nx < W:
                    value = int(labels[ny, nx])
                    if value in allowed_replacements:
                        neighbors.append(value)
        replacement = Counter(neighbors).most_common(1)[0][0] if neighbors else None
        if replacement is not None:
            for y, x in group:
                out[y, x] = replacement
    return out


def limit_components(labels: np.ndarray, color: int, keep: int,
                     replacement: int) -> np.ndarray:
    out = labels.copy()
    groups = sorted(components_of_color(labels, color), key=len, reverse=True)
    for group in groups[keep:]:
        for y, x in group:
            out[y, x] = replacement
    return out


def clean_hair(labels: np.ndarray) -> np.ndarray:
    out = replace_small(labels, HAIR_LIGHT, 2, {HAIR})
    out = replace_small(out, HAIR_DEEP, 2, {HAIR})
    # 光面は大きい二房まで。残りの点描を基本色へ戻す。
    out = limit_components(out, HAIR_LIGHT, 2, HAIR)
    src = out.copy()
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            value = int(src[y, x])
            if value not in HAIR_COLORS:
                continue
            ns = [int(src[y - 1, x]), int(src[y + 1, x]),
                  int(src[y, x - 1]), int(src[y, x + 1])]
            same = sum(n == value for n in ns)
            hair_ns = [n for n in ns if n in HAIR_COLORS]
            if same == 0 and hair_ns:
                out[y, x] = Counter(hair_ns).most_common(1)[0][0]
    return out


def clean_dress(labels: np.ndarray) -> np.ndarray:
    out = replace_small(labels, WHITE_SHADE, 3, {WHITE})
    # 白面の中に開いた単独透明穴だけを白で塞ぐ。腕と輪郭の隙間は触らない。
    src = out.copy()
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            if src[y, x] != EMPTY:
                continue
            ns = [int(src[y - 1, x]), int(src[y + 1, x]),
                  int(src[y, x - 1]), int(src[y, x + 1])]
            if all(n in DRESS_COLORS for n in ns):
                out[y, x] = WHITE
    return out


def boundary(mask: np.ndarray) -> np.ndarray:
    padded = np.pad(mask, 1, constant_values=False)
    surrounded = (padded[:-2, 1:-1] & padded[2:, 1:-1] &
                  padded[1:-1, :-2] & padded[1:-1, 2:])
    return mask & ~surrounded


def rebuild_outline(labels: np.ndarray) -> np.ndarray:
    out = labels.copy()
    mask = labels != EMPTY
    outer = boundary(mask)
    # 完全に面の内側へ埋もれた黒1pxだけを周囲色へ戻す。目・口・脚間は周囲が混色なので残る。
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            if labels[y, x] != INK or outer[y, x]:
                continue
            ns = [int(labels[y - 1, x]), int(labels[y + 1, x]),
                  int(labels[y, x - 1]), int(labels[y, x + 1])]
            non_ink = [n for n in ns if n not in (EMPTY, INK)]
            if len(non_ink) == 4 and len(set(non_ink)) == 1:
                out[y, x] = non_ink[0]
    out[boundary(out != EMPTY)] = INK
    return out


def shift(labels: np.ndarray, dx: int, dy: int) -> np.ndarray:
    out = np.full_like(labels, EMPTY)
    for y, x in zip(*np.where(labels != EMPTY)):
        nx, ny = int(x + dx), int(y + dy)
        if 0 <= nx < W and 0 <= ny < H:
            out[ny, nx] = labels[y, x]
    return out


def best_alignment(frame: np.ndarray, reference: np.ndarray) -> tuple[int, int]:
    best = (-1, 0, 0)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            moved = shift(frame, dx, dy)
            mask = (moved != EMPTY) & (reference != EMPTY)
            score = int(((moved == reference) & mask).sum())
            if score > best[0]:
                best = (score, dx, dy)
    return best[1], best[2]


def copy_region(target: np.ndarray, reference: np.ndarray, region: np.ndarray) -> np.ndarray:
    out = target.copy()
    out[region] = reference[region]
    return out


def temporal_lock(frames: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
    out = {name: labels.copy() for name, labels in frames.items()}
    yy, xx = np.indices((H, W))
    for prefix in ("front", "side"):
        ref = out[f"{prefix}1"]
        # 頭全体＋胴体中央だけを共通化。腕と脚は動作領域として残す。
        stable = (yy < 18) | ((yy < 27) & (xx >= 6) & (xx <= 17))
        for i in (0, 2):
            name = f"{prefix}{i}"
            dx, dy = best_alignment(out[name], ref)
            aligned = shift(out[name], dx, dy)
            aligned = copy_region(aligned, ref, stable)
            out[name] = shift(aligned, -dx, -dy)
    # 座りは首から下が完全固定。二つの斜め顔だけを残す。
    sit_ref = out["sit0"]
    sit_body = yy >= 15
    out["sit1"] = copy_region(out["sit1"], sit_ref, sit_body)
    # 右向きは修正済み左向きを最後に反転し、左右で模様を一致させる。
    for i in range(3):
        out[f"right{i}"] = np.fliplr(out[f"side{i}"]).copy()
    return out


def build() -> dict[str, dict[str, np.ndarray]]:
    base = {name: labels_of(SOURCE / f"{name}.png") for name in FRAME_NAMES}
    result = {}
    result[METHODS[0]] = {name: clean_hair(labels) for name, labels in base.items()}
    result[METHODS[1]] = {name: clean_dress(labels) for name, labels in base.items()}
    result[METHODS[2]] = {name: rebuild_outline(labels) for name, labels in base.items()}
    result[METHODS[3]] = temporal_lock(base)
    all_clean = {name: rebuild_outline(clean_dress(clean_hair(labels)))
                 for name, labels in base.items()}
    result[METHODS[4]] = temporal_lock(all_clean)
    return result


def rows(labels: np.ndarray) -> list[str]:
    return ["".join("." if value == EMPTY else GLYPHS[int(value)] for value in row)
            for row in labels]


def save(result: dict[str, dict[str, np.ndarray]]) -> None:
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
        for name, labels in frames.items():
            image_of(labels).save(directory / f"{name}.png")
        sprites[method] = {
            "note": method,
            "anchor": {"x": 0, "y": 0},
            "frames": {name: rows(labels) for name, labels in frames.items()},
        }
        for row_index, name in enumerate(order):
            x, y = col * cw + 6, row_index * ch
            draw.text((x, y + 4), method if row_index == 0 else name,
                      fill=(255, 248, 225, 255))
            sheet.alpha_composite(image_of(frames[name]).resize((W * scale, H * scale), Image.Resampling.NEAREST),
                                  (x, y + label_h))
    sheet.save(DEBUG / "hero-v4-finish-five-contact.png")

    pages = []
    for front_i, side_i, sit_i in ((1, 1, 0), (0, 0, 1), (1, 1, 0), (2, 2, 1)):
        page = Image.new("RGBA", (cw * 5, ch * 3), (91, 117, 120, 255))
        d = ImageDraw.Draw(page)
        for col, (method, frames) in enumerate(result.items()):
            for row_index, name in enumerate((f"front{front_i}", f"side{side_i}", f"sit{sit_i}")):
                x, y = col * cw + 6, row_index * ch
                d.text((x, y + 4), method if row_index == 0 else name,
                       fill=(255, 248, 225, 255))
                page.alpha_composite(image_of(frames[name]).resize((W * scale, H * scale), Image.Resampling.NEAREST),
                                     (x, y + label_h))
        pages.append(page.convert("RGB"))
    pages[0].save(DEBUG / "hero-v4-finish-five-motion.gif", save_all=True,
                  append_images=pages[1:], duration=[180] * 4, loop=0,
                  disposal=2, optimize=False)

    doc = {
        "version": 1,
        "note": "05-flat10-clusterを下絵に、髪・服・輪郭・コマ間共通画素を24x32で意味領域仕上げした5案。assets未採用。",
        "entityId": "kaidan.hero.v4.finish-five",
        "palette": {name: {"rgb": [round(int(v) / 255, 8) for v in rgb]}
                    for name, rgb in zip(COLOR_NAMES, PAL)},
        "legend": {GLYPHS[i]: name for i, name in enumerate(COLOR_NAMES)},
        "sprites": sprites,
    }
    (OUT / "hero-v4-finish-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    save(build())
    print(OUT)


if __name__ == "__main__":
    main()
