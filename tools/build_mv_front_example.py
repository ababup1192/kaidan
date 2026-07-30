#!/usr/bin/env python3
"""MV互換48×48の正面素体3コマと、素体へ重ねたオリジナルキャラを作る。"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "atelier" / "mv-front-example"
DEBUG = ROOT / "debug" / "atelier"
CELL = 48

COLORS = {
    "outline": (25, 24, 32, 255),
    "skin": (239, 176, 128, 255),
    "skinLight": (255, 207, 158, 255),
    "skinShade": (196, 123, 91, 255),
    "base": (215, 219, 224, 255),
    "baseShade": (145, 151, 164, 255),
    "eye": (39, 43, 58, 255),
    "hair": (38, 102, 139, 255),
    "hairLight": (67, 145, 174, 255),
    "hairShade": (24, 61, 92, 255),
    "coat": (205, 120, 44, 255),
    "coatLight": (235, 158, 64, 255),
    "coatShade": (145, 73, 34, 255),
    "scarf": (54, 154, 139, 255),
    "scarfLight": (91, 191, 165, 255),
    "shorts": (43, 52, 81, 255),
    "shortsLight": (73, 84, 119, 255),
    "boot": (91, 54, 39, 255),
    "bootLight": (137, 83, 51, 255),
    "bag": (142, 55, 45, 255),
    "brass": (230, 181, 68, 255),
}


def mask_shape(points: list[tuple[int, int]]) -> Image.Image:
    mask = Image.new("L", (CELL, CELL), 0)
    ImageDraw.Draw(mask).polygon(points, fill=255)
    return mask


def paint(image: Image.Image, points: list[tuple[int, int]], color: str,
          outline: bool = True) -> None:
    mask = mask_shape(points)
    if outline:
        expanded = mask.filter(ImageFilter.MaxFilter(3))
        border = Image.new("L", (CELL, CELL), 0)
        border_data = [max(0, a - b) for a, b in zip(expanded.getdata(), mask.getdata())]
        border.putdata(border_data)
        image.paste(COLORS["outline"], mask=border)
    image.paste(COLORS[color], mask=mask)


def rect(image: Image.Image, box: tuple[int, int, int, int], color: str,
         outline: bool = True) -> None:
    x0, y0, x1, y1 = box
    paint(image, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], color, outline)


def shifted(points: list[tuple[int, int]], dy: int) -> list[tuple[int, int]]:
    return [(x, y + dy) for x, y in points]


def base_frame(phase: int) -> Image.Image:
    """裸ではなく薄い作業着を着た、関節位置確認用の正面素体。"""
    image = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    bob = 0 if phase == 1 else 1

    # 奥側の脚と腕から描く。0/2で前後を交換する。
    if phase == 0:
        back_leg = [(26, 37), (30, 37), (30, 43), (29, 45), (25, 45), (25, 40)]
        front_leg = [(18, 37), (22, 37), (22, 43), (20, 46), (15, 46), (15, 43), (18, 41)]
        back_arm = [(32, 28), (36, 29), (36, 37), (34, 40), (31, 39), (33, 35)]
        front_arm = [(16, 28), (19, 30), (18, 35), (22, 38), (20, 41), (16, 38), (14, 33)]
    elif phase == 2:
        back_leg = [(18, 37), (22, 37), (23, 40), (23, 45), (19, 45), (17, 43)]
        front_leg = [(26, 37), (30, 37), (30, 41), (33, 43), (33, 46), (28, 46), (25, 43)]
        back_arm = [(12, 29), (16, 28), (17, 35), (15, 39), (12, 40), (11, 36)]
        front_arm = [(29, 30), (32, 28), (35, 33), (34, 38), (30, 41), (28, 38), (31, 35)]
    else:
        back_leg = [(25, 37), (29, 37), (29, 44), (25, 44)]
        front_leg = [(19, 37), (23, 37), (23, 44), (19, 44)]
        back_arm = [(32, 28), (36, 29), (36, 38), (33, 41), (31, 39), (33, 35)]
        front_arm = [(12, 29), (16, 28), (17, 35), (15, 39), (12, 41), (11, 37)]

    paint(image, shifted(back_leg, bob), "skinShade")
    paint(image, shifted(back_arm, bob), "skinShade")
    paint(image, shifted(front_leg, bob), "skin")
    paint(image, shifted(front_arm, bob), "skin")

    # 胴体と骨盤。ここが衣装を載せる基準になる。
    paint(image, shifted([(18, 26), (30, 26), (33, 30), (31, 38),
                          (28, 40), (20, 40), (17, 38), (15, 30)], bob), "base")
    paint(image, shifted([(27, 28), (31, 30), (29, 37), (26, 39),
                          (25, 31)], bob), "baseShade", outline=False)
    rect(image, (21, 23 + bob, 27, 29 + bob), "skin")

    # 顔。F0/F2も顔を含めて全体を1px下げる。
    paint(image, shifted([(15, 7), (32, 7), (36, 11), (36, 21),
                          (32, 26), (16, 26), (12, 21), (12, 11)], bob), "skin")
    paint(image, shifted([(30, 8), (35, 12), (35, 21), (31, 25),
                          (28, 24), (31, 18)], bob), "skinShade", outline=False)
    rect(image, (10, 14 + bob, 13, 20 + bob), "skin")
    rect(image, (35, 14 + bob, 38, 20 + bob), "skinShade")
    rect(image, (18, 15 + bob, 20, 18 + bob), "eye", outline=False)
    rect(image, (28, 15 + bob, 30, 18 + bob), "eye", outline=False)
    rect(image, (19, 15 + bob, 19, 15 + bob), "skinLight", outline=False)
    rect(image, (29, 15 + bob, 29, 15 + bob), "skinLight", outline=False)
    rect(image, (23, 22 + bob, 25, 22 + bob), "skinShade", outline=False)
    return image


def character_overlay(phase: int) -> Image.Image:
    image = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
    bob = 0 if phase == 1 else 1

    # 青緑の短髪。顔を隠さないよう、頭頂・横髪・前髪を一つの塊にする。
    hair = shifted([(13, 5), (18, 2), (30, 3), (36, 8), (38, 14),
                    (36, 23), (33, 25), (32, 18), (30, 13), (27, 15),
                    (24, 12), (21, 16), (18, 13), (15, 17), (14, 24),
                    (11, 21), (10, 12)], bob)
    paint(image, hair, "hair")
    paint(image, shifted([(15, 6), (19, 4), (27, 4), (25, 7),
                          (18, 9), (13, 13)], bob), "hairLight", outline=False)
    paint(image, shifted([(31, 7), (36, 10), (37, 17), (34, 23),
                          (32, 22), (33, 14)], bob), "hairShade", outline=False)

    # コートの袖は素体の腕に沿って別形状にする。
    if phase == 0:
        back_sleeve = [(31, 28), (35, 29), (35, 34), (32, 36), (30, 33)]
        front_sleeve = [(15, 28), (19, 30), (18, 34), (16, 36), (13, 32)]
    elif phase == 2:
        back_sleeve = [(12, 29), (16, 28), (17, 34), (14, 36), (11, 34)]
        front_sleeve = [(29, 30), (32, 28), (35, 32), (34, 36), (31, 35)]
    else:
        back_sleeve = [(31, 28), (35, 29), (35, 35), (32, 37), (30, 34)]
        front_sleeve = [(13, 29), (17, 28), (18, 34), (15, 37), (12, 35)]
    paint(image, shifted(back_sleeve, bob), "coatShade")
    paint(image, shifted(front_sleeve, bob), "coat")

    paint(image, shifted([(18, 27), (30, 27), (33, 31), (31, 39),
                          (28, 41), (19, 41), (16, 38), (15, 31)], bob), "coat")
    paint(image, shifted([(17, 29), (20, 27), (20, 38), (18, 39),
                          (16, 35)], bob), "coatLight", outline=False)
    paint(image, shifted([(27, 28), (31, 30), (30, 38), (27, 40),
                          (26, 33)], bob), "coatShade", outline=False)

    # スカーフと真鍮留め具。
    paint(image, shifted([(18, 25), (30, 25), (31, 28), (27, 31),
                          (22, 29), (17, 28)], bob), "scarf")
    paint(image, shifted([(18, 25), (23, 25), (21, 28), (18, 27)], bob),
          "scarfLight", outline=False)
    rect(image, (23, 29 + bob, 25, 31 + bob), "brass")

    # 短パンと靴。足の前後は素体と同じphaseを使う。
    paint(image, shifted([(18, 38), (30, 38), (30, 42), (26, 42),
                          (24, 40), (22, 42), (18, 42)], bob), "shorts")
    rect(image, (19, 39 + bob, 22, 41 + bob), "shortsLight", outline=False)
    if phase == 0:
        paint(image, shifted([(25, 41), (30, 41), (30, 45), (25, 45)], bob), "boot")
        paint(image, shifted([(15, 42), (21, 42), (21, 46), (14, 46), (14, 44)], bob), "bootLight")
    elif phase == 2:
        paint(image, shifted([(18, 41), (23, 41), (23, 45), (18, 45)], bob), "boot")
        paint(image, shifted([(27, 42), (33, 42), (34, 44), (34, 46), (27, 46)], bob), "bootLight")
    else:
        paint(image, [(18, 42), (23, 42), (23, 46), (17, 46), (17, 44)], "bootLight")
        paint(image, [(25, 42), (30, 42), (31, 44), (31, 46), (25, 46)], "boot")

    # 赤い郵便鞄。左右非対称なオリジナル要素。
    paint(image, shifted([(32, 31), (38, 32), (39, 39), (34, 41), (31, 38)], bob), "bag")
    rect(image, (34, 34 + bob, 37, 35 + bob), "brass", outline=False)
    ImageDraw.Draw(image).line([(28, 27 + bob), (35, 34 + bob)], fill=COLORS["coatShade"], width=1)
    return image


def sheet(frames: list[Image.Image]) -> Image.Image:
    result = Image.new("RGBA", (CELL * len(frames), CELL), (0, 0, 0, 0))
    for index, frame in enumerate(frames):
        result.alpha_composite(frame, (CELL * index, 0))
    return result


def rows_of(image: Image.Image, lookup: dict[tuple[int, int, int, int], str]) -> list[str]:
    return ["".join(lookup.get(image.getpixel((x, y)), ".") for x in range(CELL))
            for y in range(CELL)]


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    bases = [base_frame(phase) for phase in (0, 1, 2)]
    overlays = [character_overlay(phase) for phase in (0, 1, 2)]
    finals = [Image.alpha_composite(base, overlay) for base, overlay in zip(bases, overlays)]

    base_sheet = sheet(bases)
    overlay_sheet = sheet(overlays)
    final_sheet = sheet(finals)
    base_sheet.save(OUT / "base-front.png")
    overlay_sheet.save(OUT / "character-overlay-front.png")
    final_sheet.save(OUT / "original-character-front.png")
    base_sheet.resize((base_sheet.width * 4, base_sheet.height * 4), Image.Resampling.NEAREST).save(
        DEBUG / "mv-base-front-4x.png")
    overlay_sheet.resize((overlay_sheet.width * 4, overlay_sheet.height * 4), Image.Resampling.NEAREST).save(
        DEBUG / "mv-overlay-front-4x.png")
    final_sheet.resize((final_sheet.width * 4, final_sheet.height * 4), Image.Resampling.NEAREST).save(
        DEBUG / "mv-original-character-front-4x.png")

    animation = [finals[index].resize((CELL * 4, CELL * 4), Image.Resampling.NEAREST)
                 for index in (0, 1, 2, 1)]
    animation[0].save(DEBUG / "mv-original-character-front.gif", save_all=True,
                      append_images=animation[1:], duration=170, loop=0, disposal=2)

    glyphs = "eSsabdEhkHcCqQnNlLrRgGm"
    names = list(COLORS)
    lookup = {COLORS[name]: glyph for name, glyph in zip(names, glyphs)}
    palette = {
        name: {"rgb": [round(channel / 255, 8) for channel in rgba[:3]]}
        for name, rgba in COLORS.items()
    }
    document = {
        "version": 1,
        "note": "MV互換48×48・正面3コマだけの学習用候補。素体へ髪・衣装・靴・鞄を重ねたオリジナル郵便屋。",
        "entityId": "mv.front.example",
        "palette": palette,
        "legend": {glyph: name for name, glyph in zip(names, glyphs)},
        "sprites": {
            "mvBaseFront": {
                "note": "関節・接地・前後関係を決める正面素体。0/2は全体を1px下げる。",
                "anchor": {"x": 0, "y": 0},
                "frames": {f"front{phase}": rows_of(frame, lookup)
                           for phase, frame in enumerate(bases)},
            },
            "mvOriginalFront": {
                "note": "青緑の短髪、橙のコート、赤い郵便鞄を持つオリジナルキャラ。",
                "anchor": {"x": 0, "y": 0},
                "frames": {f"front{phase}": rows_of(frame, lookup)
                           for phase, frame in enumerate(finals)},
            },
        },
    }
    (OUT / "mv-front-example.sprite.json").write_text(
        json.dumps(document, ensure_ascii=False, indent=1) + "\n")
    print(OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
