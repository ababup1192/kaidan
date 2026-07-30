#!/usr/bin/env python3
"""ImageGenの横向き・女の子座り候補を同条件で24x32へ落として比較する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, normalize, nearest_labels


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "atelier" / "hero-rm2000-pose-candidates"
MASTER = OUT / "masters"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32


def remove_green(image: Image.Image) -> Image.Image:
    """ImageGenの緑背景の濃淡も除く。キャラ側には緑を使っていない。"""
    rgba = np.asarray(image.convert("RGBA"), dtype=np.uint8).copy()
    r = rgba[..., 0].astype(np.int16)
    g = rgba[..., 1].astype(np.int16)
    b = rgba[..., 2].astype(np.int16)
    green = (g > 105) & (g > r + 45) & (g > b + 45)
    rgba[green, 3] = 0
    return Image.fromarray(rgba, "RGBA")


def crop_subject(image: Image.Image) -> Image.Image:
    rgba = remove_green(image)
    box = rgba.getchannel("A").getbbox()
    if box is None:
        raise ValueError("source contains no opaque subject")
    return rgba.crop(box)


def filter_pose(path: Path, content_w: int, content_h: int,
                phase_x: float, phase_y: float, at_x: int, at_y: int) -> Image.Image:
    source = crop_subject(Image.open(path))
    arr = np.asarray(source.convert("RGBA"), dtype=np.uint8)
    sh, sw = arr.shape[:2]
    xs = np.floor((np.arange(content_w) + 0.5 + phase_x) * sw / content_w).astype(int)
    ys = np.floor((np.arange(content_h) + 0.5 + phase_y) * sh / content_h).astype(int)
    sampled = Image.fromarray(arr[np.clip(ys, 0, sh - 1)[:, None],
                                  np.clip(xs, 0, sw - 1)[None, :]], "RGBA")
    content = normalize(sampled, clean=False)
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.alpha_composite(content, (at_x, at_y))
    return canvas


def rows(image: Image.Image) -> list[str]:
    glyphs = "0123456789ABCDE"
    rgba = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    labels = nearest_labels(rgba[..., :3])
    return ["".join("." if rgba[y, x, 3] == 0 else glyphs[int(labels[y, x])]
                    for x in range(W)) for y in range(H)]


def make_contact(results: list[tuple[str, Image.Image]]) -> None:
    scale = 16
    label_h = 34
    cell_w = W * scale + 24
    cell_h = H * scale + label_h + 18
    sheet = Image.new("RGBA", (cell_w * 3, cell_h * 2), (103, 131, 132, 255))
    draw = ImageDraw.Draw(sheet)
    for index, (name, image) in enumerate(results):
        col, row = index % 3, index // 3
        x = col * cell_w + 12
        y = row * cell_h
        label = name.replace("side-", "SIDE ").replace("sit-", "GIRL-SIT ").upper()
        draw.text((x, y + 10), label, fill=(255, 248, 225, 255))
        enlarged = image.resize((W * scale, H * scale), Image.Resampling.NEAREST)
        sheet.alpha_composite(enlarged, (x, y + label_h))
    sheet.save(DEBUG / "hero-rm2000-pose-candidates-contact.png")


def make_master_contact(names: list[str]) -> None:
    thumb_w, thumb_h = 260, 340
    label_h = 28
    sheet = Image.new("RGBA", (thumb_w * 3, (thumb_h + label_h) * 2),
                      (103, 131, 132, 255))
    draw = ImageDraw.Draw(sheet)
    for index, name in enumerate(names):
        subject = crop_subject(Image.open(MASTER / f"{name}-chroma.png"))
        subject.thumbnail((thumb_w - 24, thumb_h - 24), Image.Resampling.NEAREST)
        col, row = index % 3, index // 3
        x0, y0 = col * thumb_w, row * (thumb_h + label_h)
        label = name.replace("side-", "SIDE ").replace("sit-", "GIRL-SIT ").upper()
        draw.text((x0 + 10, y0 + 8), label, fill=(255, 248, 225, 255))
        x = x0 + (thumb_w - subject.width) // 2
        y = y0 + label_h + (thumb_h - subject.height) // 2
        sheet.alpha_composite(subject, (x, y))
    sheet.save(DEBUG / "hero-rm2000-pose-candidates-masters-contact.png")


def make_revised_contact(results: list[tuple[str, Image.Image]]) -> None:
    scale = 16
    label_h = 34
    cell_w = W * scale + 24
    cell_h = H * scale + label_h + 18
    sheet = Image.new("RGBA", (cell_w * 2, cell_h * 2), (103, 131, 132, 255))
    draw = ImageDraw.Draw(sheet)
    labels = ["SIDE: C FACE + B BODY", "SIT A: BELL SKIRT",
              "SIT B: FAN SKIRT", "SIT C: COMPACT SKIRT"]
    for index, ((_, image), label) in enumerate(zip(results, labels)):
        col, row = index % 2, index // 2
        x = col * cell_w + 12
        y = row * cell_h
        draw.text((x, y + 10), label, fill=(255, 248, 225, 255))
        enlarged = image.resize((W * scale, H * scale), Image.Resampling.NEAREST)
        sheet.alpha_composite(enlarged, (x, y + label_h))
    sheet.save(DEBUG / "hero-rm2000-pose-candidates-revised-contact.png")


def side_native_hybrid() -> Image.Image:
    """選定済みCの頭とBの体を24x32格子上で直接つなぐ。"""
    face = np.asarray(Image.open(OUT / "side-c.png").convert("RGBA"), dtype=np.uint8)
    body = np.asarray(Image.open(OUT / "side-b.png").convert("RGBA"), dtype=np.uint8).copy()
    # 0..13行は顔・髪、14行目以降は奥脚まで残ったBの体。
    body[:14] = face[:14]
    return Image.fromarray(body, "RGBA")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    names = ["side-a", "side-b", "side-c", "sit-a", "sit-b", "sit-c"]
    results: list[tuple[str, Image.Image]] = []
    for name in names:
        if name.startswith("side"):
            # 高解像度では太めに描き、横幅17pxを確保してからnearestで落とす。
            image = filter_pose(MASTER / f"{name}-chroma.png", 17, 31, 0.0, 0.0, 3, 0)
        else:
            # 女の子座りの横へ流した脚を残すため、立ち姿より幅広く使う。
            image = filter_pose(MASTER / f"{name}-chroma.png", 22, 24, 0.0, 0.0, 1, 8)
        image.save(OUT / f"{name}.png")
        results.append((name, image))

    revised_names = ["side-hybrid", "sit-skirt-a", "sit-skirt-b", "sit-skirt-c"]
    revised: list[tuple[str, Image.Image]] = []
    for name in revised_names:
        if name == "side-hybrid":
            image = side_native_hybrid()
        else:
            image = filter_pose(MASTER / f"{name}-chroma.png", 22, 24, 0.0, 0.0, 1, 8)
        image.save(OUT / f"{name}.png")
        revised.append((name, image))

    glyphs = "0123456789ABCDE"
    doc = {
        "version": 1,
        "note": "採用前の横向き3案と女の子座り3案。すべて同じ固定15色・nearest・黒外周で24x32へ変換。",
        "entityId": "kaidan.hero.pose-candidates.v1",
        "palette": {name: {"rgb": [round(v / 255, 8) for v in rgb]}
                    for name, rgb in PALETTE.items()},
        "legend": {glyphs[n]: name for n, name in enumerate(NAMES)},
        "sprites": {name: {"note": "選定用。未採用。", "anchor": {"x": 0, "y": 0},
                           "frames": {"pose": rows(image)}}
                    for name, image in results + revised},
    }
    (OUT / "kaidan-pose-candidates.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    make_contact(results)
    make_master_contact(names)
    make_revised_contact(revised)


if __name__ == "__main__":
    main()
