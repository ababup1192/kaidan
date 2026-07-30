#!/usr/bin/env python3
"""24×32の実寸で主人公を整理し、歩行と目覚めの候補を作る。

高解像度画像を縮小しない。採用中の24×32画素を元絵と照合済みの母体とし、
孤立した陰影を消して色面へまとめる。歩行は立ち絵を1px下げたものへ、
手足がある範囲だけを移す。
"""

from __future__ import annotations

import json
import subprocess
import tempfile
from collections import deque
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets" / "chars.sprite.json"
PALETTE = ROOT / "assets" / "kaidan.palette.json"
OUTPUT = ROOT / "atelier" / "girl-native-pixel-v1.sprite.json"
DEBUG = ROOT / "debug" / "atelier"
W, H, Z = 24, 32, 8
BG = (14, 12, 18)


def components(grid: list[list[str]], glyph: str) -> list[list[tuple[int, int]]]:
    unseen = {(x, y) for y in range(H) for x in range(W) if grid[y][x] == glyph}
    found: list[list[tuple[int, int]]] = []
    while unseen:
        start = unseen.pop()
        queue = deque([start])
        part = [start]
        while queue:
            x, y = queue.popleft()
            for point in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if point in unseen:
                    unseen.remove(point)
                    queue.append(point)
                    part.append(point)
        found.append(part)
    return found


def clean(frame: list[str]) -> list[str]:
    """孤立した陰影だけを基準色へ戻す。輪郭とシルエットは変えない。"""
    grid = [list(row) for row in frame]
    # 4段目の髪つやは24×32ではノイズになりやすいので、明色へ統合する。
    for y in range(H):
        for x in range(W):
            if grid[y][x] == "*":
                grid[y][x] = "H"
    for glyph, base, minimum in (("H", "h", 2), ("S", "s", 2), ("D", "d", 2), ("_", "b", 2)):
        for part in components(grid, glyph):
            if len(part) < minimum:
                for x, y in part:
                    grid[y][x] = base
    return ["".join(row) for row in grid]


def shift_down(frame: list[str]) -> list[str]:
    return ["." * W, *frame[:-1]]


def clean_legs(frame: list[str]) -> list[str]:
    """立ち姿の足元から、縮小時に混入した髪色を除く。"""
    grid = [list(row) for row in frame]
    for y in range(26, 29):
        for x in range(W):
            if grid[y][x] in ("h", "H"):
                grid[y][x] = "s"
            elif grid[y][x] == "+":
                grid[y][x] = "e"
    for y in range(29, H):
        for x in range(W):
            if grid[y][x] in ("h", "H"):
                grid[y][x] = "b"
            elif grid[y][x] == "+":
                grid[y][x] = "_"
    return ["".join(row) for row in grid]


def paint_cluster(grid: list[list[str]], points: set[tuple[int, int]], glyph: str) -> None:
    """小さな色面を置き、その透明側だけへ1pxの輪郭を付ける。"""
    for x, y in points:
        if 0 <= x < W and 0 <= y < H:
            grid[y][x] = glyph
    border: set[tuple[int, int]] = set()
    for x, y in points:
        border.update(((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)))
    for x, y in border - points:
        if 0 <= x < W and 0 <= y < H and grid[y][x] == ".":
            grid[y][x] = "e"


def side_legs(frame: list[str], beat: str, mirror: bool) -> list[str]:
    """横向き専用の脚。中央は交差、0/2で前後の接地点を交換する。"""
    grid = [list(row) for row in frame]
    for y in range(27, H):
        grid[y] = ["."] * W

    if beat == "0":
        rear_leg = {(13, 27), (13, 28), (14, 28)}
        rear_shoe = {(13, 29), (14, 29), (15, 29), (14, 30), (15, 30)}
        front_leg = {(9, 27), (10, 27), (9, 28), (10, 28)}
        front_shoe = {(6, 29), (7, 29), (8, 29), (9, 29), (10, 29),
                      (6, 30), (7, 30), (8, 30), (9, 30), (10, 30)}
    elif beat == "2":
        rear_leg = {(9, 27), (10, 27), (9, 28)}
        rear_shoe = {(6, 29), (7, 29), (8, 29), (9, 29),
                     (6, 30), (7, 30), (8, 30), (9, 30)}
        front_leg = {(13, 27), (14, 27), (13, 28), (14, 28)}
        front_shoe = {(13, 29), (14, 29), (15, 29), (16, 29), (17, 29),
                      (13, 30), (14, 30), (15, 30), (16, 30), (17, 30)}
    else:
        # 通過姿勢。一方の脚を手前に重ね、靴の接地点も中央で交差させる。
        rear_leg = {(12, 27), (13, 27), (12, 28), (13, 28), (13, 29)}
        rear_shoe = {(12, 29), (13, 29), (14, 29), (13, 30), (14, 30)}
        front_leg = {(10, 27), (11, 27), (10, 28), (11, 28), (10, 29)}
        front_shoe = {(8, 29), (9, 29), (10, 29), (11, 29), (12, 29),
                      (8, 30), (9, 30), (10, 30), (11, 30), (12, 30)}

    if mirror:
        flip = lambda points: {(W - 1 - x, y) for x, y in points}
        rear_leg, rear_shoe = flip(rear_leg), flip(rear_shoe)
        front_leg, front_shoe = flip(front_leg), flip(front_shoe)
    paint_cluster(grid, rear_leg, "d")
    paint_cluster(grid, rear_shoe, "_")
    paint_cluster(grid, front_leg, "W")
    paint_cluster(grid, front_shoe, "b")
    return ["".join(row) for row in grid]


def missing_outline(frame: list[str]) -> list[str]:
    """輪郭が無い外縁だけを補う。既存の輪郭の外へ二重線は作らない。"""
    grid = [list(row) for row in frame]
    original = [row[:] for row in grid]
    for y in range(H):
        for x in range(W):
            if original[y][x] != ".":
                continue
            neighbors = ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))
            if any(0 <= nx < W and 0 <= ny < H and original[ny][nx] not in (".", "e")
                   for nx, ny in neighbors):
                grid[y][x] = "e"
    return ["".join(row) for row in grid]


def walking(master: list[str], posed: list[str]) -> list[str]:
    """全身を1px下げ、動く部分だけを既存ポーズの色面から移す。

    y=0..18 は母体と完全一致。y=19..25 は腕・裾、y=26..31 は脚なので、
    差分は首より下だけに閉じる。clean後の色面しか使わないためモザイク化しない。
    """
    base = shift_down(master)
    moved = shift_down(clean(posed))
    # 腕と裾は差が大きく見えないよう、外側だけを歩行ポーズから採る。
    rows = [list(row) for row in base]
    for y in range(19, 26):
        for x in range(W):
            if x <= 7 or x >= 16:
                rows[y][x] = moved[y][x]
    # 脚と靴は左右の踏み出しが必要なので、下部だけを採る。
    for y in range(26, H):
        rows[y] = list(moved[y])
    return clean_legs(["".join(row) for row in rows])


def colors(doc: dict) -> dict[str, tuple[int, int, int]]:
    palette = json.loads(PALETTE.read_text())
    out = {".": BG}
    for glyph, meaning in doc["legend"].items():
        if meaning in palette:
            out[glyph] = tuple(round(channel * 255) for channel in palette[meaning]["rgb"])
    return out


def ppm(path: Path, frames: dict[str, list[str]], palette: dict[str, tuple[int, int, int]],
        names: tuple[str, ...]) -> None:
    width, height = W * Z * len(names), H * Z
    data = bytearray(width * height * 3)
    for column, name in enumerate(names):
        for y, row in enumerate(frames[name]):
            for x, glyph in enumerate(row):
                color = palette.get(glyph, (255, 0, 255))
                for sy in range(Z):
                    start = ((y * Z + sy) * width + column * W * Z + x * Z) * 3
                    data[start:start + Z * 3] = bytes(color) * Z
    path.write_bytes(f"P6\n{width} {height}\n255\n".encode() + data)


def gif(doc: dict, filename: str, sequence: tuple[tuple[str, ...], ...]) -> None:
    DEBUG.mkdir(parents=True, exist_ok=True)
    palette = colors(doc)
    frames = doc["sprites"]["girl"]["frames"]
    with tempfile.TemporaryDirectory(prefix="girl-native-") as directory:
        temp = Path(directory)
        for index, names in enumerate(sequence):
            ppm(temp / f"{index:02d}.ppm", frames, palette, names)
        subprocess.run([
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
            "-framerate", "6", "-i", str(temp / "%02d.ppm"),
            "-filter_complex",
            "split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse=dither=none",
            "-loop", "0", str(DEBUG / filename),
        ], check=True)


def main() -> None:
    doc = json.loads(SOURCE.read_text())
    girl = doc["sprites"]["girl"]
    frames = girl["frames"]

    # 立ち絵を4方向の母体として固定する。
    for direction in ("down", "left", "right", "up"):
        for suffix in ("", "t"):
            master_key = f"{direction}1{suffix}"
            master = clean_legs(clean(frames[master_key]))
            if direction in ("left", "right"):
                master = side_legs(master, "1", direction == "right")
            master = missing_outline(master)
            frames[master_key] = master
            for beat in ("0", "2"):
                key = f"{direction}{beat}{suffix}"
                frames[key] = walking(master, frames[key])
                if direction in ("left", "right"):
                    frames[key] = side_legs(frames[key], beat, direction == "right")
                frames[key] = missing_outline(frames[key])

    # 倒れ・座り込みも同じ色面規則へ揃える。姿勢の輪郭は元絵のまま。
    for key in ("lying", "wake0", "wake1", "wake2"):
        frames[key] = missing_outline(clean(frames[key]))

    doc["note"] = (
        "主人公を24×32実寸で再整理した採用前候補。高解像度から縮小せず、"
        "髪・肌・服・靴を連続した色面へまとめた。歩行は立ち絵を1px下げ、"
        "腕・裾・脚の範囲だけを動かす。透明側に1pxの暗い輪郭を持ち、"
        "横向きは中央で脚を交差させて0/2で前後を交換する。"
    )
    girl["note"] = (
        "0=左足、1=立ち、2=右足、末尾tは懐中電灯所持。再生順は1→0→1→2。"
        "立ち絵を母体とし、歩行差分をy=19以降へ限定。孤立した陰影と髪つやを統合し、"
        "手足を小さな連続色面として読む設計。外周は1pxのink、横向きの中央コマは"
        "脚が重なる通過姿勢。lyingは倒れ、wake0..2は座り込み首振り。"
    )
    OUTPUT.write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")

    beats = ("1", "1", "0", "0", "1", "1", "2", "2")
    gif(doc, "girl-native-pixel-walk.gif", tuple(
        tuple(f"{direction}{beat}" for direction in ("down", "left", "right", "up"))
        for beat in beats
    ))
    gif(doc, "girl-native-pixel-wake.gif", tuple(
        (name,) for name in ("lying", "lying", "wake0", "wake0", "wake1", "wake2", "wake1", "wake0")
    ))
    print(OUTPUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
