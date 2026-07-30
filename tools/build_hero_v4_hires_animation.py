#!/usr/bin/env python3
"""ImageGenの同一画風キー絵から48x64の高解像度モーション候補を作る。

24x32へ縮小する前に動きを目視するための中間素材。全原画を同じキャンバス、
同じ24色へ正規化し、歩行と首傾げだけを整数画素の機械変形で作る。
"""

from __future__ import annotations

import json
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
MASTER = ROOT / "atelier" / "hero-v4-texture-master"
OUT = ROOT / "atelier" / "hero-v4-texture-animation"
FRAMES = OUT / "frames"
DEBUG = ROOT / "debug" / "atelier"
W, H = 48, 64
EMPTY = -1
GLYPHS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuv"

SOURCES = {
    "front": MASTER / "front-master-transparent-v1.png",
    "side": MASTER / "side-stand-transparent-v1.png",
    "back": MASTER / "back-stand-transparent-v1.png",
    "sit": MASTER / "sit-center-transparent-v1.png",
    "lying": MASTER / "lying-transparent-v1.png",
}

# (内容幅, 内容高, 左, 上)。立位は足元に2pxの沈み代を残す。
PLACEMENT = {
    "front": (38, 62, 5, 0),
    "side": (34, 62, 7, 0),
    "back": (38, 62, 5, 0),
    "sit": (46, 48, 1, 16),
    "lying": (46, 24, 1, 40),
}


def crop_subject(path: Path) -> Image.Image:
    image = Image.open(path).convert("RGBA")
    alpha = np.asarray(image.getchannel("A"))
    ys, xs = np.where(alpha >= 64)
    if len(xs) == 0:
        raise ValueError(f"subject not found: {path}")
    return image.crop((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))


def normalized_rgba(name: str) -> Image.Image:
    width, height, at_x, at_y = PLACEMENT[name]
    subject = crop_subject(SOURCES[name]).resize((width, height), Image.Resampling.NEAREST)
    arr = np.asarray(subject).copy()
    arr[..., 3] = np.where(arr[..., 3] >= 96, 255, 0)
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.alpha_composite(Image.fromarray(arr, "RGBA"), (at_x, at_y))
    return canvas


def shared_palette(images: dict[str, Image.Image], colors: int = 24) -> np.ndarray:
    pixels = []
    for image in images.values():
        arr = np.asarray(image)
        pixels.append(arr[..., :3][arr[..., 3] != 0])
    sample = np.concatenate(pixels, axis=0)
    # 色の多い原画を一つの細長い色見本にし、全方向で共通の色票を得る。
    strip = Image.fromarray(sample.reshape(1, -1, 3), "RGB")
    quantized = strip.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    palette = np.asarray(quantized.getpalette(), dtype=np.uint8).reshape(-1, 3)
    used = np.unique(np.asarray(quantized))
    return palette[used]


def labels_of(image: Image.Image, palette: np.ndarray) -> np.ndarray:
    arr = np.asarray(image)
    labels = np.full((H, W), EMPTY, dtype=np.int16)
    mask = arr[..., 3] != 0
    rgb = arr[..., :3][mask].astype(np.int32)
    distance = ((rgb[:, None, :] - palette[None, :, :].astype(np.int32)) ** 2).sum(axis=2)
    labels[mask] = distance.argmin(axis=1).astype(np.int16)
    return labels


def image_of(labels: np.ndarray, palette: np.ndarray) -> Image.Image:
    rgba = np.zeros((H, W, 4), dtype=np.uint8)
    mask = labels != EMPTY
    rgba[mask, :3] = palette[labels[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def shift_all(base: np.ndarray, dx: int = 0, dy: int = 0) -> np.ndarray:
    out = np.full_like(base, EMPTY)
    ys, xs = np.where(base != EMPTY)
    for y, x in zip(ys, xs):
        nx, ny = int(x + dx), int(y + dy)
        if 0 <= nx < W and 0 <= ny < H:
            out[ny, nx] = base[y, x]
    return out


def move_with_ramp(base: np.ndarray, mask: np.ndarray, pivot_y: int,
                   end_y: int, end_dx: int = 0, end_dy: int = 0) -> np.ndarray:
    """支点を固定し、先端ほど大きく動かす整数画素シアー。"""
    out = base.copy()
    selected = mask & (base != EMPTY)
    out[selected] = EMPTY
    ys, xs = np.where(selected)
    for y, x in zip(ys, xs):
        t = float(np.clip((y - pivot_y) / max(1, end_y - pivot_y), 0.0, 1.0))
        dx = int(round(end_dx * t))
        dy = int(round(end_dy * t))
        nx = int(x + dx)
        ny = int(y + dy)
        if 0 <= nx < W and 0 <= ny < H:
            out[ny, nx] = base[y, x]
    return out


def rect_mask(x0: int, y0: int, x1: int, y1: int) -> np.ndarray:
    mask = np.zeros((H, W), dtype=bool)
    mask[y0:y1, x0:x1] = True
    return mask


def keep_largest_component(labels: np.ndarray) -> np.ndarray:
    """変形領域の重なりで生じた孤立1pxだけを落とし、人物本体は変えない。"""
    mask = labels != EMPTY
    seen = np.zeros_like(mask)
    groups: list[list[tuple[int, int]]] = []
    for y in range(H):
        for x in range(W):
            if not mask[y, x] or seen[y, x]:
                continue
            group: list[tuple[int, int]] = []
            queue = deque([(y, x)])
            seen[y, x] = True
            while queue:
                yy, xx = queue.popleft()
                group.append((yy, xx))
                for ny, nx in ((yy - 1, xx), (yy + 1, xx), (yy, xx - 1), (yy, xx + 1)):
                    if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        queue.append((ny, nx))
            groups.append(group)
    if not groups:
        return labels
    keep = set(max(groups, key=len))
    out = labels.copy()
    for y, x in zip(*np.where(mask)):
        if (int(y), int(x)) not in keep:
            out[y, x] = EMPTY
    return out


def front_or_back_walk(base: np.ndarray, phase: int) -> np.ndarray:
    if phase == 1:
        return base.copy()
    sign = -1 if phase == 0 else 1
    out = shift_all(base, dy=2)
    # 腕は肩を固定し、左右を逆位相で2px振る。
    left_arm = rect_mask(3, 30, 15, 53)
    right_arm = rect_mask(33, 30, 45, 53)
    out = move_with_ramp(out, left_arm, 32, 52, end_dy=2 * sign)
    out = move_with_ramp(out, right_arm, 32, 52, end_dy=-2 * sign)
    # 脚は股下を固定し、靴ほど左右へ3px開く。位相ごとに前後を交換する。
    left_leg = rect_mask(9, 50, 24, 64)
    right_leg = rect_mask(24, 50, 39, 64)
    out = move_with_ramp(out, left_leg, 51, 63, end_dx=3 * sign)
    out = move_with_ramp(out, right_leg, 51, 63, end_dx=-3 * sign)
    return keep_largest_component(out)


def side_walk(base: np.ndarray, phase: int) -> np.ndarray:
    if phase == 1:
        return base.copy()
    sign = -1 if phase == 0 else 1
    out = shift_all(base, dy=2)
    # 横姿は腕を肩から前後へ。外周を含む帯を動かすので手と袖の輪郭が離れない。
    arm = rect_mask(17, 30, 37, 53)
    out = move_with_ramp(out, arm, 31, 52, end_dx=4 * sign)
    # 二脚を別々の塊として逆方向へ送り、必ず前後が入れ替わる。
    rear_leg = rect_mask(12, 49, 25, 64)
    near_leg = rect_mask(24, 49, 39, 64)
    out = move_with_ramp(out, rear_leg, 50, 63, end_dx=4 * sign)
    out = move_with_ramp(out, near_leg, 50, 63, end_dx=-4 * sign)
    return keep_largest_component(out)


def diagonal_head_tilt(sit: np.ndarray, direction: int) -> np.ndarray:
    """首元(y=42)を固定し、頭頂ほど横へ2pxずらして斜めに傾げる。"""
    out = sit.copy()
    head = rect_mask(2, 16, 46, 43) & (sit != EMPTY)
    out[head] = EMPTY
    ys, xs = np.where(head)
    for y, x in zip(ys, xs):
        # 横移動ではなく、行ごとに変位を減らす整数シアー。
        dx = int(round(direction * 2 * (42 - y) / (42 - 16)))
        nx = int(x + dx)
        if 0 <= nx < W:
            out[y, nx] = sit[y, x]
    return out


def mirror(labels: np.ndarray) -> np.ndarray:
    return np.fliplr(labels).copy()


def components(labels: np.ndarray) -> int:
    mask = labels != EMPTY
    seen = np.zeros_like(mask)
    count = 0
    for y in range(H):
        for x in range(W):
            if not mask[y, x] or seen[y, x]:
                continue
            count += 1
            queue = deque([(y, x)])
            seen[y, x] = True
            while queue:
                yy, xx = queue.popleft()
                for ny, nx in ((yy - 1, xx), (yy + 1, xx), (yy, xx - 1), (yy, xx + 1)):
                    if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        queue.append((ny, nx))
    return count


def framed(labels: np.ndarray, palette: np.ndarray, scale: int = 8) -> Image.Image:
    sprite = image_of(labels, palette).resize((W * scale, H * scale), Image.Resampling.NEAREST)
    bg = Image.new("RGBA", sprite.size, (91, 117, 120, 255))
    bg.alpha_composite(sprite)
    return bg


def save_gif(path: Path, names: list[str], frames: dict[str, np.ndarray],
             palette: np.ndarray, durations: list[int] | None = None) -> None:
    images = [framed(frames[name], palette).convert("P", palette=Image.Palette.ADAPTIVE)
              for name in names]
    images[0].save(path, save_all=True, append_images=images[1:],
                   duration=durations or [150] * len(images), loop=0, disposal=2)


def save_contact(frames: dict[str, np.ndarray], palette: np.ndarray) -> None:
    order = [
        "down0", "down1", "down2", "left0", "left1", "left2",
        "right0", "right1", "right2", "up0", "up1", "up2",
        "wake0", "wake1", "wake2", "lying",
    ]
    scale, cols, label_h = 6, 4, 22
    cw, ch = W * scale + 16, H * scale + label_h + 12
    sheet = Image.new("RGBA", (cw * cols, ch * 4), (91, 117, 120, 255))
    draw = ImageDraw.Draw(sheet)
    for i, name in enumerate(order):
        x = (i % cols) * cw + 8
        y = (i // cols) * ch
        draw.text((x, y + 5), name, fill=(255, 248, 225, 255))
        sprite = image_of(frames[name], palette).resize((W * scale, H * scale), Image.Resampling.NEAREST)
        sheet.alpha_composite(sprite, (x, y + label_h))
    sheet.save(DEBUG / "hero-v4-hires-animation-contact.png")


def rows(labels: np.ndarray) -> list[str]:
    return ["".join("." if value == EMPTY else GLYPHS[int(value)] for value in row)
            for row in labels]


def save_docs(frames: dict[str, np.ndarray], palette: np.ndarray) -> None:
    palette_path = OUT / "hero-v4-hires-animation.palette.json"
    palette_doc: dict[str, object] = {
        "version": 1,
        "//": "48x64中間素材の全コマ共通色票。24x32化の前に色を固定する。",
    }
    legend = {}
    for i, rgb in enumerate(palette):
        name = f"v4Color{i:02d}"
        legend[GLYPHS[i]] = name
        palette_doc[name] = {"rgb": [round(int(c) / 255.0, 8) for c in rgb]}
    palette_path.write_text(json.dumps(palette_doc, ensure_ascii=False, indent=2) + "\n")
    doc = {
        "version": 1,
        "note": (
            "採用前の48x64高解像度モーション候補。全原画を共通24色へ固定し、"
            "歩行は立ち→左足→立ち→右足、首振りは首元を支点に頭を斜め2px傾けた。"
        ),
        "paletteFile": "atelier/hero-v4-texture-animation/hero-v4-hires-animation.palette.json",
        "entityId": "kaidan.sprites.hires-candidate",
        "legend": legend,
        "sprites": {
            "girl": {
                "note": "24x32へ縮小する前の動作確認用。assetsには未採用。",
                "anchor": {"x": 24.0, "y": 64.0},
                "frames": {name: rows(labels) for name, labels in frames.items()},
            }
        },
    }
    (OUT / "hero-v4-hires-animation.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n"
    )


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    FRAMES.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    raw = {name: normalized_rgba(name) for name in SOURCES}
    palette = shared_palette(raw)
    masters = {name: labels_of(image, palette) for name, image in raw.items()}

    frames: dict[str, np.ndarray] = {}
    for phase in (0, 1, 2):
        frames[f"down{phase}"] = front_or_back_walk(masters["front"], phase)
        frames[f"left{phase}"] = side_walk(masters["side"], phase)
        frames[f"right{phase}"] = mirror(frames[f"left{phase}"])
        frames[f"up{phase}"] = front_or_back_walk(masters["back"], phase)
    frames["wake0"] = masters["sit"]
    frames["wake1"] = diagonal_head_tilt(masters["sit"], -1)
    frames["wake2"] = diagonal_head_tilt(masters["sit"], 1)
    frames["lying"] = masters["lying"]

    for name, labels in frames.items():
        image_of(labels, palette).save(FRAMES / f"{name}.png")
    for name, labels in masters.items():
        image_of(labels, palette).save(OUT / f"master-{name}.png")

    save_contact(frames, palette)
    walk_cycle = [1, 0, 1, 2]
    save_gif(DEBUG / "hero-v4-hires-walk-front.gif",
             [f"down{i}" for i in walk_cycle], frames, palette)
    save_gif(DEBUG / "hero-v4-hires-walk-side.gif",
             [f"left{i}" for i in walk_cycle], frames, palette)
    save_gif(DEBUG / "hero-v4-hires-walk-back.gif",
             [f"up{i}" for i in walk_cycle], frames, palette)
    save_gif(DEBUG / "hero-v4-hires-sit-diagonal-tilt.gif",
             ["wake0", "wake1", "wake0", "wake2"], frames, palette,
             [420, 220, 420, 220])
    save_docs(frames, palette)

    print(f"palette colors: {len(palette)}")
    for name, labels in frames.items():
        print(f"{name}: connected components={components(labels)}")


if __name__ == "__main__":
    main()
