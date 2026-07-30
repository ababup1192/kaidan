#!/usr/bin/env python3
"""10番正面とImageGenキー絵から24x32全モーションを機械構成する。"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, crop_subject, normalize, nearest_labels


ROOT = Path(__file__).resolve().parents[1]
DIR = ROOT / "atelier" / "hero-rm2000-final10"
MASTER = DIR / "masters"
BASE_DOC = ROOT / "atelier" / "archive" / "kaidan.v2.sprite.json"
FRONT_PNG = ROOT / "atelier" / "hero-rm2000-nearest-ten" / "10-w19-xp4-y0.png"
OUTPUT = DIR / "kaidan-final10.sprite.json"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32
TRANSPARENT = -1

# 固定15色 → 採用中Docの意味色文字。
GAME_GLYPHS = ["e", "+", "h", "*", "s", "S", "k", "e", "E",
               "W", "D", "D", "b", "r", "_"]


def labels_of(image: Image.Image) -> np.ndarray:
    arr = np.asarray(image.convert("RGBA"), dtype=np.uint8)
    labels = nearest_labels(arr[..., :3]).astype(np.int16)
    labels[arr[..., 3] == 0] = TRANSPARENT
    return labels


def filter_pose(path: Path, content_w: int, content_h: int,
                phase_x: float, phase_y: float, at_x: int, at_y: int) -> np.ndarray:
    source = crop_subject(Image.open(path))
    arr = np.asarray(source.convert("RGBA"), dtype=np.uint8)
    sh, sw = arr.shape[:2]
    xs = np.floor((np.arange(content_w) + 0.5 + phase_x) * sw / content_w).astype(int)
    ys = np.floor((np.arange(content_h) + 0.5 + phase_y) * sh / content_h).astype(int)
    sampled = Image.fromarray(arr[np.clip(ys, 0, sh - 1)[:, None],
                                  np.clip(xs, 0, sw - 1)[None, :]], "RGBA")
    quantized = normalize(sampled, clean=False)
    content = labels_of(quantized)
    canvas = np.full((H, W), TRANSPARENT, dtype=np.int16)
    canvas[at_y:at_y + content_h, at_x:at_x + content_w] = content
    return canvas


def move_region(base: np.ndarray, box: tuple[int, int, int, int], dx: int, dy: int) -> np.ndarray:
    out = base.copy()
    x0, y0, x1, y1 = box
    region = out[y0:y1, x0:x1].copy()
    out[y0:y1, x0:x1] = TRANSPARENT
    for yy in range(region.shape[0]):
        for xx in range(region.shape[1]):
            value = int(region[yy, xx])
            if value == TRANSPARENT:
                continue
            x, y = x0 + xx + dx, y0 + yy + dy
            if 0 <= x < W and 0 <= y < H and out[y, x] == TRANSPARENT:
                out[y, x] = value
    return out


def move_selected(base: np.ndarray, box: tuple[int, int, int, int],
                  values: tuple[int, ...], dx: int, dy: int) -> np.ndarray:
    """輪郭と服を固定したまま、手の肌色など指定色だけを動かす。"""
    out = base.copy()
    x0, y0, x1, y1 = box
    pixels: list[tuple[int, int, int]] = []
    for y in range(y0, y1):
        for x in range(x0, x1):
            value = int(out[y, x])
            if value in values:
                pixels.append((x, y, value))
                out[y, x] = TRANSPARENT
    for x, y, value in pixels:
        nx, ny = x + dx, y + dy
        if 0 <= nx < W and 0 <= ny < H and out[ny, nx] == TRANSPARENT:
            out[ny, nx] = value
    return out


def walk(base: np.ndarray, phase: int, side: bool = False) -> np.ndarray:
    out = base.copy()
    if side:
        # 横姿は生成絵の頭・胴・腕を固定し、下腿を二つの塊として再配置する。
        out[25:31, 5:18] = TRANSPARENT
        if phase == 0:
            draw_side_leg(out, 6, 2, False)   # 左へ踏み出す近い脚
            draw_side_leg(out, 12, 0, True)
        elif phase == 2:
            draw_side_leg(out, 11, 0, False)  # 近い脚を後ろへ送る
            draw_side_leg(out, 7, 2, True)
        else:
            draw_side_leg(out, 8, 1, False)
            draw_side_leg(out, 13, 0, True)
        if phase != 1:
            out = move_selected(out, (8, 17, 18, 25), (4, 5), 0,
                                -1 if phase == 0 else 1)
    elif phase != 1:
        # 正面/背面は原画の上半身を一切動かさず、左右の下腿だけを入れ替える。
        out[26:31, 5:19] = TRANSPARENT
        if phase == 0:
            draw_front_leg(out, 6, False)
            draw_front_leg(out, 12, True)
        else:
            draw_front_leg(out, 7, True)
            draw_front_leg(out, 13, False)
        hand = -1 if phase == 0 else 1
        out = move_selected(out, (3, 17, 9, 24), (4, 5), 0, hand)
        out = move_selected(out, (15, 17, 23, 24), (4, 5), 0, -hand)
    return out


def draw_front_leg(out: np.ndarray, x: int, shaded: bool) -> None:
    skin = 5 if shaded else 4
    out[26:28, x:x + 4] = np.array([0, skin, skin, 0])
    out[28, x:x + 4] = np.array([0, 9, 9, 0])
    out[29, x:x + 4] = np.array([0, 13, 12, 0])
    out[30, x:x + 4] = np.array([0, 14, 14, 0])


def draw_side_leg(out: np.ndarray, x: int, toe: int, shaded: bool) -> None:
    skin = 5 if shaded else 4
    out[26:28, x:x + 4] = np.array([0, skin, skin, 0])
    out[28, x:x + 4] = np.array([0, 9, 9, 0])
    out[29, x:x + 4] = np.array([0, 13, 12, 0])
    start = max(0, x - toe)
    out[30, start:x + 4] = 14
    if start + 1 < W:
        out[29, start + 1] = 13


def back_of(front: np.ndarray) -> np.ndarray:
    out = front.copy()
    # 顔の肌・目・頬だけを大きな髪面へ置換。首以下は残す。
    for y in range(7, 16):
        for x in range(4, 21):
            if out[y, x] in (4, 5, 6, 7, 8):
                out[y, x] = 2 if 7 <= x <= 17 else 1
    # 後頭部の大きな影とつやを短い面で示す。
    out[11:14, 7:10] = np.where(out[11:14, 7:10] == TRANSPARENT,
                                TRANSPARENT, 1)
    return out


def shift_head(crouch: np.ndarray, dx: int) -> np.ndarray:
    return move_region(crouch, (2, 7, 22, 20), dx, 0)


def mirror(image: np.ndarray) -> np.ndarray:
    return np.fliplr(image).copy()


def rows(image: np.ndarray) -> list[str]:
    return ["".join("." if int(v) == TRANSPARENT else GAME_GLYPHS[int(v)] for v in row)
            for row in image]


def image_of(image: np.ndarray) -> Image.Image:
    rgba = np.zeros((H, W, 4), dtype=np.uint8)
    mask = image != TRANSPARENT
    rgba[mask, :3] = PAL[image[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def torch_overlay(base_rows: list[str], old_rows: list[str]) -> list[str]:
    grid = [list(row) for row in base_rows]
    for y in range(H):
        for x in range(W):
            if old_rows[y][x] in "tTn":
                grid[y][x] = old_rows[y][x]
    return ["".join(row) for row in grid]


def render_contact(frames: dict[str, np.ndarray]) -> None:
    order = ["down0", "down1", "down2", "left0", "left1", "left2",
             "right0", "right1", "right2", "up0", "up1", "up2",
             "lying", "wake0", "wake1", "wake2"]
    scale, cols, top = 12, 4, 24
    cw, ch = W * scale + 12, H * scale + top + 10
    sheet = Image.new("RGBA", (cw * cols, ch * 4), (103, 131, 132, 255))
    draw = ImageDraw.Draw(sheet)
    for n, name in enumerate(order):
        col, line = n % cols, n // cols
        x, y = col * cw + 6, line * ch
        draw.text((x, y + 5), name, fill=(255, 248, 225, 255))
        sheet.alpha_composite(image_of(frames[name]).resize((W * scale, H * scale),
                                                             Image.Resampling.NEAREST),
                              (x, y + top))
    sheet.save(DEBUG / "hero-rm2000-final10-contact.png")


def save_gif(path: Path, names: list[str], frames: dict[str, np.ndarray],
             durations: list[int]) -> None:
    images = []
    for name in names:
        sprite = image_of(frames[name]).resize((W * 12, H * 12), Image.Resampling.NEAREST)
        bg = Image.new("RGBA", sprite.size, (103, 131, 132, 255))
        bg.alpha_composite(sprite)
        images.append(bg.convert("P", palette=Image.Palette.ADAPTIVE))
    images[0].save(path, save_all=True, append_images=images[1:], duration=durations,
                   loop=0, disposal=2)


def main() -> None:
    DIR.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    front = labels_of(Image.open(FRONT_PNG))
    # 横は細身の15x31、しゃがみは19x24を下寄せ、倒れは23x13を床へ置く。
    side = filter_pose(MASTER / "side-transparent.png", 15, 31, 0.20, 0.00, 4, 0)
    crouch = filter_pose(MASTER / "crouch-transparent.png", 19, 24, 0.20, 0.00, 2, 8)
    lying = filter_pose(MASTER / "lying-transparent.png", 23, 13, 0.00, 0.00, 0, 19)
    back = back_of(front)

    frames: dict[str, np.ndarray] = {}
    for phase in (0, 1, 2):
        frames[f"down{phase}"] = walk(front, phase)
        frames[f"left{phase}"] = walk(side, phase, side=True)
        frames[f"right{phase}"] = mirror(frames[f"left{phase}"])
        frames[f"up{phase}"] = walk(back, phase)
    frames["lying"] = lying
    frames["wake0"] = crouch
    frames["wake1"] = shift_head(crouch, -1)
    frames["wake2"] = shift_head(crouch, 1)

    for name, image in frames.items():
        image_of(image).save(DIR / f"{name}.png")
    render_contact(frames)
    save_gif(DEBUG / "hero-rm2000-final10-walk-front.gif",
             ["down1", "down0", "down1", "down2"], frames, [150] * 4)
    save_gif(DEBUG / "hero-rm2000-final10-walk-side.gif",
             ["left1", "left0", "left1", "left2"], frames, [150] * 4)
    save_gif(DEBUG / "hero-rm2000-final10-wake.gif",
             ["lying", "wake0", "wake1", "wake2", "wake1", "wake2", "wake0"],
             frames, [650, 450, 180, 180, 180, 180, 600])

    doc = json.loads(BASE_DOC.read_text())
    old = doc["sprites"]["girl"]["frames"]
    frame_rows = {name: rows(image) for name, image in frames.items()}
    for direction in ("down", "left", "right", "up"):
        for phase in (0, 1, 2):
            name = f"{direction}{phase}"
            frame_rows[f"{name}t"] = torch_overlay(frame_rows[name], old[f"{name}t"])
    doc["sprites"]["girl"]["frames"] = frame_rows
    doc["sprites"]["girl"]["note"] = (
        "10番nearest正面を採用。横・しゃがみ・倒れはImageGenキー絵を固定15色へnearest縮小。"
        "歩行3コマ・左右反転・背面・首振り・懐中電灯は決定的な画素操作で機械構成。"
    )
    doc["note"] = (
        "主人公はRPGツクール2000規格24×32・3コマ×4方向。"
        "10番正面とImageGenキー絵から全28コマを構成した採用候補。"
    )
    OUTPUT.write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")
    print(OUTPUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
