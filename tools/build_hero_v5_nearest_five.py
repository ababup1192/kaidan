#!/usr/bin/env python3
"""hero-v5 の正面・横歩行を pure-nearest 系の5案で24x32化する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, normalize

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "atelier" / "hero-v5-compression-master"
OUT = ROOT / "atelier" / "hero-v5-fixed15-nearest-five"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32
GLYPHS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

GROUPS = {
    "front": [SRC / f"front-walk-v4-frame{i}.png" for i in range(3)],
    "side": [SRC / f"side-walk-v2-frame{i}.png" for i in range(3)],
}

SPECS = {
    # 添付の成功例と同じ条件。正面は10-w19-xp4-y0、横は17x31/x0/y0。
    "01-exact": {"front": (19, 31, 0.4, 0.0), "side": (17, 31, 0.0, 0.0)},
    "02-center": {"front": (19, 31, 0.0, 0.0), "side": (17, 31, 0.0, 0.0)},
    "03-left-grid": {"front": (19, 31, -0.2, 0.0), "side": (17, 31, -0.2, 0.0)},
    "04-right-grid": {"front": (19, 31, 0.2, 0.0), "side": (17, 31, 0.2, 0.0)},
    "05-far-right": {"front": (19, 31, 0.4, 0.0), "side": (17, 31, 0.4, 0.0)},
}


def load_groups() -> dict[str, list[Image.Image]]:
    return {
        name: [Image.open(path).convert("RGBA") for path in paths]
        for name, paths in GROUPS.items()
    }


def union_crop(images: list[Image.Image]) -> list[Image.Image]:
    masks = [np.asarray(image.getchannel("A")) >= 64 for image in images]
    union = np.logical_or.reduce(masks)
    ys, xs = np.where(union)
    box = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
    return [image.crop(box) for image in images]


def nearest_phase(
    source: Image.Image,
    width: int,
    height: int,
    phase_x: float,
    phase_y: float,
) -> Image.Image:
    arr = np.asarray(source.convert("RGBA"), dtype=np.uint8)
    sh, sw = arr.shape[:2]
    xs = np.floor((np.arange(width) + 0.5 + phase_x) * sw / width).astype(int)
    ys = np.floor((np.arange(height) + 0.5 + phase_y) * sh / height).astype(int)
    sampled = Image.fromarray(
        arr[np.clip(ys, 0, sh - 1)[:, None], np.clip(xs, 0, sw - 1)[None, :]],
        "RGBA",
    )
    # 成功版と同じ固定15色への写像。自動抽出色票・ディザ・孤立点除去は使わない。
    return normalize(sampled, clean=False)


def place(content: Image.Image) -> Image.Image:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.alpha_composite(content, ((W - content.width) // 2, 0))
    return canvas


def build() -> dict[str, dict[str, Image.Image]]:
    loaded = load_groups()
    cropped = {name: union_crop(images) for name, images in loaded.items()}
    candidates = {}
    for candidate, spec in SPECS.items():
        frames = {}
        for group, images in cropped.items():
            width, height, phase_x, phase_y = spec[group]
            for i, image in enumerate(images):
                frames[f"{group}{i}"] = place(
                    nearest_phase(image, width, height, phase_x, phase_y)
                )
        for i in range(3):
            frames[f"right{i}"] = frames[f"side{i}"].transpose(
                Image.Transpose.FLIP_LEFT_RIGHT
            )
        candidates[candidate] = frames
    return candidates


def save_pngs_and_gifs(candidates: dict[str, dict[str, Image.Image]]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    phases = [1, 0, 1, 2]
    for candidate, frames in candidates.items():
        directory = OUT / candidate
        directory.mkdir(parents=True, exist_ok=True)
        for name, image in frames.items():
            image.save(directory / f"{name}.png")
        pages = []
        for phase in phases:
            page = Image.new("RGBA", (W * 2, H), (0, 0, 0, 0))
            page.alpha_composite(frames[f"front{phase}"], (0, 0))
            page.alpha_composite(frames[f"side{phase}"], (W, 0))
            pages.append(page.resize((W * 16 * 2, H * 16), Image.Resampling.NEAREST))
        pages[0].save(
            directory / "front-side-motion.gif",
            save_all=True,
            append_images=pages[1:],
            duration=170,
            loop=0,
            disposal=2,
        )


def save_overview(candidates: dict[str, dict[str, Image.Image]]) -> None:
    scale, label_h = 12, 24
    card_w, card_h = W * 2 * scale + 12, H * scale + label_h + 8
    pages = []
    for phase in [1, 0, 1, 2]:
        page = Image.new("RGBA", (card_w * 5, card_h), (91, 117, 120, 255))
        draw = ImageDraw.Draw(page)
        for col, (candidate, frames) in enumerate(candidates.items()):
            x = col * card_w + 6
            draw.text((x, 5), candidate, fill=(255, 248, 225, 255))
            pair = Image.new("RGBA", (W * 2, H), (0, 0, 0, 0))
            pair.alpha_composite(frames[f"front{phase}"], (0, 0))
            pair.alpha_composite(frames[f"side{phase}"], (W, 0))
            page.alpha_composite(
                pair.resize((W * 2 * scale, H * scale), Image.Resampling.NEAREST),
                (x, label_h),
            )
        pages.append(page.convert("RGB"))
    pages[0].save(
        DEBUG / "hero-v5-fixed15-nearest-five-motion.gif",
        save_all=True,
        append_images=pages[1:],
        duration=170,
        loop=0,
        disposal=2,
        optimize=False,
    )
    pages[0].save(DEBUG / "hero-v5-fixed15-nearest-five-contact.png")


def rows(image: Image.Image) -> list[str]:
    rgb_to_glyph = {tuple(rgb): GLYPHS[i] for i, rgb in enumerate(PAL)}
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    return [
        "".join(
            "." if arr[y, x, 3] == 0 else rgb_to_glyph[tuple(arr[y, x, :3])]
            for x in range(W)
        )
        for y in range(H)
    ]


def save_doc(candidates: dict[str, dict[str, Image.Image]]) -> None:
    sprites = {}
    for candidate, frames in candidates.items():
        spec = SPECS[candidate]
        sprites[candidate] = {
            "note": (
                f"固定15色nearest縮小。front={spec['front']}, side={spec['side']}。"
                "正面v4・横v2の動きを共通枠で保持。"
            ),
            "anchor": {"x": 0, "y": 0},
            "frames": {name: rows(image) for name, image in frames.items()},
        }
    doc = {
        "version": 1,
        "note": "成功版と同じ固定15色でhero-v5高解像度歩行を24x32へnearest縮小した5候補。assets未採用。",
        "entityId": "kaidan.hero.v5.fixed15.nearest-five",
        "palette": {
            name: {"rgb": [round(int(v) / 255, 8) for v in rgb]}
            for name, rgb in PALETTE.items()
        },
        "legend": {GLYPHS[i]: name for i, name in enumerate(NAMES)},
        "sprites": sprites,
    }
    (OUT / "hero-v5-fixed15-nearest-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    DEBUG.mkdir(parents=True, exist_ok=True)
    candidates = build()
    save_pngs_and_gifs(candidates)
    save_overview(candidates)
    save_doc(candidates)
    print(OUT)


if __name__ == "__main__":
    main()
