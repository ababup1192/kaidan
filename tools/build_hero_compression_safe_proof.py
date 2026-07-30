#!/usr/bin/env python3
"""圧縮耐性を狙った主人公原画を24x32のnearestで実証する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, crop_subject, normalize
from build_hero_nearest_sweep import PHASES, nearest_phase


ROOT = Path(__file__).resolve().parents[1]
DIR = ROOT / "atelier" / "hero-compression-safe"
DEBUG = ROOT / "debug" / "atelier"
def reduce(source: Image.Image, frame_w: int, frame_h: int,
           content_w: int, content_h: int) -> Image.Image:
    content = normalize(source.resize((content_w, content_h), Image.Resampling.NEAREST), clean=False)
    canvas = Image.new("RGBA", (frame_w, frame_h), (0, 0, 0, 0))
    canvas.alpha_composite(content, ((frame_w - content_w) // 2,
                                     (frame_h - content_h) // 2))
    return canvas


def rows(image: Image.Image) -> list[str]:
    glyphs = "0123456789ABCDE"
    rgb_to_glyph = {tuple(PAL[i]): glyphs[i] for i in range(len(PAL))}
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    height, width = arr.shape[:2]
    return ["".join("." if arr[y, x, 3] == 0 else rgb_to_glyph[tuple(arr[y, x, :3])]
                    for x in range(width)) for y in range(height)]


def sprite_doc(entity_id: str, note: str, name: str, image: Image.Image) -> dict:
    glyphs = "0123456789ABCDE"
    return {
        "version": 1,
        "note": note,
        "entityId": entity_id,
        "palette": {palette_name: {"rgb": [round(v / 255, 8) for v in rgb]}
                    for palette_name, rgb in PALETTE.items()},
        "legend": {glyphs[i]: palette_name for i, palette_name in enumerate(NAMES)},
        "sprites": {name: {"anchor": {"x": 0, "y": 0},
                           "frames": {"front": rows(image)}}},
    }


def main() -> None:
    DEBUG.mkdir(parents=True, exist_ok=True)
    source = crop_subject(Image.open(DIR / "source-transparent.png"))
    # 2000サイズは1サンプルの違いが手足へ大きく出るため、位相候補も残す。
    phase_variants = {(px, py): nearest_phase(source, 18, 31, px, py)
                      for py in PHASES for px in PHASES}
    phase_variants19 = {(px, py): nearest_phase(source, 19, 31, px, py)
                        for py in PHASES for px in PHASES}
    phase_sheet = Image.new("RGBA", (5 * 300, 5 * 420), (107, 135, 136, 255))
    phase_draw = ImageDraw.Draw(phase_sheet)
    for iy, py in enumerate(PHASES):
        for ix, px in enumerate(PHASES):
            x, y = ix * 300 + 6, iy * 420
            phase_draw.text((x, y + 4), f"x{px:+.1f} y{py:+.1f}", fill=(255, 248, 225, 255))
            phase_sheet.alpha_composite(
                phase_variants[(px, py)].resize((288, 384), Image.Resampling.NEAREST),
                (x, y + 26))
    phase_sheet.save(DEBUG / "hero-compression-safe-rm2000-phase.png")
    phase_sheet19 = Image.new("RGBA", (5 * 300, 5 * 420), (107, 135, 136, 255))
    phase_draw19 = ImageDraw.Draw(phase_sheet19)
    for iy, py in enumerate(PHASES):
        for ix, px in enumerate(PHASES):
            x, y = ix * 300 + 6, iy * 420
            phase_draw19.text((x, y + 4), f"x{px:+.1f} y{py:+.1f}", fill=(255, 248, 225, 255))
            phase_sheet19.alpha_composite(
                phase_variants19[(px, py)].resize((288, 384), Image.Resampling.NEAREST),
                (x, y + 26))
    phase_sheet19.save(DEBUG / "hero-compression-safe-rm2000-phase19.png")
    # 19px幅の x=+0.4/y=0.0 は両目、両手、脚間、左右の靴が同時に残る。
    rm2000 = phase_variants19[(0.40, 0.00)]
    mv = reduce(source, 48, 48, 27, 47)
    variants = {"rm2000-front-24x32": rm2000, "mv-front-48x48": mv}
    for name, image in variants.items():
        image.save(DIR / f"{name}.png")

    docs = [
        ("rm2000-front.sprite.json", sprite_doc(
            "kaidan.hero.compression.safe.rm2000.v1",
            "RPGツクール2000用24x32正面。19x31 nearest、格子位相x=+0.4/y=0.0で中央配置。",
            "front", rm2000)),
        ("mv-front.sprite.json", sprite_doc(
            "kaidan.hero.compression.safe.mv.v1",
            "RPGツクールMV標準用48x48正面。圧縮耐性マスターを27x47へnearest縮小して中央配置。",
            "front", mv)),
    ]
    for filename, doc in docs:
        (DIR / filename).write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")

    preview = Image.new("RGBA", (760, 450), (107, 135, 136, 255))
    draw = ImageDraw.Draw(preview)
    draw.text((20, 12), "RPG Maker 2000  24x32", fill=(255, 248, 225, 255))
    draw.text((360, 12), "RPG Maker MV  48x48", fill=(255, 248, 225, 255))
    preview.alpha_composite(rm2000.resize((288, 384), Image.Resampling.NEAREST), (20, 48))
    preview.alpha_composite(mv.resize((384, 384), Image.Resampling.NEAREST), (360, 48))
    preview.save(DEBUG / "hero-compression-safe-rm2000-mv.png")
    print(DIR.relative_to(ROOT))


if __name__ == "__main__":
    main()
