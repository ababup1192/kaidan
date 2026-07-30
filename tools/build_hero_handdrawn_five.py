#!/usr/bin/env python3
"""原画と 02-nearest を見本に、主人公を24x32へ直接描く5案を生成する。"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "atelier" / "hero-handdrawn-five"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32

PALETTE = {
    "ink": (30, 14, 17),
    "hairDeep": (91, 40, 24),
    "hair": (153, 82, 51),
    "hairShine": (235, 151, 76),
    "skin": (254, 221, 195),
    "skinShade": (238, 159, 109),
    "blush": (247, 139, 137),
    "eye": (58, 22, 15),
    "eyeLight": (249, 232, 178),
    "white": (254, 254, 254),
    "whiteShade": (216, 222, 228),
    "accent": (157, 174, 201),
    "shoe": (222, 18, 25),
    "shoeLight": (255, 55, 66),
    "shoeShade": (121, 10, 14),
}


class Sprite:
    def __init__(self) -> None:
        self.im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        self.px = self.im.load()

    def dot(self, x: int, y: int, color: str) -> None:
        if 0 <= x < W and 0 <= y < H:
            self.px[x, y] = (*PALETTE[color], 255)

    def run(self, y: int, x0: int, x1: int, color: str) -> None:
        for x in range(x0, x1 + 1):
            self.dot(x, y, color)

    def rect(self, x0: int, y0: int, x1: int, y1: int, color: str) -> None:
        for y in range(y0, y1 + 1):
            self.run(y, x0, x1, color)


def hair_and_face(s: Sprite, style: int) -> None:
    # 大きな丸いボブ。外周を途切れない濃色1pxで囲う。
    spans = {
        0: (9, 14), 1: (7, 16), 2: (6, 18), 3: (5, 18),
        4: (4, 19), 5: (4, 19), 6: (3, 20), 7: (3, 20),
        8: (3, 20), 9: (3, 20), 10: (3, 20), 11: (3, 20),
        12: (4, 19), 13: (5, 18),
    }
    for y, (a, b) in spans.items():
        s.run(y, a, b, "ink")
    for y in range(1, 13):
        a, b = spans[y]
        s.run(y, a + 1, b - 1, "hair")

    # 外周の影と、房として読める大きな色面。
    for y, a, b in ((3, 5, 6), (4, 4, 6), (5, 4, 5), (7, 4, 5),
                    (9, 4, 5), (10, 4, 6), (11, 4, 7), (12, 5, 8),
                    (5, 18, 18), (6, 18, 19), (7, 18, 19), (8, 18, 19),
                    (9, 18, 19), (10, 17, 19), (11, 16, 18), (12, 15, 17)):
        s.run(y, a, b, "hairDeep")
    for x, y in ((7, 2), (8, 2), (6, 3), (7, 3), (6, 4)):
        s.dot(x, y, "hairShine")

    # 顔。前髪は3つの大きな房、目は左右とも必ず残す。
    for y, a, b in ((6, 8, 15), (7, 7, 16), (8, 7, 16),
                    (9, 7, 16), (10, 7, 16), (11, 7, 16), (12, 8, 15)):
        s.run(y, a, b, "skin")
    for x, y in ((7, 7), (8, 6), (9, 7), (10, 8),
                 (13, 8), (14, 7), (15, 6), (16, 7)):
        s.dot(x, y, "hairDeep")
    s.run(6, 9, 14, "hair")
    s.run(7, 10, 13, "hair")

    if style == 1:  # 顔優先: 縦長2pxの目と小さなハイライト
        s.rect(8, 9, 9, 10, "eye")
        s.rect(14, 9, 15, 10, "eye")
        s.dot(8, 9, "eyeLight")
        s.dot(14, 9, "eyeLight")
    elif style == 4:  # 少し横目で非対称
        s.rect(8, 9, 9, 10, "eye")
        s.rect(14, 9, 15, 10, "eye")
        s.dot(9, 9, "eyeLight")
        s.dot(15, 9, "eyeLight")
    else:
        s.rect(8, 9, 9, 10, "eye")
        s.rect(14, 9, 15, 10, "eye")
        s.dot(8, 9, "eyeLight")
        s.dot(14, 9, "eyeLight")
    s.run(11, 7, 8, "blush")
    s.run(11, 15, 16, "blush")
    s.run(12, 11, 12, "skinShade")

    # 白リボン。黒い隙間で髪から分離させる。
    if style == 4:
        ribbon = [(18, 2), (19, 2), (17, 3), (18, 3), (19, 3),
                  (18, 4), (19, 4), (20, 4), (17, 5), (18, 5),
                  (19, 6), (20, 6), (18, 7)]
    else:
        ribbon = [(18, 2), (19, 2), (17, 3), (18, 3), (19, 3),
                  (16, 4), (17, 4), (18, 4), (19, 4), (20, 4),
                  (17, 5), (18, 5), (20, 5), (17, 6), (18, 6)]
    for x, y in ribbon:
        s.dot(x, y, "white")
    for x, y in ((18, 4), (19, 4), (18, 5)):
        if s.px[x, y][3]:
            s.dot(x, y, "whiteShade")


def dress(s: Sprite, style: int) -> None:
    # 首と肩。輪郭の内側へ服を置き、髪との境を潰さない。
    s.rect(10, 13, 13, 15, "skinShade")
    outline = {
        14: (8, 15), 15: (7, 16), 16: (6, 17), 17: (6, 17),
        18: (6, 17), 19: (6, 17), 20: (6, 17), 21: (6, 17),
        22: (6, 17), 23: (6, 17), 24: (7, 16),
    }
    for y, (a, b) in outline.items():
        s.run(y, a, b, "ink")
        s.run(y, a + 1, b - 1, "white")

    # パフ袖と両手を「白 / 黒 / 肌」の3段で読む。
    for y in (15, 16, 17):
        s.dot(6, y, "white")
        s.dot(17, y, "white")
    s.run(18, 5, 7, "ink"); s.run(18, 16, 18, "ink")
    s.run(19, 5, 7, "skin"); s.run(19, 16, 18, "skin")
    s.run(20, 5, 7, "skin"); s.run(20, 16, 18, "skin")
    s.dot(5, 21, "ink"); s.dot(6, 21, "skinShade"); s.dot(7, 21, "ink")
    s.dot(16, 21, "ink"); s.dot(17, 21, "skinShade"); s.dot(18, 21, "ink")

    # 襟と縫い目は線ではなく、短い記号として置く。
    s.dot(9, 15, "accent"); s.dot(14, 15, "accent")
    s.dot(10, 16, "accent"); s.dot(13, 16, "accent")
    if style in (0, 3):
        s.run(17, 11, 12, "whiteShade")
    if style == 3:  # 服優先: 面で読める左右の陰と裾中央
        for y in range(18, 24):
            s.dot(8, y, "whiteShade")
            s.dot(15, y, "accent" if y in (18, 22) else "whiteShade")
        s.run(24, 10, 13, "whiteShade")
    elif style == 2:  # 可読性優先: 裾を少し広げ、影を左右対称に
        s.dot(7, 22, "whiteShade"); s.dot(16, 22, "whiteShade")
        s.dot(7, 23, "whiteShade"); s.dot(16, 23, "whiteShade")
        s.run(24, 9, 10, "whiteShade"); s.run(24, 13, 14, "whiteShade")
    else:
        s.dot(8, 19, "whiteShade"); s.dot(15, 19, "whiteShade")
        s.dot(8, 20, "whiteShade"); s.dot(15, 20, "whiteShade")
        s.dot(8, 23, "whiteShade"); s.dot(15, 23, "whiteShade")


def legs_and_shoes(s: Sprite, style: int) -> None:
    # 両脚間の透明1pxを最後まで保つ。
    s.rect(8, 25, 10, 27, "ink")
    s.rect(13, 25, 15, 27, "ink")
    s.rect(9, 25, 10, 26, "skinShade")
    s.rect(13, 25, 14, 26, "skinShade")
    s.run(27, 9, 10, "white")
    s.run(27, 13, 14, "white")
    # メリージェーンを2つの赤い塊として、暗色の靴底で締める。
    s.rect(8, 28, 10, 30, "shoeShade")
    s.rect(13, 28, 15, 30, "shoeShade")
    s.run(28, 9, 10, "shoe")
    s.run(28, 13, 14, "shoe")
    s.run(29, 8, 10, "shoe")
    s.run(29, 13, 15, "shoe")
    if style == 2:
        s.dot(9, 29, "shoeLight"); s.dot(14, 29, "shoeLight")
    else:
        s.dot(8, 29, "shoeLight"); s.dot(13, 29, "shoeLight")
    s.run(30, 8, 10, "ink")
    s.run(30, 13, 15, "ink")


def make(style: int) -> Image.Image:
    s = Sprite()
    hair_and_face(s, style)
    dress(s, style)
    legs_and_shoes(s, style)

    # 案ごとの構図差。1pxノイズではなく、形の読みを変える。
    if style == 0:  # 原画忠実: 左髪の大きなハイライト
        s.run(3, 7, 8, "hairShine"); s.dot(6, 4, "hairShine")
    elif style == 1:  # 顔優先: 頬を1px内側へ、口を中央に
        s.dot(7, 11, "skin"); s.dot(16, 11, "skin")
        s.dot(8, 11, "blush"); s.dot(15, 11, "blush")
        s.dot(11, 12, "skinShade")
    elif style == 2:  # 可読性優先: 髪端を細くし腕の周囲に空気を作る
        for y in (10, 11):
            s.px[3, y] = (0, 0, 0, 0); s.px[20, y] = (0, 0, 0, 0)
            s.dot(4, y, "ink"); s.dot(19, y, "ink")
    elif style == 3:  # 衣装優先: 青灰の胸当て記号
        s.dot(11, 16, "whiteShade"); s.dot(12, 16, "whiteShade")
        s.dot(11, 17, "accent"); s.dot(12, 17, "accent")
    elif style == 4:  # シルエット優先: 片側の髪房を一段長く
        s.dot(4, 13, "ink"); s.dot(5, 13, "hairDeep"); s.dot(6, 13, "ink")
    return s.im


NAMES = [
    ("A-faithful", "A 原画忠実: 02-nearestの比率を整理し、原画の髪・白ワンピ・赤靴を素直に残す。"),
    ("B-face", "B 顔優先: 両目・頬・小さな口の間隔を優先し、表情の可愛さを強める。"),
    ("C-readable", "C 可読性優先: 外周、両手、左右の脚と靴を最も明確に分ける。"),
    ("D-dress", "D 衣装優先: 白い面を保ちつつ青灰の襟と影でワンピースの立体を示す。"),
    ("E-silhouette", "E シルエット優先: 非対称の髪房と大きな白リボンで本人性を強める。"),
]


def rows(image: Image.Image) -> list[str]:
    glyphs = "0123456789ABCDE"
    rgb_to_glyph = {rgb: glyphs[i] for i, rgb in enumerate(PALETTE.values())}
    px = image.load()
    return ["".join("." if px[x, y][3] == 0 else rgb_to_glyph[px[x, y][:3]]
                    for x in range(W)) for y in range(H)]


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    images = [make(i) for i in range(5)]
    for (name, _), image in zip(NAMES, images):
        image.save(OUT / f"{name}.png")

    sheet = Image.new("RGBA", (W * 5, H), (0, 0, 0, 0))
    for i, image in enumerate(images):
        sheet.alpha_composite(image, (i * W, 0))
    sheet.save(OUT / "hero-handdrawn-five.png")

    glyphs = "0123456789ABCDE"
    doc = {
        "version": 1,
        "note": "圧縮前ImageGen原画と02-nearestだけを参照し、縮小せず24x32へ直接打った主人公正面5案。",
        "entityId": "kaidan.hero.handdrawn.five.v1",
        "palette": {name: {"rgb": [round(v / 255, 8) for v in rgb]}
                    for name, rgb in PALETTE.items()},
        "legend": {glyphs[i]: name for i, name in enumerate(PALETTE)},
        "sprites": {name: {"note": note, "anchor": {"x": 0, "y": 0},
                           "frames": {"front": rows(image)}}
                    for (name, note), image in zip(NAMES, images)},
    }
    (OUT / "hero-handdrawn-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n")

    scale, card_w, top = 14, 24 * 14 + 16, 34
    preview = Image.new("RGBA", (card_w * 6, top + H * scale + 14), (110, 139, 139, 255))
    draw = ImageDraw.Draw(preview)
    reference = Image.open(ROOT / "atelier" / "hero-compression-lab" / "02-nearest.png").convert("RGBA")
    draw.text((8, 8), "REFERENCE 02-nearest", fill=(255, 238, 175, 255))
    preview.alpha_composite(reference.resize((W * scale, H * scale), Image.Resampling.NEAREST),
                            (8, top))
    for i, ((name, _), image) in enumerate(zip(NAMES, images)):
        x = (i + 1) * card_w + 8
        draw.text((x, 8), name, fill=(255, 250, 238, 255))
        preview.alpha_composite(image.resize((W * scale, H * scale), Image.Resampling.NEAREST), (x, top))
    preview.save(DEBUG / "hero-handdrawn-five-v1.png")
    print(OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
