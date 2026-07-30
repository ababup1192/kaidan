#!/usr/bin/env python3
"""完成済み高解像度モーションを、共通枠のnearestだけで24x32へ5案化する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "atelier" / "hero-v4-imagegen-animation"
OUT = ROOT / "atelier" / "hero-v4-nearest-five"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32
GLYPHS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

GROUPS = {
    "front": [SRC / f"front-walk-v2-frame{i}.png" for i in range(3)],
    "side": [SRC / f"side-walk-v5-frame{i}.png" for i in range(3)],
    "sit": [
        SRC / "sit-head-yaw-strong-correct-frame0.png",
        SRC / "sit-head-yaw-strong-correct-frame2.png",
    ],
    "lying": [SRC / "lying-eyes-closed-transparent-v1.png"],
    "back": [ROOT / "atelier/hero-v4-texture-master/back-stand-transparent-v1.png"],
}

# 既に好評だった「19x31, x位相+0.4」を含め、寸法と格子位相を5方向へ振る。
SPECS = {
    "A-balanced": {
        "sizes": {"front": (19, 31), "side": (15, 31), "back": (18, 31),
                  "sit": (23, 25), "lying": (23, 12)},
        "phase": (0.0, 0.0),
    },
    "B-compact": {
        "sizes": {"front": (18, 31), "side": (14, 31), "back": (17, 31),
                  "sit": (22, 24), "lying": (22, 11)},
        "phase": (0.0, 0.0),
    },
    "C-wide": {
        "sizes": {"front": (20, 31), "side": (16, 31), "back": (19, 31),
                  "sit": (24, 25), "lying": (24, 12)},
        "phase": (0.0, 0.0),
    },
    "D-phase-p2": {
        "sizes": {"front": (19, 31), "side": (15, 31), "back": (18, 31),
                  "sit": (23, 25), "lying": (23, 12)},
        "phase": (0.2, 0.0),
    },
    "E-phase-p4": {
        "sizes": {"front": (19, 31), "side": (15, 31), "back": (18, 31),
                  "sit": (23, 25), "lying": (23, 12)},
        "phase": (0.4, 0.0),
    },
}


def load_groups() -> dict[str, list[Image.Image]]:
    return {name: [Image.open(path).convert("RGBA") for path in paths]
            for name, paths in GROUPS.items()}


def shared_palette(groups: dict[str, list[Image.Image]], colors: int = 24) -> np.ndarray:
    """今回の全原画から一度だけ共通色票を採り、コマごとの色揺れを止める。"""
    samples = []
    for images in groups.values():
        for image in images:
            arr = np.asarray(image)
            rgb = arr[..., :3][arr[..., 3] >= 96]
            step = max(1, len(rgb) // 30000)
            samples.append(rgb[::step])
    pixels = np.concatenate(samples, axis=0)
    strip = Image.fromarray(pixels.reshape(1, -1, 3), "RGB")
    indexed = strip.quantize(colors=colors, method=Image.Quantize.MEDIANCUT,
                             dither=Image.Dither.NONE)
    table = np.asarray(indexed.getpalette(), dtype=np.uint8).reshape(-1, 3)
    return table[np.unique(np.asarray(indexed))]


def map_palette(image: Image.Image, palette: np.ndarray) -> Image.Image:
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    out = np.zeros_like(arr)
    mask = arr[..., 3] >= 96
    rgb = arr[..., :3][mask].astype(np.int32)
    distance = ((rgb[:, None, :] - palette[None, :, :].astype(np.int32)) ** 2).sum(axis=2)
    out[mask, :3] = palette[distance.argmin(axis=1)]
    out[mask, 3] = 255
    return Image.fromarray(out, "RGBA")


def union_crop(images: list[Image.Image]) -> list[Image.Image]:
    """同じモーション中は全コマを同じ矩形で切り、位置揺れを増やさない。"""
    if len({image.size for image in images}) != 1:
        raise ValueError("a motion group must share one canvas size")
    masks = [np.asarray(image.getchannel("A")) >= 64 for image in images]
    union = np.logical_or.reduce(masks)
    ys, xs = np.where(union)
    box = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
    return [image.crop(box) for image in images]


def nearest_phase(source: Image.Image, width: int, height: int,
                  phase_x: float, phase_y: float, palette: np.ndarray) -> Image.Image:
    arr = np.asarray(source.convert("RGBA"), dtype=np.uint8)
    sh, sw = arr.shape[:2]
    xs = np.floor((np.arange(width) + 0.5 + phase_x) * sw / width).astype(int)
    ys = np.floor((np.arange(height) + 0.5 + phase_y) * sh / height).astype(int)
    sampled = Image.fromarray(
        arr[np.clip(ys, 0, sh - 1)[:, None], np.clip(xs, 0, sw - 1)[None, :]],
        "RGBA",
    )
    return map_palette(sampled, palette)


def place(content: Image.Image) -> Image.Image:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    x = (W - content.width) // 2
    y = 0 if content.height == 31 else H - content.height
    canvas.alpha_composite(content, (x, y))
    return canvas


def rows(image: Image.Image, palette: np.ndarray) -> list[str]:
    rgb_to_glyph = {tuple(rgb): GLYPHS[i] for i, rgb in enumerate(palette)}
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    return [
        "".join("." if arr[y, x, 3] == 0 else rgb_to_glyph[tuple(arr[y, x, :3])]
                for x in range(W))
        for y in range(H)
    ]


def build_frames() -> tuple[dict[str, dict[str, Image.Image]], np.ndarray]:
    loaded = load_groups()
    palette = shared_palette(loaded)
    groups = {name: union_crop(images) for name, images in loaded.items()}
    result: dict[str, dict[str, Image.Image]] = {}
    for candidate, spec in SPECS.items():
        phase_x, phase_y = spec["phase"]
        frames: dict[str, Image.Image] = {}
        for group, images in groups.items():
            width, height = spec["sizes"][group]
            for i, image in enumerate(images):
                frames[f"{group}{i}"] = place(
                    nearest_phase(image, width, height, phase_x, phase_y, palette)
                )
        for i in range(3):
            frames[f"right{i}"] = frames[f"side{i}"].transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        result[candidate] = frames
    return result, palette


def save_contact(candidates: dict[str, dict[str, Image.Image]]) -> None:
    order = ["front0", "front1", "front2", "side0", "side1", "side2",
             "sit0", "sit1", "lying0", "back0"]
    scale, label_h = 8, 22
    card_w, card_h = W * scale + 12, H * scale + label_h + 8
    sheet = Image.new("RGBA", (card_w * 5, card_h * len(order)), (91, 117, 120, 255))
    draw = ImageDraw.Draw(sheet)
    for col, (candidate, frames) in enumerate(candidates.items()):
        for row, name in enumerate(order):
            x, y = col * card_w + 6, row * card_h
            label = candidate if row == 0 else name
            draw.text((x, y + 4), label, fill=(255, 248, 225, 255))
            sheet.alpha_composite(
                frames[name].resize((W * scale, H * scale), Image.Resampling.NEAREST),
                (x, y + label_h),
            )
    sheet.save(DEBUG / "hero-v4-nearest-five-contact.png")


def save_motion_gif(candidates: dict[str, dict[str, Image.Image]]) -> None:
    scale, label_h = 8, 22
    card_w, card_h = W * scale + 12, H * scale + label_h + 8
    phases = [(1, 0, 0), (0, 0, 1), (1, 1, 0), (2, 2, 1)]
    images = []
    for front_i, side_i, sit_i in phases:
        page = Image.new("RGBA", (card_w * 5, card_h * 3), (91, 117, 120, 255))
        draw = ImageDraw.Draw(page)
        for col, (candidate, frames) in enumerate(candidates.items()):
            for row, name in enumerate((f"front{front_i}", f"side{side_i}", f"sit{sit_i}")):
                x, y = col * card_w + 6, row * card_h
                draw.text((x, y + 4), candidate if row == 0 else name,
                          fill=(255, 248, 225, 255))
                page.alpha_composite(
                    frames[name].resize((W * scale, H * scale), Image.Resampling.NEAREST),
                    (x, y + label_h),
                )
        images.append(page.convert("RGB"))
    images[0].save(
        DEBUG / "hero-v4-nearest-five-motion.gif",
        save_all=True,
        append_images=images[1:],
        duration=[180] * 4,
        loop=0,
        disposal=2,
        optimize=False,
    )


def save_docs(candidates: dict[str, dict[str, Image.Image]], palette: np.ndarray) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    sprites = {}
    for candidate, frames in candidates.items():
        directory = OUT / candidate
        directory.mkdir(parents=True, exist_ok=True)
        for name, image in frames.items():
            image.save(directory / f"{name}.png")
        spec = SPECS[candidate]
        sprites[candidate] = {
            "note": f"nearestのみ。sizes={spec['sizes']}, phase={spec['phase']}",
            "anchor": {"x": 0, "y": 0},
            "frames": {name: rows(image, palette) for name, image in frames.items()},
        }
    doc = {
        "version": 1,
        "note": "完成済み高解像度モーションを共通枠で切り、24x32へnearest縮小した5候補。assets未採用。",
        "entityId": "kaidan.hero.v4.nearest-five",
        "palette": {f"v4Color{i:02d}": {"rgb": [round(int(v) / 255, 8) for v in rgb]}
                    for i, rgb in enumerate(palette)},
        "legend": {GLYPHS[i]: f"v4Color{i:02d}" for i in range(len(palette))},
        "sprites": sprites,
    }
    (OUT / "hero-v4-nearest-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    candidates, palette = build_frames()
    save_docs(candidates, palette)
    save_contact(candidates)
    save_motion_gif(candidates)
    print(OUT)


if __name__ == "__main__":
    main()
