#!/usr/bin/env python3
"""座り中央マスター1枚から、体を変えずに首傾げGIFを作る。"""

from pathlib import Path

import numpy as np
from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier/hero-v4-texture-master/sit-center-transparent-v1.png"
OUT = ROOT / "atelier/hero-v4-imagegen-animation/sit-rigid-head-tilt"
GIF = ROOT / "debug/atelier/hero-v4-sit-rigid-head-tilt-v1.gif"


def split_layers(source: Image.Image) -> tuple[Image.Image, Image.Image]:
    """肩と首を体側へ残し、頭・顔・横髪・リボンだけを一枚の層にする。"""
    arr = np.asarray(source.convert("RGBA"))
    y, x = np.indices(arr.shape[:2])
    opaque = arr[..., 3] != 0
    head_mask = opaque & ((y < 655) | ((y < 690) & ((x < 450) | (x > 635))))

    head_arr = np.zeros_like(arr)
    head_arr[head_mask] = arr[head_mask]
    body_arr = arr.copy()
    body_arr[head_mask] = 0
    return Image.fromarray(body_arr, "RGBA"), Image.fromarray(head_arr, "RGBA")


def frame(body: Image.Image, head: Image.Image, angle: float) -> Image.Image:
    if angle == 0.0:
        moved = head
    else:
        moved = head.rotate(
            angle,
            resample=Image.Resampling.NEAREST,
            center=(543, 680),
            expand=False,
        )
    result = body.copy()
    result.alpha_composite(moved)
    return result


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    GIF.parent.mkdir(parents=True, exist_ok=True)
    source = Image.open(SOURCE).convert("RGBA")
    body, head = split_layers(source)

    angles = (0.0, 2.0, 4.0, 2.0, 0.0, -2.0, -4.0, -2.0)
    transparent = [frame(body, head, angle) for angle in angles]
    for i, (angle, image) in enumerate(zip(angles, transparent)):
        image.save(OUT / f"frame-{i:02d}-{angle:+.0f}deg.png")

    crop = (110, 180, 960, 1260)
    rendered = []
    for image in transparent:
        view = image.crop(crop)
        bg = Image.new("RGBA", view.size, (91, 117, 120, 255))
        bg.alpha_composite(view)
        rendered.append(bg.convert("RGB"))
    rendered[0].save(
        GIF,
        save_all=True,
        append_images=rendered[1:],
        duration=[220, 110, 220, 110, 220, 110, 220, 110],
        loop=0,
        disposal=2,
        optimize=False,
    )
    print(GIF)


if __name__ == "__main__":
    main()
