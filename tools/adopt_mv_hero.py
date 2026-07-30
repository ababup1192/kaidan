#!/usr/bin/env python3
"""現在の主人公をMV互換48x48へ拡張し、新しい正面マスターを組み込む。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier" / "archive" / "kaidan.v2.sprite.json"
MASTER = ROOT / "atelier" / "hero-compression-safe" / "mv-front.sprite.json"
OUTPUT = ROOT / "atelier" / "kaidan-mv-test.sprite.json"
PREVIEW = ROOT / "debug" / "atelier" / "kaidan-mv-girl-contact.png"
FRAME_W = FRAME_H = 48


def remap_master(rows: list[str]) -> list[str]:
    # ImageGen確認用色票 → ゲームの既存意味色票。新しい意味色キーは増やさない。
    mapping = {
        "0": "e", "1": "+", "2": "h", "3": "*",
        "4": "s", "5": "S", "6": "k", "7": "e", "8": "E",
        "9": "W", "A": "D", "B": "D", "C": "b", "D": "r", "E": "_",
        ".": ".",
    }
    return ["".join(mapping[c] for c in row) for row in rows]


def scale_old(rows: list[str]) -> list[str]:
    """24x32の既存演技を36x48へnearest拡張し、48x48セルの下端中央へ置く。"""
    chars = sorted(set("".join(rows)))
    to_index = {c: i for i, c in enumerate(chars)}
    from_index = {i: c for c, i in to_index.items()}
    src = np.array([[to_index[c] for c in row] for row in rows], dtype=np.uint8)
    image = Image.fromarray(src, "L").resize((36, 48), Image.Resampling.NEAREST)
    scaled = np.asarray(image, dtype=np.uint8)
    canvas = np.full((48, 48), to_index.get(".", 0), dtype=np.uint8)
    canvas[:, 6:42] = scaled
    return ["".join(from_index[int(v)] for v in row) for row in canvas]


def move_region(grid: list[list[str]], box: tuple[int, int, int, int], dx: int, dy: int) -> None:
    x0, y0, x1, y1 = box
    pixels: list[tuple[int, int, str]] = []
    for y in range(y0, y1):
        for x in range(x0, x1):
            if grid[y][x] != ".":
                pixels.append((x, y, grid[y][x]))
                grid[y][x] = "."
    for x, y, char in pixels:
        nx, ny = x + dx, y + dy
        if 0 <= nx < FRAME_W and 0 <= ny < FRAME_H and grid[ny][nx] == ".":
            grid[ny][nx] = char


def walk_pose(base: list[str], phase: int) -> list[str]:
    if phase == 1:
        return base
    grid = [list(row) for row in base]
    direction = -1 if phase == 0 else 1
    # 腕は胴から離す方向、脚は逆方向へ送る。頭と胴は固定してガクつかせない。
    move_region(grid, (8, 23, 16, 35), direction, -direction)
    move_region(grid, (31, 23, 40, 35), -direction, direction)
    move_region(grid, (10, 35, 24, 48), direction, 0)
    move_region(grid, (24, 35, 38, 48), -direction, 0)
    return ["".join(row) for row in grid]


def preview(doc: dict) -> None:
    palette_doc = json.loads((ROOT / "assets" / "kaidan.palette.json").read_text())
    colors = {name: tuple(round(v * 255) for v in value["rgb"]) + (255,)
              for name, value in palette_doc.items() if isinstance(value, dict) and "rgb" in value}
    legend = doc["legend"]
    frames = doc["sprites"]["girl"]["frames"]
    names = list(frames)
    scale, cols, top = 6, 7, 22
    card_w, card_h = FRAME_W * scale + 12, FRAME_H * scale + top + 8
    sheet = Image.new("RGBA", (card_w * cols, card_h * 4), (95, 119, 120, 255))
    draw = ImageDraw.Draw(sheet)
    for n, name in enumerate(names):
        sprite = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
        pixels = sprite.load()
        for y, row in enumerate(frames[name]):
            for x, char in enumerate(row):
                if char in legend and legend[char] in colors:
                    pixels[x, y] = colors[legend[char]]
        col, line = n % cols, n // cols
        x0, y0 = col * card_w + 6, line * card_h
        draw.text((x0, y0 + 4), name, fill=(255, 248, 225, 255))
        sheet.alpha_composite(sprite.resize((FRAME_W * scale, FRAME_H * scale),
                                             Image.Resampling.NEAREST), (x0, y0 + top))
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(PREVIEW)


def main() -> None:
    doc = json.loads(SOURCE.read_text())
    master_doc = json.loads(MASTER.read_text())
    master_rows = next(iter(master_doc["sprites"].values()))["frames"]["front"]
    front = remap_master(master_rows)
    old_frames = doc["sprites"]["girl"]["frames"]
    converted = {name: scale_old(rows) for name, rows in old_frames.items()}
    for phase in (0, 1, 2):
        converted[f"down{phase}"] = walk_pose(front, phase)
    doc["sprites"]["girl"]["frames"] = converted
    doc["sprites"]["girl"]["note"] = (
        "MV互換48×48セルの確認用主人公。正面3コマは圧縮耐性マスターから構成し、"
        "横・後ろ・懐中電灯・倒れ・座り込みは従来の演技を48×48へnearest拡張した暫定版。"
    )
    doc["note"] = (
        "主人公だけRPGツクールMV標準の1コマ48×48へ試験差し替え。"
        "その他の小物・地形スプライトは従来寸法のまま。"
    )
    OUTPUT.write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")
    preview(doc)
    print(OUTPUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
