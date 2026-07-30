#!/usr/bin/env python3
"""巫女風のImageGen原画を、専用16色と意味領域投票で24×32へ圧縮する。"""

from __future__ import annotations

import json
from collections import Counter
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
DIR = ROOT / "atelier" / "shrine-girl-24x32"
DEBUG = ROOT / "debug" / "atelier"
W, H = 24, 32
CW, CH = 22, 31

COLORS = {
    "ink": (31, 14, 22),
    "hairDeep": (66, 28, 40),
    "hair": (91, 44, 55),
    "hairLight": (130, 70, 75),
    "skin": (255, 213, 169),
    "skinShade": (229, 151, 105),
    "cream": (255, 239, 211),
    "creamShade": (210, 181, 154),
    "navyDeep": (17, 23, 44),
    "navy": (39, 51, 83),
    "navyLight": (65, 79, 113),
    "redDeep": (111, 20, 29),
    "red": (185, 44, 49),
    "redLight": (225, 67, 61),
    "sock": (240, 222, 199),
    "shoe": (58, 31, 38),
}
NAMES = list(COLORS)
PAL = np.array(list(COLORS.values()), dtype=np.uint8)
INK = NAMES.index("ink")


def rgb_to_lab(rgb: np.ndarray) -> np.ndarray:
    v = rgb.astype(np.float64) / 255
    v = np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)
    xyz = v @ np.array([[0.4124564, 0.3575761, 0.1804375],
                        [0.2126729, 0.7151522, 0.0721750],
                        [0.0193339, 0.1191920, 0.9503041]]).T
    xyz /= np.array([0.95047, 1.0, 1.08883])
    e, k = 216 / 24389, 24389 / 27
    f = np.where(xyz > e, np.cbrt(xyz), (k * xyz + 16) / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]),
                     200 * (f[..., 1] - f[..., 2])], axis=-1)


PAL_LAB = rgb_to_lab(PAL)


def labels(rgb: np.ndarray) -> np.ndarray:
    lab = rgb_to_lab(rgb)
    return np.argmin(np.sum((lab[..., None, :] - PAL_LAB) ** 2, axis=-1), axis=-1).astype(np.uint8)


def subject(path: Path) -> Image.Image:
    image = Image.open(path).convert("RGBA")
    box = image.getchannel("A").getbbox()
    if box is None:
        raise ValueError("no opaque subject")
    return image.crop(box)


def edge(mask: np.ndarray) -> np.ndarray:
    p = np.pad(mask, 1, constant_values=False)
    return mask & ~(p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:])


def from_labels(index: np.ndarray, mask: np.ndarray) -> Image.Image:
    rgba = np.zeros((*index.shape, 4), dtype=np.uint8)
    rgba[..., :3] = PAL[index]
    rgba[..., 3] = np.where(mask, 255, 0)
    return Image.fromarray(rgba, "RGBA")


def clean(index: np.ndarray, mask: np.ndarray, rounds: int = 1) -> np.ndarray:
    protected = {INK, NAMES.index("cream"), NAMES.index("red"), NAMES.index("redLight")}
    out = index.copy()
    for _ in range(rounds):
        old = out.copy()
        for y in range(1, CH - 1):
            for x in range(1, CW - 1):
                if not mask[y, x] or int(old[y, x]) in protected:
                    continue
                ns = [int(old[y - 1, x]), int(old[y + 1, x]),
                      int(old[y, x - 1]), int(old[y, x + 1])]
                common, count = Counter(ns).most_common(1)[0]
                if count >= 3 or ns.count(int(old[y, x])) == 0:
                    out[y, x] = common
    out[edge(mask)] = INK
    return out


def place(image: Image.Image) -> Image.Image:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.alpha_composite(image, ((W - CW) // 2, 0))
    return canvas


def reduced(image: Image.Image, resample: Image.Resampling) -> tuple[np.ndarray, np.ndarray]:
    small = np.array(image.resize((CW, CH), resample).convert("RGBA"), dtype=np.uint8)
    mask = small[..., 3] >= 72
    return clean(labels(small[..., :3]), mask), mask


def majority(image: Image.Image) -> tuple[np.ndarray, np.ndarray]:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    source_labels = labels(arr[..., :3])
    source_mask = arr[..., 3] >= 64
    ys = np.rint(np.linspace(0, arr.shape[0], CH + 1)).astype(int)
    xs = np.rint(np.linspace(0, arr.shape[1], CW + 1)).astype(int)
    out = np.zeros((CH, CW), dtype=np.uint8)
    mask = np.zeros((CH, CW), dtype=bool)
    for y in range(CH):
        for x in range(CW):
            m = source_mask[ys[y]:ys[y + 1], xs[x]:xs[x + 1]]
            if np.mean(m) < 0.16:
                continue
            values = source_labels[ys[y]:ys[y + 1], xs[x]:xs[x + 1]][m]
            out[y, x] = Counter(map(int, values)).most_common(1)[0][0]
            mask[y, x] = True
    return clean(out, mask, rounds=2), mask


def bilateral(image: Image.Image) -> tuple[np.ndarray, np.ndarray]:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    rgb = arr[..., :3].astype(np.float64)
    alpha = arr[..., 3] >= 64
    ys = np.rint(np.linspace(0, arr.shape[0], CH + 1)).astype(int)
    xs = np.rint(np.linspace(0, arr.shape[1], CW + 1)).astype(int)
    out_rgb = np.zeros((CH, CW, 3), dtype=np.uint8)
    mask = np.zeros((CH, CW), dtype=bool)
    for y in range(CH):
        for x in range(CW):
            m = alpha[ys[y]:ys[y + 1], xs[x]:xs[x + 1]]
            if np.mean(m) < 0.16:
                continue
            values = rgb[ys[y]:ys[y + 1], xs[x]:xs[x + 1]][m]
            center = np.median(values, axis=0)
            weights = np.exp(-np.sum((values - center) ** 2, axis=1) / (2 * 34 ** 2))
            out_rgb[y, x] = np.clip(np.sum(values * weights[:, None], axis=0) /
                                     max(np.sum(weights), 1e-9), 0, 255)
            mask[y, x] = True
    return clean(labels(out_rgb), mask, rounds=1), mask


def hybrid(candidates: list[tuple[np.ndarray, np.ndarray]]) -> tuple[np.ndarray, np.ndarray]:
    # 意味多数決を2票、格子復元・BOX・bilateralを各1票として色を決める。
    vote_labels = [candidates[0][0], candidates[0][0], candidates[1][0],
                   candidates[2][0], candidates[3][0]]
    vote_masks = [candidates[0][1], candidates[0][1], candidates[1][1],
                  candidates[2][1], candidates[3][1]]
    mask = np.sum(np.stack(vote_masks), axis=0) >= 3
    out = np.zeros((CH, CW), dtype=np.uint8)
    for y in range(CH):
        for x in range(CW):
            if not mask[y, x]:
                continue
            votes = [int(v[y, x]) for v, m in zip(vote_labels, vote_masks) if m[y, x]]
            out[y, x] = Counter(votes).most_common(1)[0][0]
    return clean(out, mask, rounds=2), mask


def repair_character(index: np.ndarray, mask: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """圧縮で欠けやすい顔・手だけを24×32上の意味記号として戻す。"""
    out = index.copy()
    skin = NAMES.index("skin")
    shade = NAMES.index("skinShade")
    hair_deep = NAMES.index("hairDeep")
    cream = NAMES.index("cream")
    mouth = NAMES.index("redDeep")

    # 顔窓を左右同じ幅へ戻してから、大きな2×2眼を再配置する。
    for y, x0, x1 in ((7, 8, 13), (8, 6, 15), (9, 6, 15),
                      (10, 7, 14), (11, 9, 12)):
        out[y, x0:x1 + 1] = skin
        mask[y, x0:x1 + 1] = True
    out[7, 6:9] = hair_deep
    out[7, 14:16] = hair_deep
    out[8:10, 7:9] = INK
    out[8:10, 13:15] = INK
    out[8, 7] = cream
    out[8, 13] = cream
    out[10, 6] = shade
    out[10, 15] = shade
    out[10, 10:12] = mouth

    # 袖先の内側へ2pxの手を戻す。外側の黒縁は触らない。
    for y, x in ((19, 1), (20, 1), (19, 20), (20, 20)):
        if mask[y, x]:
            out[y, x] = skin if y == 19 else shade
    out[edge(mask)] = INK
    return out, mask


def main() -> None:
    DIR.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    raw = subject(DIR / "source-transparent.png")
    fixer = subject(DIR / "pixel-fixer-native.png")
    semantic = majority(raw)
    fixer_box = reduced(fixer, Image.Resampling.BOX)
    box = reduced(raw, Image.Resampling.BOX)
    nearest = reduced(raw, Image.Resampling.NEAREST)
    smooth = bilateral(raw)
    final = repair_character(*hybrid([semantic, fixer_box, box, smooth]))
    named = [("semantic", semantic), ("pixelFixer", fixer_box),
             ("bilateral", smooth), ("finalHybrid", final)]
    nearest_image = place(from_labels(*nearest))
    nearest_image.save(DIR / "nearest-reference-24x32.png")
    nearest_image.resize((W * 12, H * 12), Image.Resampling.NEAREST).save(
        DEBUG / "shrine-girl-nearest-reference-12x.png")

    images: list[tuple[str, Image.Image]] = []
    for name, (index, mask) in named:
        image = place(from_labels(index, mask))
        image.save(DIR / f"{name}-24x32.png")
        if name == "finalHybrid":
            image.resize((W * 12, H * 12), Image.Resampling.NEAREST).save(
                DEBUG / "shrine-girl-final-24x32-12x.png")
        images.append((name, image))

    glyphs = "0123456789ABCDEF"
    legend = {glyphs[n]: name for n, name in enumerate(NAMES)}
    color_glyph = {tuple(PAL[n]): glyphs[n] for n in range(len(PAL))}

    def rows(image: Image.Image) -> list[str]:
        arr = np.array(image.convert("RGBA"), dtype=np.uint8)
        return ["".join("." if arr[y, x, 3] == 0 else color_glyph[tuple(arr[y, x, :3])]
                        for x in range(W)) for y in range(H)]

    doc = {
        "version": 1,
        "note": "巫女風原画を縮小候補4方式で24×32へ圧縮。専用16色、ディザなし、黒外周固定。finalHybridは意味多数決2票＋格子復元・BOX・bilateral各1票。",
        "entityId": "kaidan.shrineGirl.front.v1",
        "palette": {name: {"rgb": [round(v / 255, 8) for v in rgb]} for name, rgb in COLORS.items()},
        "legend": legend,
        "sprites": {name: {"anchor": {"x": 0, "y": 0}, "frames": {"front": rows(image)}}
                    for name, image in images},
    }
    (DIR / "shrine-girl-24x32.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=1) + "\n")

    scale, card_w = 12, 308
    preview = Image.new("RGBA", (card_w * len(images), 34 + H * scale + 12), (102, 125, 127, 255))
    draw = ImageDraw.Draw(preview)
    for n, (name, image) in enumerate(images):
        preview.alpha_composite(image.resize((W * scale, H * scale), Image.Resampling.NEAREST),
                                (n * card_w + 10, 34))
        draw.text((n * card_w + 10, 10), f"{n + 1}  {name}", fill=(255, 248, 235, 255))
    preview.save(DEBUG / "shrine-girl-24x32-candidates.png")
    print(DIR.relative_to(ROOT))


if __name__ == "__main__":
    main()
