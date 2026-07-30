#!/usr/bin/env python3
"""高解像度原画を縮小せず、特徴と色だけを手本に24×32正面案を5つ直打ちする。"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "atelier" / "hero-24x32-five"
DEBUG_DIR = ROOT / "debug" / "atelier"
W, H = 24, 32

# ImageGen原画の見た目から拾った固定色。案ごとに色を変えない。
COLORS = {
    "i": (30, 14, 17, 255),       # 黒に近い温かい外周線
    "h": (91, 40, 24, 255),       # 髪の影
    "H": (153, 82, 51, 255),      # 栗色
    "*": (235, 151, 76, 255),     # 金色の髪つや
    "s": (254, 221, 195, 255),    # 肌
    "S": (238, 159, 109, 255),    # 肌の影
    "k": (247, 139, 137, 255),    # 頬
    "e": (58, 22, 15, 255),       # 瞳
    "E": (249, 232, 178, 255),    # 瞳の光
    "w": (254, 254, 254, 255),    # 白い服・リボン
    "W": (216, 222, 228, 255),    # 白の影
    "a": (157, 174, 201, 255),    # 青灰色の縦飾り
    "r": (222, 18, 25, 255),      # 赤い靴
    "R": (255, 55, 66, 255),      # 靴の光
    "d": (121, 10, 14, 255),      # 靴の影
}


def canvas() -> list[list[str]]:
    return [["." for _ in range(W)] for _ in range(H)]


def run(px: list[list[str]], y: int, x0: int, x1: int, glyph: str) -> None:
    if 0 <= y < H:
        for x in range(max(0, x0), min(W - 1, x1) + 1):
            px[y][x] = glyph


def runs(px: list[list[str]], glyph: str, spans: list[tuple[int, int, int]]) -> None:
    for y, x0, x1 in spans:
        run(px, y, x0, x1, glyph)


def build(index: int) -> list[str]:
    px = canvas()

    # 1. 髪はまず黒い外形を一塊で置く。ここが全案で最優先の輪郭。
    outer = [
        [(2, 8, 15), (3, 6, 17), (4, 5, 19), (5, 4, 20), (6, 3, 21),
         (7, 3, 21), (8, 2, 21), (9, 2, 21), (10, 2, 21), (11, 2, 21),
         (12, 3, 20), (13, 3, 20), (14, 4, 19), (15, 5, 18)],
        [(3, 8, 15), (4, 6, 17), (5, 4, 19), (6, 3, 20), (7, 3, 20),
         (8, 3, 20), (9, 3, 20), (10, 3, 20), (11, 3, 20), (12, 3, 20),
         (13, 4, 19), (14, 4, 19), (15, 5, 18)],
        [(2, 7, 16), (3, 5, 18), (4, 4, 19), (5, 3, 20), (6, 3, 21),
         (7, 2, 21), (8, 2, 21), (9, 2, 21), (10, 2, 21), (11, 2, 21),
         (12, 2, 21), (13, 3, 20), (14, 3, 20), (15, 4, 19), (16, 5, 18)],
        [(2, 8, 15), (3, 6, 18), (4, 4, 19), (5, 3, 20), (6, 3, 20),
         (7, 2, 21), (8, 2, 21), (9, 2, 21), (10, 2, 21), (11, 2, 21),
         (12, 3, 20), (13, 3, 20), (14, 4, 19), (15, 5, 18)],
        [(3, 7, 16), (4, 5, 18), (5, 4, 19), (6, 3, 20), (7, 3, 20),
         (8, 3, 20), (9, 3, 20), (10, 3, 20), (11, 3, 20), (12, 3, 20),
         (13, 4, 19), (14, 5, 18), (15, 6, 17)],
    ][index]
    runs(px, "i", outer)

    # 2. 黒塊の内側だけ栗色で削り出し、影を左右下へ残す。
    inner = [
        (3, 8, 15), (4, 6, 18), (5, 5, 19), (6, 4, 20), (7, 4, 20),
        (8, 3, 20), (9, 3, 20), (10, 3, 20), (11, 3, 20), (12, 4, 19),
        (13, 4, 19), (14, 5, 18),
    ]
    if index == 1:
        inner = [(y + 1, x0, x1 - 1) for y, x0, x1 in inner if y + 1 <= 14]
    elif index == 2:
        inner += [(15, 4, 19)]
    elif index == 4:
        inner = [(y + 1, x0 + 1, x1 - 1) for y, x0, x1 in inner if y + 1 <= 14]
    runs(px, "H", inner)
    runs(px, "h", [(8, 3, 4), (9, 3, 5), (10, 3, 5), (11, 3, 5),
                    (12, 4, 5), (8, 19, 20), (9, 18, 20), (10, 18, 20),
                    (11, 18, 20), (12, 18, 19), (13, 5, 6), (13, 17, 18)])

    # 3. 顔は髪の内側を肌色で削る。顔形を塗り足すのでなく、髪塊から抜く。
    face = [(8, 8, 15), (9, 7, 16), (10, 6, 17), (11, 6, 17),
            (12, 6, 17), (13, 7, 16), (14, 8, 15)]
    if index == 1:
        face = [(9, 8, 15), (10, 7, 16), (11, 7, 16), (12, 7, 16),
                (13, 8, 15), (14, 9, 14)]
    elif index == 2:
        face = [(8, 8, 15), (9, 7, 16), (10, 6, 17), (11, 6, 17),
                (12, 6, 17), (13, 6, 17), (14, 7, 16), (15, 9, 14)]
    elif index == 4:
        face = [(9, 8, 15), (10, 7, 16), (11, 7, 16), (12, 7, 16),
                (13, 8, 15), (14, 9, 14)]
    runs(px, "s", face)

    # 前髪を大きな房だけ戻す。5案の差は主にこの削り方。
    bangs = [
        [(8, 6, 8), (8, 13, 17), (9, 7, 8), (9, 14, 16), (10, 7, 7)],
        [(9, 7, 9), (9, 14, 17), (10, 8, 9), (10, 15, 16)],
        [(8, 6, 9), (8, 14, 17), (9, 7, 9), (9, 15, 17), (10, 8, 8)],
        [(8, 6, 8), (8, 12, 17), (9, 7, 8), (9, 13, 16), (10, 13, 14)],
        [(9, 7, 9), (9, 14, 17), (10, 8, 8), (10, 15, 16)],
    ][index]
    runs(px, "H", bangs)

    # 金色のハイライトは孤立点にせず、必ず2〜4pxの一つの塊。
    highlights = [
        [(5, 6, 8), (6, 5, 6)], [(6, 6, 8)], [(5, 5, 7), (6, 5, 5)],
        [(5, 6, 9), (6, 5, 6)], [(6, 6, 8)],
    ][index]
    runs(px, "*", highlights)

    # 白いリボン。黒縁を先に置いて中を白で削る。
    ribbon_outer = [
        [(4, 17, 20), (5, 16, 21), (6, 17, 21), (7, 16, 20)],
        [(5, 17, 20), (6, 16, 21), (7, 17, 20)],
        [(4, 17, 21), (5, 16, 21), (6, 17, 21), (7, 17, 20)],
        [(4, 16, 20), (5, 16, 21), (6, 17, 21), (7, 17, 20)],
        [(5, 17, 20), (6, 16, 21), (7, 17, 20)],
    ][index]
    runs(px, "i", ribbon_outer)
    ribbon_white = [
        [(4, 18, 19), (5, 17, 18), (5, 20, 20), (6, 18, 20), (7, 17, 18)],
        [(5, 18, 19), (6, 17, 18), (6, 20, 20), (7, 18, 19)],
        [(4, 18, 20), (5, 17, 18), (5, 20, 20), (6, 18, 20), (7, 18, 19)],
        [(4, 17, 19), (5, 17, 18), (5, 20, 20), (6, 18, 20), (7, 18, 19)],
        [(5, 18, 19), (6, 17, 18), (6, 20, 20), (7, 18, 19)],
    ][index]
    runs(px, "w", ribbon_white)
    if index in (0, 2, 3):
        run(px, 6, 19, 19, "W")

    # 目・頬・口。原画らしい大きな瞳を2×2の連続面へ圧縮する。
    eye_y = 11 if index != 1 else 12
    for x in (8, 14):
        run(px, eye_y, x, x + 1, "e")
        run(px, eye_y + 1, x, x + 1, "e")
    if index in (0, 2, 3):
        run(px, eye_y, 8, 8, "E")
        run(px, eye_y, 14, 14, "E")
    run(px, eye_y + 2, 7, 7, "k")
    run(px, eye_y + 2, 16, 16, "k")
    run(px, eye_y + 2, 11, 11, "S")

    # 4. 服も黒い一塊を置き、白い面を内側へ戻す。裾形だけ案ごとに変える。
    body_top = 15 if index != 2 else 16
    # 胴、袖、腕を別の黒塊として置く。間の透明1pxが「腕」を読ませる。
    runs(px, "i", [
        (body_top, 9, 14), (body_top + 1, 8, 15), (body_top + 2, 8, 15),
        (body_top + 3, 7, 16), (body_top + 4, 7, 16), (body_top + 5, 6, 17),
        (body_top + 6, 6, 17), (body_top + 7, 5, 18), (body_top + 8, 5, 18),
        (body_top + 9, 6, 17), (body_top + 10, 7, 16),
    ])
    runs(px, "i", [
        (body_top + 2, 6, 7), (body_top + 3, 5, 7), (body_top + 4, 5, 6),
        (body_top + 5, 5, 6), (body_top + 6, 4, 5),
        (body_top + 2, 16, 17), (body_top + 3, 16, 18), (body_top + 4, 17, 18),
        (body_top + 5, 17, 18), (body_top + 6, 18, 19),
    ])
    # 白い胴は上を細く、裾へ向けて段階的に広げる。
    runs(px, "w", [
        (body_top, 10, 13), (body_top + 1, 9, 14), (body_top + 2, 9, 14),
        (body_top + 3, 8, 15), (body_top + 4, 8, 15), (body_top + 5, 7, 16),
        (body_top + 6, 7, 16), (body_top + 7, 6, 17), (body_top + 8, 6, 17),
        (body_top + 9, 7, 16),
    ])
    runs(px, "w", [
        (body_top + 2, 6, 6), (body_top + 3, 6, 6), (body_top + 4, 5, 5),
        (body_top + 5, 5, 5), (body_top + 2, 17, 17), (body_top + 3, 17, 17),
        (body_top + 4, 18, 18), (body_top + 5, 18, 18),
    ])
    # 袖下と左裾に白の影を一続きで置く。
    runs(px, "W", [(body_top + 3, 5, 5), (body_top + 4, 5, 5),
                    (body_top + 5, 7, 7), (body_top + 6, 7, 8),
                    (body_top + 7, 6, 7), (body_top + 8, 6, 8),
                    (body_top + 9, 7, 8)])
    # 青灰色の縦飾りは1px幅を守る。
    runs(px, "a", [(body_top + 1, 9, 9), (body_top + 2, 9, 9),
                    (body_top + 3, 9, 9), (body_top + 1, 14, 14),
                    (body_top + 2, 14, 14), (body_top + 3, 14, 14)])

    # 手は輪郭に接した2pxの塊。指は描かない。
    hand_y = body_top + 6
    run(px, hand_y, 4, 4, "i")
    run(px, hand_y + 1, 4, 5, "s")
    run(px, hand_y + 2, 5, 5, "i")
    run(px, hand_y, 19, 19, "i")
    run(px, hand_y + 1, 18, 19, "s")
    run(px, hand_y + 2, 18, 18, "i")

    # 5. 脚と靴。赤は靴だけに限定し、黒線で左右を完全に分離する。
    leg_y = 26 if index != 2 else 27
    runs(px, "i", [(leg_y, 8, 10), (leg_y, 13, 15),
                    (leg_y + 1, 8, 10), (leg_y + 1, 13, 15),
                    (leg_y + 2, 8, 10), (leg_y + 2, 13, 15)])
    runs(px, "s", [(leg_y, 9, 9), (leg_y, 14, 14)])
    runs(px, "w", [(leg_y + 1, 9, 9), (leg_y + 1, 14, 14)])
    runs(px, "i", [(29, 7, 11), (29, 12, 16), (30, 7, 11), (30, 12, 16),
                    (31, 8, 11), (31, 12, 15)])
    runs(px, "r", [(29, 8, 10), (29, 13, 15), (30, 8, 10), (30, 13, 15)])
    run(px, 29, 9, 9, "R")
    run(px, 29, 14, 14, "R")
    run(px, 30, 8, 10, "d")
    run(px, 30, 13, 15, "d")

    return ["".join(row) for row in px]


def rgba_image(rows: list[str]) -> Image.Image:
    image = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, glyph in enumerate(row):
            if glyph in COLORS:
                image.putpixel((x, y), COLORS[glyph])
    return image


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    DEBUG_DIR.mkdir(parents=True, exist_ok=True)
    names = ["roundBob", "compact", "longSideLocks", "softBangs", "rm2000Compact"]
    notes = [
        "A: 丸いボブと大きすぎない顔。原画の印象を最も素直に残す案。",
        "B: 頭と顔を1px小さくし、ゲーム画面で輪郭を強く読む案。",
        "C: 横髪を1px長くして、弱々しく柔らかな主人公像を強める案。",
        "D: 非対称の前髪と広い髪つやで、原画のアニメらしさを残す案。",
        "E: 情報をさらに整理したツクール2000寄りのコンパクト案。",
    ]
    frames = {name: build(index) for index, name in enumerate(names)}

    doc = {
        "version": 1,
        "note": "ImageGen原画は配色と特徴の手本にだけ使い、縮小せず24×32へ直接打った正面5案。黒い外周を先に塊で置き、髪・顔・服を透明側から削って整えた。",
        "entityId": "kaidan.hero.front.candidates.v1",
        "palette": {key: {"rgb": [round(v / 255, 8) for v in rgba[:3]]}
                    for key, rgba in {
                        "ink": COLORS["i"], "hairDeep": COLORS["h"], "hair": COLORS["H"],
                        "hairShine": COLORS["*"], "skin": COLORS["s"], "skinShade": COLORS["S"],
                        "blush": COLORS["k"], "eye": COLORS["e"], "eyeLight": COLORS["E"],
                        "white": COLORS["w"], "whiteShade": COLORS["W"], "accent": COLORS["a"],
                        "shoe": COLORS["r"], "shoeLight": COLORS["R"], "shoeShade": COLORS["d"],
                    }.items()},
        "legend": {
            "i": "ink", "h": "hairDeep", "H": "hair", "*": "hairShine",
            "s": "skin", "S": "skinShade", "k": "blush", "e": "eye", "E": "eyeLight",
            "w": "white", "W": "whiteShade", "a": "accent", "r": "shoe",
            "R": "shoeLight", "d": "shoeShade",
        },
        "sprites": {
            name: {"note": notes[index], "anchor": {"x": 0, "y": 0},
                   "frames": {"front": frames[name]}}
            for index, name in enumerate(names)
        },
    }
    (OUT_DIR / "hero-front-five-v1.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n")

    images = [rgba_image(frames[name]) for name in names]
    sheet = Image.new("RGBA", (W * len(images), H), (0, 0, 0, 0))
    for index, image in enumerate(images):
        sheet.alpha_composite(image, (index * W, 0))
        image.save(OUT_DIR / f"{index + 1}-{names[index]}.png")
    sheet.save(OUT_DIR / "hero-front-five-v1.png")
    sheet.resize((W * len(images) * 10, H * 10), Image.Resampling.NEAREST).save(
        DEBUG_DIR / "hero-front-five-v1-10x.png")
    card_w, top, scale = 260, 28, 10
    labeled = Image.new("RGBA", (card_w * len(images), top + H * scale + 12),
                        (102, 125, 127, 255))
    labels = ["A  ROUND BOB", "B  COMPACT", "C  LONG LOCKS",
              "D  SOFT BANGS", "E  RM2000"]
    label_draw = ImageDraw.Draw(labeled)
    for index, image in enumerate(images):
        enlarged = image.resize((W * scale, H * scale), Image.Resampling.NEAREST)
        labeled.alpha_composite(enlarged, (index * card_w + 10, top))
        label_draw.text((index * card_w + 10, 8), labels[index], fill=(246, 241, 229, 255))
    labeled.save(DEBUG_DIR / "hero-front-five-v1-labeled.png")
    print(OUT_DIR.relative_to(ROOT))


if __name__ == "__main__":
    main()
