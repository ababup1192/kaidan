#!/usr/bin/env python3
"""nearest基準像と原画を見本に、巫女風少女を24×32で5案直打ちする。"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "atelier" / "shrine-girl-handdrawn-five"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32

COLORS = {
    "i": (31, 14, 22, 255), "h": (66, 28, 40, 255), "H": (91, 44, 55, 255),
    "l": (130, 70, 75, 255), "s": (255, 213, 169, 255), "S": (229, 151, 105, 255),
    "c": (255, 239, 211, 255), "C": (210, 181, 154, 255),
    "n": (39, 51, 83, 255), "N": (17, 23, 44, 255), "L": (65, 79, 113, 255),
    "r": (185, 44, 49, 255), "R": (111, 20, 29, 255), "q": (225, 67, 61, 255),
    "w": (240, 222, 199, 255), "b": (58, 31, 38, 255),
}


class Px:
    def __init__(self) -> None:
        self.a = [["." for _ in range(W)] for _ in range(H)]

    def run(self, y: int, x0: int, x1: int, g: str) -> None:
        if 0 <= y < H:
            for x in range(max(0, x0), min(W - 1, x1) + 1):
                self.a[y][x] = g

    def runs(self, g: str, spans: list[tuple[int, int, int]]) -> None:
        for y, x0, x1 in spans:
            self.run(y, x0, x1, g)

    def dot(self, x: int, y: int, g: str) -> None:
        self.run(y, x, x, g)

    def rows(self) -> list[str]:
        return ["".join(row) for row in self.a]


def ribbon(q: Px, style: int) -> None:
    shapes = [
        ([(1, 17, 20), (2, 16, 22), (3, 17, 22), (4, 16, 21), (5, 17, 20)],
         [(1, 18, 19), (2, 17, 19), (2, 21, 21), (3, 18, 21), (4, 17, 19)]),
        ([(1, 16, 20), (2, 15, 22), (3, 16, 22), (4, 15, 21), (5, 17, 20)],
         [(1, 17, 19), (2, 16, 19), (2, 21, 21), (3, 17, 21), (4, 16, 19)]),
        ([(2, 17, 20), (3, 16, 21), (4, 17, 22), (5, 16, 21)],
         [(2, 18, 19), (3, 17, 19), (3, 21, 21), (4, 18, 21), (5, 17, 19)]),
        ([(1, 17, 20), (2, 16, 22), (3, 17, 22), (4, 16, 21), (5, 17, 20)],
         [(1, 18, 19), (2, 17, 19), (2, 21, 21), (3, 18, 21), (4, 17, 19)]),
        ([(2, 16, 19), (3, 15, 21), (4, 16, 22), (5, 17, 21)],
         [(2, 17, 18), (3, 16, 18), (3, 20, 20), (4, 17, 21), (5, 18, 20)]),
    ][style]
    q.runs("i", shapes[0])
    q.runs("c", shapes[1])
    q.dot(20, 3, "C")


def face(q: Px, style: int, y0: int = 7) -> None:
    # 顔窓と前髪は案別。全案で両目と口を独立した連続画素にする。
    windows = [
        [(y0, 8, 15), (y0 + 1, 7, 16), (y0 + 2, 6, 17),
         (y0 + 3, 6, 17), (y0 + 4, 7, 16), (y0 + 5, 8, 15)],
        [(y0, 8, 15), (y0 + 1, 6, 17), (y0 + 2, 5, 18),
         (y0 + 3, 5, 18), (y0 + 4, 6, 17), (y0 + 5, 8, 15)],
        [(y0, 9, 14), (y0 + 1, 7, 16), (y0 + 2, 7, 16),
         (y0 + 3, 7, 16), (y0 + 4, 8, 15)],
        [(y0, 8, 15), (y0 + 1, 7, 16), (y0 + 2, 6, 17),
         (y0 + 3, 6, 17), (y0 + 4, 7, 16), (y0 + 5, 9, 14)],
        [(y0, 9, 15), (y0 + 1, 7, 17), (y0 + 2, 6, 17),
         (y0 + 3, 6, 17), (y0 + 4, 7, 16), (y0 + 5, 9, 14)],
    ][style]
    q.runs("s", windows)
    bangs = [
        [(y0, 6, 9), (y0, 14, 17), (y0 + 1, 7, 8), (y0 + 1, 15, 16)],
        [(y0, 5, 9), (y0, 14, 18), (y0 + 1, 6, 8), (y0 + 1, 15, 17)],
        [(y0, 7, 9), (y0, 14, 16), (y0 + 1, 7, 8), (y0 + 1, 15, 16)],
        [(y0, 6, 8), (y0, 13, 17), (y0 + 1, 7, 8), (y0 + 1, 14, 16)],
        [(y0, 5, 10), (y0, 15, 18), (y0 + 1, 6, 9), (y0 + 1, 16, 17),
         (y0 + 2, 7, 8)],
    ][style]
    q.runs("h", bangs)
    eye_y = y0 + 2
    if style == 2:
        q.dot(9, eye_y, "i"); q.dot(14, eye_y, "i")
    elif style == 4:
        q.dot(9, eye_y, "i")
        q.runs("i", [(eye_y, 14, 15), (eye_y + 1, 14, 15)])
        q.dot(14, eye_y, "c")
    else:
        for x in (8, 14):
            q.runs("i", [(eye_y, x, x + 1), (eye_y + 1, x, x + 1)])
            q.dot(x, eye_y, "c")
    q.dot(7 if style != 1 else 6, eye_y + 2, "S")
    q.dot(16 if style != 1 else 17, eye_y + 2, "S")
    q.dot(11, eye_y + 2, "R")


def hair(q: Px, style: int) -> int:
    outers = [
        [(0, 8, 15), (1, 5, 18), (2, 4, 20), (3, 3, 21), (4, 2, 22),
         (5, 2, 22), (6, 1, 22), (7, 1, 22), (8, 1, 22), (9, 1, 22),
         (10, 2, 21), (11, 3, 20), (12, 4, 19), (13, 5, 18)],
        [(0, 7, 16), (1, 4, 19), (2, 3, 20), (3, 2, 21), (4, 1, 22),
         (5, 1, 22), (6, 1, 22), (7, 0, 23), (8, 0, 23), (9, 1, 22),
         (10, 1, 22), (11, 2, 21), (12, 3, 20), (13, 5, 18)],
        [(2, 8, 15), (3, 6, 17), (4, 5, 18), (5, 4, 19), (6, 3, 20),
         (7, 3, 20), (8, 3, 20), (9, 3, 20), (10, 3, 20), (11, 4, 19),
         (12, 5, 18), (13, 6, 17), (14, 7, 16)],
        [(1, 8, 15), (2, 5, 18), (3, 4, 20), (4, 3, 21), (5, 2, 22),
         (6, 2, 22), (7, 1, 22), (8, 1, 22), (9, 1, 22), (10, 2, 21),
         (11, 2, 21), (12, 3, 20), (13, 4, 19)],
        [(1, 7, 15), (2, 5, 18), (3, 3, 20), (4, 2, 21), (5, 1, 22),
         (6, 1, 22), (7, 1, 22), (8, 1, 22), (9, 1, 22), (10, 1, 21),
         (11, 2, 21), (12, 2, 20), (13, 3, 19), (14, 4, 18)],
    ][style]
    q.runs("i", outers)
    inner = [(y, x0 + 1, x1 - 1) for y, x0, x1 in outers if x1 - x0 >= 3]
    q.runs("H", inner)
    # 左下と右下へ連続した深色を残し、頭を平面にしない。
    if style == 2:
        q.runs("h", [(8, 4, 6), (9, 4, 6), (10, 4, 6),
                      (8, 17, 19), (9, 17, 19), (10, 17, 19)])
        y0 = 8
    else:
        q.runs("h", [(6, 2, 5), (7, 2, 5), (8, 2, 5), (9, 2, 5),
                      (10, 3, 6), (6, 18, 21), (7, 18, 21), (8, 18, 21),
                      (9, 18, 21), (10, 17, 20), (11, 4, 6), (11, 17, 19)])
        y0 = 7
    shines = [
        [(2, 6, 8), (3, 5, 6)], [(2, 5, 9), (3, 4, 6)], [(5, 6, 8)],
        [(3, 6, 9), (4, 5, 6)], [(3, 5, 8), (4, 4, 6)],
    ][style]
    q.runs("l", shines)
    ribbon(q, style)
    face(q, style, y0)
    return 14 if style != 2 else 15


def outfit(q: Px, style: int, top: int) -> None:
    # 案ごとに頭身と袖幅を変えるが、紺外衣・生成り襟・赤袴の順序は固定。
    configs = [
        ([(top, 9, 14), (top + 1, 7, 16), (top + 2, 5, 18),
          (top + 3, 3, 20), (top + 4, 2, 21), (top + 5, 1, 22),
          (top + 6, 1, 22), (top + 7, 2, 21), (top + 8, 3, 20),
          (top + 9, 4, 19), (top + 10, 5, 18)], 8, 15),
        ([(top, 9, 14), (top + 1, 7, 16), (top + 2, 5, 18),
          (top + 3, 3, 20), (top + 4, 2, 21), (top + 5, 2, 21),
          (top + 6, 2, 21), (top + 7, 3, 20), (top + 8, 4, 19),
          (top + 9, 5, 18)], 8, 15),
        ([(top, 10, 13), (top + 1, 8, 15), (top + 2, 6, 17),
          (top + 3, 5, 18), (top + 4, 5, 18), (top + 5, 5, 18),
          (top + 6, 5, 18), (top + 7, 6, 17), (top + 8, 6, 17),
          (top + 9, 7, 16), (top + 10, 7, 16)], 8, 15),
        ([(top, 9, 14), (top + 1, 7, 16), (top + 2, 5, 18),
          (top + 3, 4, 19), (top + 4, 3, 20), (top + 5, 3, 20),
          (top + 6, 3, 20), (top + 7, 4, 19), (top + 8, 4, 19),
          (top + 9, 5, 18), (top + 10, 6, 17)], 8, 15),
        ([(top, 9, 14), (top + 1, 7, 16), (top + 2, 5, 18),
          (top + 3, 3, 20), (top + 4, 2, 21), (top + 5, 2, 21),
          (top + 6, 2, 20), (top + 7, 3, 20), (top + 8, 4, 19),
          (top + 9, 5, 18), (top + 10, 6, 17)], 8, 15),
    ][style]
    outer, cx0, cx1 = configs
    q.runs("i", outer)

    # 紺の羽織は左右を分離し、中央の襟・袴を潰さない。
    for y, x0, x1 in outer[1:-1]:
        left_end = min(cx0, x1 - 1)
        right_start = max(cx1, x0 + 1)
        if x0 + 1 <= left_end:
            q.run(y, x0 + 1, left_end, "n")
        if right_start <= x1 - 1:
            q.run(y, right_start, x1 - 1, "n")
    q.runs("N", [(top + 3, outer[3][1] + 1, outer[3][1] + 2),
                  (top + 4, outer[4][1] + 1, outer[4][1] + 2),
                  (top + 5, outer[5][1] + 1, outer[5][1] + 2)])
    q.runs("L", [(top + 2, outer[2][2] - 1, outer[2][2] - 1),
                  (top + 3, outer[3][2] - 1, outer[3][2] - 1)])

    # 襟はV字、袴は中央の赤い面と左右の深い折り目で構成。
    q.runs("c", [(top, 10, 13), (top + 1, 9, 14), (top + 2, 9, 14),
                  (top + 3, 10, 13)])
    q.dot(9, top + 1, "C"); q.dot(14, top + 1, "C")
    red_start = top + 4
    q.runs("i", [(red_start, 8, 15), (red_start + 1, 7, 16),
                  (red_start + 2, 7, 16), (red_start + 3, 7, 16),
                  (red_start + 4, 7, 16), (red_start + 5, 7, 16),
                  (red_start + 6, 8, 15)])
    q.runs("r", [(red_start, 9, 14), (red_start + 1, 8, 15),
                  (red_start + 2, 8, 15), (red_start + 3, 8, 15),
                  (red_start + 4, 8, 15), (red_start + 5, 8, 15)])
    q.runs("R", [(red_start + 1, 10, 10), (red_start + 2, 10, 10),
                  (red_start + 3, 10, 10), (red_start + 1, 13, 13),
                  (red_start + 2, 13, 13), (red_start + 3, 13, 13)])
    q.runs("q", [(red_start, 10, 13), (red_start + 1, 11, 12)])
    q.dot(11, red_start + 2, "R"); q.dot(12, red_start + 2, "R")

    # 袖の先に肌2pxを置き、黒縁を外側へ残す。
    hand_y = top + 6
    left_x = outer[6][1] + 1
    right_x = outer[6][2] - 1
    q.dot(left_x, hand_y, "s"); q.dot(left_x, hand_y + 1, "S")
    q.dot(right_x, hand_y, "s"); q.dot(right_x, hand_y + 1, "S")


def legs(q: Px, style: int) -> None:
    if style == 2:
        left, right = (8, 10), (13, 15)
    elif style == 4:
        left, right = (7, 9), (14, 16)
    else:
        left, right = (8, 10), (13, 15)
    for x0, x1 in (left, right):
        q.runs("i", [(25, x0, x1), (26, x0, x1), (27, x0, x1), (28, x0, x1)])
        q.dot(x0 + 1, 25, "s")
        q.dot(x0 + 1, 26, "s")
        q.dot(x0 + 1, 27, "w")
        q.dot(x0 + 1, 28, "w")
        q.runs("i", [(29, x0 - 1, x1 + 1), (30, x0 - 1, x1 + 1),
                      (31, x0, x1 + 1)])
        q.run(29, x0, x1, "R")
        q.run(30, x0, x1, "b")


def build(style: int) -> list[str]:
    q = Px()
    top = hair(q, style)
    outfit(q, style, top)
    legs(q, style)
    return q.rows()


NAMES = ["faithfulNearest", "faceFirst", "rm2000", "costumeShading", "asymmetric"]
NOTES = [
    "A: nearestの大きな頭と袖を整理し、原画の比率を最も忠実に残す。",
    "B: 顔窓と瞳を最大化し、身体を短くした可愛さ優先案。",
    "C: 頭を小さくし、縦長の胴・短い袖へ寄せたツクール2000案。",
    "D: 羽織の明暗と袴の折り目を強調した衣装優先案。",
    "E: 前髪で片目を少し隠し、袖と足幅をずらした非対称手打ち案。",
]


def render(rows: list[str]) -> Image.Image:
    image = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, glyph in enumerate(row):
            if glyph in COLORS:
                image.putpixel((x, y), COLORS[glyph])
    return image


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    frames = {name: build(n) for n, name in enumerate(NAMES)}
    images = [(name, render(frames[name])) for name in NAMES]
    for n, (name, image) in enumerate(images):
        image.save(OUT / f"{chr(65 + n)}-{name}.png")

    palette_names = {
        "i": "ink", "h": "hairDeep", "H": "hair", "l": "hairLight",
        "s": "skin", "S": "skinShade", "c": "cream", "C": "creamShade",
        "n": "navy", "N": "navyDeep", "L": "navyLight", "r": "red",
        "R": "redDeep", "q": "redLight", "w": "sock", "b": "shoe",
    }
    doc = {
        "version": 1,
        "note": "巫女風原画とnearest圧縮像を見本に、縮小せず24×32へ直接描き直した5案。黒外周・専用16色・両目・両手・左右の足を固定条件とした。",
        "entityId": "kaidan.shrineGirl.handdrawn.v1",
        "palette": {palette_names[g]: {"rgb": [round(v / 255, 8) for v in COLORS[g][:3]]}
                    for g in palette_names},
        "legend": palette_names,
        "sprites": {name: {"note": NOTES[n], "anchor": {"x": 0, "y": 0},
                             "frames": {"front": frames[name]}}
                    for n, name in enumerate(NAMES)},
    }
    (OUT / "shrine-girl-handdrawn-five.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n")
    raw = Image.new("RGBA", (W * 5, H), (0, 0, 0, 0))
    for n, (_, image) in enumerate(images):
        raw.alpha_composite(image, (n * W, 0))
    raw.save(OUT / "shrine-girl-handdrawn-five.png")

    scale, card_w, top = 12, 308, 34
    preview = Image.new("RGBA", (card_w * 5, top + H * scale + 12), (102, 125, 127, 255))
    draw = ImageDraw.Draw(preview)
    labels = ["A FAITHFUL", "B FACE FIRST", "C RM2000", "D COSTUME", "E ASYMMETRIC"]
    for n, (_, image) in enumerate(images):
        preview.alpha_composite(image.resize((W * scale, H * scale), Image.Resampling.NEAREST),
                                (n * card_w + 10, top))
        draw.text((n * card_w + 10, 10), labels[n], fill=(255, 248, 235, 255))
    preview.save(DEBUG / "shrine-girl-handdrawn-five-v1.png")
    print(OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
