#!/usr/bin/env python3
"""記事掲載の48×72三頭身素体を抽出し、正面オリジナルキャラを重ねる。"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


ROOT = Path(__file__).resolve().parents[1]
DIR = ROOT / "atelier" / "mv-front-example"
DEBUG = ROOT / "debug" / "atelier"
CELL_W, CELL_H = 48, 72

REFERENCE_F1 = DIR / "article-body-reference.png"
REFERENCE_F02 = DIR / "article-front-base-frames.png"

OUTLINE = (31, 24, 30, 255)
HAIR = (100, 78, 121, 255)
HAIR_LIGHT = (156, 126, 166, 255)
HAIR_SHADE = (55, 43, 76, 255)
COAT = (37, 47, 78, 255)
COAT_LIGHT = (65, 79, 116, 255)
COAT_SHADE = (22, 28, 50, 255)
RED = (153, 39, 52, 255)
RED_LIGHT = (207, 67, 75, 255)
SHORTS = (48, 41, 57, 255)
SHORTS_LIGHT = (78, 67, 87, 255)
BOOT = (82, 47, 34, 255)
BOOT_LIGHT = (139, 80, 48, 255)
CREAM = (235, 219, 191, 255)
CREAM_SHADE = (199, 170, 145, 255)
BRASS = (232, 181, 64, 255)
EYE = (25, 35, 48, 255)
IRIS = (185, 111, 39, 255)
EYE_LIGHT = (255, 224, 151, 255)


def logical(path: Path) -> Image.Image:
    image = Image.open(path).convert("RGBA")
    return image.resize((image.width // 5, image.height // 5), Image.Resampling.NEAREST)


def extract_bases() -> list[Image.Image]:
    sides = logical(REFERENCE_F02)
    standing = logical(REFERENCE_F1)
    f0 = sides.crop((0, 0, CELL_W, CELL_H))
    f1 = standing.crop((CELL_W, 0, CELL_W * 2, CELL_H))
    f2 = sides.crop((CELL_W, 0, CELL_W * 2, CELL_H))
    return [f0, f1, f2]


def polygon_mask(points: list[tuple[int, int]]) -> Image.Image:
    mask = Image.new("L", (CELL_W, CELL_H), 0)
    ImageDraw.Draw(mask).polygon(points, fill=255)
    return mask


def paint(image: Image.Image, points: list[tuple[int, int]], color: tuple[int, int, int, int],
          outline: bool = True) -> None:
    mask = polygon_mask(points)
    if outline:
        expanded = mask.filter(ImageFilter.MaxFilter(3))
        border = Image.new("L", mask.size, 0)
        border.putdata([max(0, a - b) for a, b in zip(expanded.getdata(), mask.getdata())])
        image.paste(OUTLINE, mask=border)
    image.paste(color, mask=mask)


def recolor_body(base: Image.Image, overlay: Image.Image, predicate,
                 main: tuple[int, int, int, int], light: tuple[int, int, int, int],
                 shade: tuple[int, int, int, int]) -> None:
    """素体の輪郭と陰影を壊さず、predicate に含まれる肉体画素だけ衣装へ変える。"""
    src = base.load()
    dst = overlay.load()
    for y in range(CELL_H):
        for x in range(CELL_W):
            red, green, blue, alpha = src[x, y]
            if alpha == 0 or not predicate(x, y):
                continue
            value = (red + green + blue) / 3
            if value < 70:
                dst[x, y] = OUTLINE
            elif value > 222:
                dst[x, y] = light
            elif value < 160:
                dst[x, y] = shade
            else:
                dst[x, y] = main


def overlay_for(base: Image.Image, phase: int) -> Image.Image:
    image = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    bob = 0 if phase == 1 else 1

    # まず素体の手足そのものを衣服へ置き換える。動作時の交差と太さは記事素体のまま。
    recolor_body(base, image,
                 lambda x, y: 42 + bob <= y <= 58 + bob,
                 COAT, COAT_LIGHT, COAT_SHADE)
    recolor_body(base, image,
                 lambda x, y: 57 + bob <= y <= 66 + bob and 12 <= x <= 36,
                 SHORTS, SHORTS_LIGHT, OUTLINE)
    recolor_body(base, image,
                 lambda x, y: y >= 64 + bob,
                 BOOT, BOOT_LIGHT, OUTLINE)
    recolor_body(base, image,
                 lambda x, y: y >= 54 + bob and (x <= 14 or x >= 34),
                 CREAM, CREAM, CREAM_SHADE)

    # 灰紫の髪。丸いヘルメット状にせず、外周を大きな房5つに整理する。
    hair = [(9, 24 + bob), (11, 19 + bob), (15, 18 + bob), (16, 14 + bob),
            (22, 13 + bob), (26, 11 + bob), (30, 14 + bob), (35, 15 + bob),
            (36, 19 + bob), (40, 22 + bob), (38, 27 + bob), (39, 31 + bob),
            (35, 30 + bob), (35, 36 + bob), (31, 34 + bob), (30, 39 + bob),
            (26, 35 + bob), (24, 31 + bob), (21, 36 + bob), (18, 33 + bob),
            (14, 37 + bob), (15, 31 + bob), (10, 32 + bob), (12, 27 + bob)]
    paint(image, hair, HAIR)
    paint(image, [(12, 23 + bob), (14, 19 + bob), (18, 17 + bob),
                  (22, 14 + bob), (27, 14 + bob), (24, 18 + bob),
                  (18, 20 + bob), (17, 25 + bob)], HAIR_LIGHT, False)
    paint(image, [(30, 15 + bob), (35, 18 + bob), (38, 23 + bob),
                  (36, 29 + bob), (34, 35 + bob), (31, 34 + bob),
                  (31, 27 + bob)], HAIR_SHADE, False)

    # 顔は素体から戻す。輪郭を描き直さず、記事の頬・耳・肌のアンチ階調をそのまま使う。
    face_mask = polygon_mask([(15, 28 + bob), (33, 28 + bob), (34, 37 + bob),
                              (30, 42 + bob), (18, 42 + bob), (14, 37 + bob)])
    image.paste(base, mask=face_mask)

    # 額へ落ちる房を顔の上に戻す。左右対称にせず、中央の分け目を少しずらす。
    paint(image, [(14, 27 + bob), (18, 23 + bob), (23, 24 + bob),
                  (21, 29 + bob), (18, 33 + bob), (18, 28 + bob)], HAIR, False)
    paint(image, [(22, 24 + bob), (27, 22 + bob), (33, 25 + bob),
                  (30, 30 + bob), (27, 33 + bob), (27, 27 + bob)], HAIR_SHADE, False)
    paint(image, [(17, 24 + bob), (21, 23 + bob), (20, 27 + bob),
                  (18, 29 + bob)], HAIR_LIGHT, False)

    # 目の形は記事素体の完成度が高いので打ち直さない。虹彩色だけ琥珀へ統一する。
    dark_eye = {(57, 28, 34, 255), (15, 38, 49, 255)}
    mid_eye = {(128, 50, 60, 255), (19, 128, 248, 255)}
    bright_eye = {(248, 82, 74, 255), (67, 181, 193, 255)}
    pixels = image.load()
    for y in range(33 + bob, 41 + bob):
        for x in range(14, 34):
            color = pixels[x, y]
            if color in dark_eye:
                pixels[x, y] = EYE
            elif color in mid_eye:
                pixels[x, y] = IRIS
            elif color in bright_eye:
                pixels[x, y] = EYE_LIGHT

    # 小さな制帽。顔より目立たない幅に抑え、赤をここ・ネクタイ・パイピングへ反復する。
    paint(image, [(12, 16 + bob), (15, 11 + bob), (27, 9 + bob),
                  (33, 12 + bob), (34, 17 + bob)], RED)
    paint(image, [(14, 13 + bob), (19, 10 + bob), (27, 10 + bob),
                  (30, 12 + bob), (21, 13 + bob)], RED_LIGHT, False)
    paint(image, [(12, 16 + bob), (34, 16 + bob), (34, 19 + bob),
                  (16, 19 + bob), (11, 18 + bob)], COAT_SHADE, False)
    paint(image, [(22, 14 + bob), (24, 14 + bob), (25, 16 + bob),
                  (23, 18 + bob), (21, 16 + bob)], BRASS, False)

    # 襟・ネクタイ・ダブルのボタン。装飾は一画素単位に限定し、面を細切れにしない。
    paint(image, [(18, 42 + bob), (24, 46 + bob), (21, 49 + bob),
                  (16, 45 + bob)], CREAM, False)
    paint(image, [(30, 42 + bob), (24, 46 + bob), (27, 49 + bob),
                  (32, 45 + bob)], CREAM_SHADE, False)
    paint(image, [(23, 45 + bob), (26, 45 + bob), (26, 49 + bob),
                  (24, 52 + bob), (22, 49 + bob)], RED, False)
    draw = ImageDraw.Draw(image)
    draw.line([(16, 46 + bob), (16, 57 + bob)], fill=RED, width=1)
    draw.line([(32, 46 + bob), (32, 57 + bob)], fill=RED, width=1)
    draw.line([(18, 58 + bob), (30, 58 + bob)], fill=RED, width=1)
    for y in (50 + bob, 54 + bob):
        image.putpixel((21, y), BRASS)
        image.putpixel((27, y), BRASS)
    draw.line([(27, 54 + bob), (30, 56 + bob), (28, 58 + bob)], fill=BRASS, width=1)

    # 靴底は暗い一本線で締める。足の左右差と交差自体は素体から取得済み。
    for x in range(CELL_W):
        if base.getpixel((x, 71))[3]:
            image.putpixel((x, 71), OUTLINE)
    return image


def sheet(frames: list[Image.Image]) -> Image.Image:
    image = Image.new("RGBA", (CELL_W * 3, CELL_H), (0, 0, 0, 0))
    for index, frame in enumerate(frames):
        image.alpha_composite(frame, (CELL_W * index, 0))
    return image


def json_doc(bases: list[Image.Image], finals: list[Image.Image]) -> dict:
    all_colors = sorted({pixel for frame in bases + finals for pixel in frame.getdata() if pixel[3]})
    glyphs = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!$%&()*+,-/:;<=>?@[]^_{}~"
    if len(all_colors) > len(glyphs):
        raise ValueError("palette is too large for one-character glyphs")
    color_to_glyph = {color: glyphs[index] for index, color in enumerate(all_colors)}
    palette = {
        f"mvColor{index:02d}": {"rgb": [round(channel / 255, 8) for channel in color[:3]]}
        for index, color in enumerate(all_colors)
    }
    legend = {glyphs[index]: f"mvColor{index:02d}" for index in range(len(all_colors))}

    def rows(frame: Image.Image) -> list[str]:
        return ["".join(color_to_glyph.get(frame.getpixel((x, y)), ".") for x in range(CELL_W))
                for y in range(CELL_H)]

    return {
        "version": 1,
        "note": "記事掲載の48×72三頭身素体を500%画像から最近傍で復元し、正面3コマへ夜行列車の少女車掌を手打ちで重ねた候補。",
        "entityId": "mv72.conductor.front.v2",
        "palette": palette,
        "legend": legend,
        "sprites": {
            "articleBaseFront": {
                "note": "記事と同じ正面F0/F1/F2素体。F0/F2はF1より1px下がる。",
                "anchor": {"x": 0, "y": 0},
                "frames": {f"front{phase}": rows(frame) for phase, frame in enumerate(bases)},
            },
            "nightTrainConductorFront": {
                "note": "灰紫の髪、赤い制帽、紺のダブルコート、琥珀の瞳を持つ夜行列車の少女車掌。",
                "anchor": {"x": 0, "y": 0},
                "frames": {f"front{phase}": rows(frame) for phase, frame in enumerate(finals)},
            },
        },
    }


def main() -> None:
    DEBUG.mkdir(parents=True, exist_ok=True)
    bases = extract_bases()
    overlays = [overlay_for(base, phase) for phase, base in enumerate(bases)]
    finals = [Image.alpha_composite(base, overlay) for base, overlay in zip(bases, overlays)]
    base_sheet = sheet(bases)
    overlay_sheet = sheet(overlays)
    final_sheet = sheet(finals)
    base_sheet.save(DIR / "article-base-front-48x72.png")
    overlay_sheet.save(DIR / "article-base-conductor-overlay-v2.png")
    final_sheet.save(DIR / "article-base-conductor-front-v2.png")
    base_sheet.resize((576, 288), Image.Resampling.NEAREST).save(DEBUG / "mv72-article-base-front-4x.png")
    overlay_sheet.resize((576, 288), Image.Resampling.NEAREST).save(DEBUG / "mv72-conductor-overlay-v2-4x.png")
    final_sheet.resize((576, 288), Image.Resampling.NEAREST).save(DEBUG / "mv72-conductor-front-v2-4x.png")
    animation = [finals[index].resize((192, 288), Image.Resampling.NEAREST)
                 for index in (0, 1, 2, 1)]
    animation[0].save(DEBUG / "mv72-conductor-front-v2.gif", save_all=True,
                      append_images=animation[1:], duration=170, loop=0, disposal=2)
    (DIR / "mv72-conductor-front-v2.sprite.json").write_text(
        json.dumps(json_doc(bases, finals), ensure_ascii=False, indent=1) + "\n")
    print(DIR.relative_to(ROOT))


if __name__ == "__main__":
    main()
