#!/usr/bin/env python3
"""同じImageGen原画を9方式で24×32へ圧縮し、比較PNG/JSON/評価値を作る。"""

from __future__ import annotations

import json
import math
from collections import Counter, deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
LAB = ROOT / "atelier" / "hero-compression-lab"
DEBUG = ROOT / "debug" / "atelier"
SOURCE = LAB / "source-transparent.png"
FIXER = LAB / "pixel-fixer-native.png"
W, H = 24, 32
CONTENT_W, CONTENT_H = 18, 31
CONTENT_X, CONTENT_Y = 3, 0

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
NAMES = list(PALETTE)
PAL = np.array([PALETTE[name] for name in NAMES], dtype=np.uint8)
INK = NAMES.index("ink")


def srgb_to_lab(rgb: np.ndarray) -> np.ndarray:
    x = rgb.astype(np.float64) / 255.0
    x = np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)
    m = np.array([[0.4124564, 0.3575761, 0.1804375],
                  [0.2126729, 0.7151522, 0.0721750],
                  [0.0193339, 0.1191920, 0.9503041]])
    xyz = x @ m.T
    xyz /= np.array([0.95047, 1.0, 1.08883])
    e = 216 / 24389
    k = 24389 / 27
    f = np.where(xyz > e, np.cbrt(xyz), (k * xyz + 16) / 116)
    return np.stack([116 * f[..., 1] - 16,
                     500 * (f[..., 0] - f[..., 1]),
                     200 * (f[..., 1] - f[..., 2])], axis=-1)


PAL_LAB = srgb_to_lab(PAL)


def nearest_labels(rgb: np.ndarray) -> np.ndarray:
    lab = srgb_to_lab(rgb)
    diff = lab[..., None, :] - PAL_LAB
    return np.argmin(np.sum(diff * diff, axis=-1), axis=-1).astype(np.uint8)


def crop_subject(image: Image.Image) -> Image.Image:
    rgba = image.convert("RGBA")
    box = rgba.getchannel("A").getbbox()
    if box is None:
        raise ValueError("source contains no opaque subject")
    return rgba.crop(box)


def boundary(mask: np.ndarray) -> np.ndarray:
    padded = np.pad(mask, 1, constant_values=False)
    inside = padded[1:-1, 1:-1]
    all_inside = (padded[:-2, 1:-1] & padded[2:, 1:-1] &
                  padded[1:-1, :-2] & padded[1:-1, 2:])
    return inside & ~all_inside


def labels_to_image(labels: np.ndarray, mask: np.ndarray) -> Image.Image:
    rgba = np.zeros((*labels.shape, 4), dtype=np.uint8)
    rgba[..., :3] = PAL[labels]
    rgba[..., 3] = np.where(mask, 255, 0)
    return Image.fromarray(rgba, "RGBA")


def normalize(image: Image.Image, clean: bool = False) -> Image.Image:
    """固定色票・二値alpha・必須黒外周へ揃える。縮小自体は各方式側で終えておく。"""
    rgba = np.array(image.convert("RGBA"), dtype=np.uint8)
    mask = rgba[..., 3] >= 72
    labels = nearest_labels(rgba[..., :3])
    if clean:
        # 同色の孤立点だけ、周囲の多数色へ寄せる。輪郭と赤い靴は動かさない。
        out = labels.copy()
        protected = {INK, NAMES.index("shoe"), NAMES.index("shoeLight"), NAMES.index("shoeShade")}
        for y in range(1, labels.shape[0] - 1):
            for x in range(1, labels.shape[1] - 1):
                if not mask[y, x] or int(labels[y, x]) in protected:
                    continue
                ns = [int(labels[y - 1, x]), int(labels[y + 1, x]),
                      int(labels[y, x - 1]), int(labels[y, x + 1])]
                if ns.count(int(labels[y, x])) == 0:
                    out[y, x] = Counter(ns).most_common(1)[0][0]
        labels = out
    labels[boundary(mask)] = INK
    return labels_to_image(labels, mask)


def place(content: Image.Image) -> Image.Image:
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.alpha_composite(content, (CONTENT_X, CONTENT_Y))
    return canvas


def resize_method(source: Image.Image, resample: Image.Resampling, clean: bool = False) -> Image.Image:
    return place(normalize(source.resize((CONTENT_W, CONTENT_H), resample), clean=clean))


def bin_edges(length: int, count: int, offset: float = 0.0) -> np.ndarray:
    step = length / count
    values = np.arange(count + 1, dtype=np.float64) * step + offset * step
    values[0] = 0
    values[-1] = length
    return np.clip(np.rint(values).astype(int), 0, length)


def edge_guided(source: Image.Image) -> Image.Image:
    arr = np.array(source.convert("RGBA"), dtype=np.uint8)
    rgb = arr[..., :3].astype(np.float64)
    alpha = arr[..., 3].astype(np.float64) / 255
    lum = rgb @ np.array([0.2126, 0.7152, 0.0722])
    gy, gx = np.gradient(lum)
    grad = np.hypot(gx, gy)
    ys = bin_edges(arr.shape[0], CONTENT_H)
    xs = bin_edges(arr.shape[1], CONTENT_W)
    out = np.zeros((CONTENT_H, CONTENT_W, 4), dtype=np.uint8)
    for y in range(CONTENT_H):
        for x in range(CONTENT_W):
            cell = rgb[ys[y]:ys[y + 1], xs[x]:xs[x + 1]]
            a = alpha[ys[y]:ys[y + 1], xs[x]:xs[x + 1]]
            g = grad[ys[y]:ys[y + 1], xs[x]:xs[x + 1]]
            valid = a > 0.25
            coverage = float(np.mean(valid))
            if not np.any(valid) or coverage < 0.18:
                continue
            colors = cell[valid]
            if coverage < 0.92:
                # 境界セルでは暗く勾配の強い実画素を選び、輪郭を平均で消さない。
                values = g[valid] * 0.8 + (255 - np.mean(colors, axis=1)) * 0.7
                color = colors[int(np.argmax(values))]
            else:
                median = np.median(colors, axis=0)
                color = colors[int(np.argmin(np.sum((colors - median) ** 2, axis=1)))]
            out[y, x, :3] = np.clip(color, 0, 255)
            out[y, x, 3] = 255
    return place(normalize(Image.fromarray(out, "RGBA"), clean=True))


def bilateral_cells(source: Image.Image) -> Image.Image:
    arr = np.array(source.convert("RGBA"), dtype=np.uint8)
    rgb = arr[..., :3].astype(np.float64)
    alpha = arr[..., 3].astype(np.float64) / 255
    ys = bin_edges(arr.shape[0], CONTENT_H)
    xs = bin_edges(arr.shape[1], CONTENT_W)
    out = np.zeros((CONTENT_H, CONTENT_W, 4), dtype=np.uint8)
    for y in range(CONTENT_H):
        for x in range(CONTENT_W):
            cell = rgb[ys[y]:ys[y + 1], xs[x]:xs[x + 1]]
            a = alpha[ys[y]:ys[y + 1], xs[x]:xs[x + 1]]
            valid = a > 0.20
            if np.mean(valid) < 0.18:
                continue
            colors = cell[valid]
            center = np.median(colors, axis=0)
            distance = np.sum((colors - center) ** 2, axis=1)
            weights = np.exp(-distance / (2 * 38.0 ** 2))
            color = np.sum(colors * weights[:, None], axis=0) / max(np.sum(weights), 1e-9)
            out[y, x, :3] = np.clip(color, 0, 255)
            out[y, x, 3] = 255
    return place(normalize(Image.fromarray(out, "RGBA"), clean=True))


def semantic_majority(source: Image.Image) -> Image.Image:
    arr = np.array(source.convert("RGBA"), dtype=np.uint8)
    labels = nearest_labels(arr[..., :3])
    alpha = arr[..., 3]
    ys = bin_edges(arr.shape[0], CONTENT_H)
    xs = bin_edges(arr.shape[1], CONTENT_W)
    out_labels = np.zeros((CONTENT_H, CONTENT_W), dtype=np.uint8)
    out_mask = np.zeros((CONTENT_H, CONTENT_W), dtype=bool)
    for y in range(CONTENT_H):
        for x in range(CONTENT_W):
            cell_a = alpha[ys[y]:ys[y + 1], xs[x]:xs[x + 1]] >= 64
            if np.mean(cell_a) < 0.18:
                continue
            cell_l = labels[ys[y]:ys[y + 1], xs[x]:xs[x + 1]][cell_a]
            out_labels[y, x] = Counter(map(int, cell_l)).most_common(1)[0][0]
            out_mask[y, x] = True
    out_labels[boundary(out_mask)] = INK
    return place(labels_to_image(out_labels, out_mask))


def multistage_superpixel(source: Image.Image) -> Image.Image:
    # いったん72px高の意味色格子へ落とし、固定ラベルの多数決で24×32へ集約する。
    mid_w = round(CONTENT_W * 72 / CONTENT_H)
    mid = normalize(source.resize((mid_w, 72), Image.Resampling.BOX), clean=True)
    return semantic_majority(mid)


def reconstruction_error(candidate: Image.Image, reference: Image.Image) -> float:
    a = np.array(candidate.convert("RGBA"), dtype=np.float64)
    b = np.array(reference.convert("RGBA"), dtype=np.float64)
    visible = (a[..., 3] > 0) | (b[..., 3] > 0)
    if not np.any(visible):
        return 1e9
    rgb = np.mean((a[..., :3][visible] - b[..., :3][visible]) ** 2) / (255 ** 2)
    alpha = np.mean((a[..., 3][visible] - b[..., 3][visible]) ** 2) / (255 ** 2)
    return float(rgb + alpha * 1.5)


def isolated_count(image: Image.Image) -> int:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    labels = nearest_labels(arr[..., :3])
    mask = arr[..., 3] > 0
    total = 0
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            if not mask[y, x]:
                continue
            ns = [labels[y - 1, x], labels[y + 1, x], labels[y, x - 1], labels[y, x + 1]]
            total += int(all(v != labels[y, x] for v in ns))
    return total


def multi_offset(source: Image.Image, reference: Image.Image) -> Image.Image:
    arr = np.array(source.convert("RGBA"), dtype=np.uint8)
    best: tuple[float, Image.Image] | None = None
    for oy in (-0.38, -0.19, 0.0, 0.19, 0.38):
        for ox in (-0.38, -0.19, 0.0, 0.19, 0.38):
            ys = bin_edges(arr.shape[0], CONTENT_H, oy)
            xs = bin_edges(arr.shape[1], CONTENT_W, ox)
            out = np.zeros((CONTENT_H, CONTENT_W, 4), dtype=np.uint8)
            for y in range(CONTENT_H):
                cy = min(arr.shape[0] - 1, max(0, (ys[y] + ys[y + 1]) // 2))
                for x in range(CONTENT_W):
                    cx = min(arr.shape[1] - 1, max(0, (xs[x] + xs[x + 1]) // 2))
                    out[y, x] = arr[cy, cx]
            candidate = place(normalize(Image.fromarray(out, "RGBA"), clean=True))
            score = reconstruction_error(candidate, reference) + isolated_count(candidate) * 0.004
            if best is None or score < best[0]:
                best = (score, candidate)
    assert best is not None
    return best[1]


def semantic_hybrid(base: Image.Image) -> Image.Image:
    arr = np.array(base.convert("RGBA"), dtype=np.uint8)
    mask = arr[..., 3] > 0
    labels = nearest_labels(arr[..., :3])
    # 1px島を2周だけ吸収する。ただし髪飾り、目、青線、赤靴は保護する。
    protected = {INK, NAMES.index("eye"), NAMES.index("eyeLight"),
                 NAMES.index("accent"), NAMES.index("shoe"),
                 NAMES.index("shoeLight"), NAMES.index("shoeShade")}
    for _ in range(2):
        old = labels.copy()
        for y in range(1, H - 1):
            for x in range(1, W - 1):
                if not mask[y, x] or int(old[y, x]) in protected:
                    continue
                ns = [int(old[y - 1, x]), int(old[y + 1, x]), int(old[y, x - 1]), int(old[y, x + 1])]
                common, count = Counter(ns).most_common(1)[0]
                if count >= 3:
                    labels[y, x] = common
    labels[boundary(mask)] = INK
    return labels_to_image(labels, mask)


def anneal(base: Image.Image, reference: Image.Image) -> Image.Image:
    rng = np.random.default_rng(20260730)
    arr = np.array(base.convert("RGBA"), dtype=np.uint8)
    ref = np.array(reference.convert("RGBA"), dtype=np.uint8)
    mask = arr[..., 3] > 0
    fixed = boundary(mask)
    labels = nearest_labels(arr[..., :3]).astype(np.int16)
    ref_labels = nearest_labels(ref[..., :3]).astype(np.int16)
    candidates = np.argwhere(mask & ~fixed)
    protected = {NAMES.index("accent"), NAMES.index("shoe"), NAMES.index("shoeLight")}

    def local_energy(y: int, x: int, label: int) -> float:
        color_cost = float(np.sum((PAL_LAB[label] - PAL_LAB[ref_labels[y, x]]) ** 2)) * 0.015
        neighbor_cost = 0.0
        for yy, xx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
            if mask[yy, xx] and labels[yy, xx] != label:
                neighbor_cost += 2.2
        return color_cost + neighbor_cost

    for step in range(9000):
        y, x = candidates[rng.integers(len(candidates))]
        old = int(labels[y, x])
        if old in protected:
            continue
        neighbor_labels = [int(labels[y - 1, x]), int(labels[y + 1, x]),
                           int(labels[y, x - 1]), int(labels[y, x + 1]),
                           int(ref_labels[y, x])]
        new = neighbor_labels[rng.integers(len(neighbor_labels))]
        if new == old or new == INK:
            continue
        delta = local_energy(y, x, new) - local_energy(y, x, old)
        temp = max(0.08, 3.0 * (1 - step / 9000))
        if delta <= 0 or rng.random() < math.exp(-delta / temp):
            labels[y, x] = new
    labels[fixed] = INK
    return labels_to_image(labels.astype(np.uint8), mask)


def components(mask: np.ndarray) -> int:
    seen = np.zeros_like(mask, dtype=bool)
    count = 0
    for y, x in np.argwhere(mask):
        if seen[y, x]:
            continue
        count += 1
        todo = deque([(int(y), int(x))])
        seen[y, x] = True
        while todo:
            yy, xx = todo.popleft()
            for ny, nx in ((yy - 1, xx), (yy + 1, xx), (yy, xx - 1), (yy, xx + 1)):
                if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    todo.append((ny, nx))
    return count


def metrics(image: Image.Image, reference: Image.Image) -> dict[str, float | int | dict[str, int]]:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    mask = arr[..., 3] > 0
    labels = nearest_labels(arr[..., :3])
    counts = Counter(NAMES[int(v)] for v in labels[mask])
    return {
        "reconstructionError": round(reconstruction_error(image, reference), 6),
        "isolatedPixels": isolated_count(image),
        "opaquePixels": int(np.sum(mask)),
        "components": components(mask),
        "colorsUsed": len(counts),
        "semanticPixels": {name: counts.get(name, 0) for name in
                           ("hair", "skin", "white", "accent", "shoe")},
    }


def json_doc(results: list[tuple[str, str, Image.Image]]) -> dict:
    glyphs = "0123456789ABCDE"
    legend = {glyphs[n]: name for n, name in enumerate(NAMES)}
    color_to_glyph = {tuple(PAL[n]): glyphs[n] for n in range(len(PAL))}

    def rows(image: Image.Image) -> list[str]:
        rgba = np.array(image.convert("RGBA"), dtype=np.uint8)
        return ["".join("." if rgba[y, x, 3] == 0 else color_to_glyph[tuple(rgba[y, x, :3])]
                        for x in range(W)) for y in range(H)]

    return {
        "version": 1,
        "note": "同一ImageGen原画を9方式で24×32へ圧縮した比較候補。固定15色・ディザなし・黒外周を全方式へ適用。",
        "entityId": "kaidan.hero.compression.lab.v1",
        "palette": {name: {"rgb": [round(v / 255, 8) for v in rgb]} for name, rgb in PALETTE.items()},
        "legend": legend,
        "sprites": {name: {"note": note, "anchor": {"x": 0, "y": 0},
                           "frames": {"front": rows(image)}} for name, note, image in results},
    }


def main() -> None:
    LAB.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    source = crop_subject(Image.open(SOURCE))
    fixer = crop_subject(Image.open(FIXER))

    reference = resize_method(source, Image.Resampling.BOX, clean=False)
    majority = semantic_majority(source)
    hybrid = semantic_hybrid(majority)
    results: list[tuple[str, str, Image.Image]] = [
        ("pixelFixerBox", "野良Pixel Art Fixerで疑似格子を62×82へ復元後、BOX集約。",
         resize_method(fixer, Image.Resampling.BOX, clean=True)),
        ("nearest", "最近傍。比較用の素朴な基準。", resize_method(source, Image.Resampling.NEAREST)),
        ("boxArea", "領域平均BOX後に固定色票。", reference),
        ("lanczos", "Lanczos縮小後に固定色票・黒外周。", resize_method(source, Image.Resampling.LANCZOS)),
        ("sobelEdge", "Sobel相当の輝度勾配で境界セルの代表画素を選択。", edge_guided(source)),
        ("bilateralCell", "セル内の色距離重み付き平均で境界混色を抑制。", bilateral_cells(source)),
        ("semanticMajority", "原画を固定意味色へ分類後、各セルでラベル多数決。", majority),
        ("multiOffset", "25種類の格子オフセットから再構成誤差と孤立点で選抜。",
         multi_offset(source, reference)),
        ("superpixelHybrid", "72px中間意味格子→多数決→意味別孤立点整理。",
         semantic_hybrid(multistage_superpixel(source))),
    ]
    results.append(("annealed", "意味多数決案を初期値に9000回の焼きなましで色面整理。",
                    anneal(hybrid, reference)))

    report = {name: metrics(image, reference) for name, _, image in results}
    (LAB / "compression-metrics.json").write_text(json.dumps(report, ensure_ascii=False, indent=1) + "\n")
    (LAB / "hero-compression-candidates.sprite.json").write_text(
        json.dumps(json_doc(results), ensure_ascii=False, indent=1) + "\n")

    for n, (name, _, image) in enumerate(results, 1):
        image.save(LAB / f"{n:02d}-{name}.png")
    raw = Image.new("RGBA", (W * len(results), H), (0, 0, 0, 0))
    for n, (_, _, image) in enumerate(results):
        raw.alpha_composite(image, (n * W, 0))
    raw.save(LAB / "hero-compression-candidates.png")

    scale, card_w, top = 10, 260, 34
    preview = Image.new("RGBA", (card_w * 5, (top + H * scale + 12) * 2), (102, 125, 127, 255))
    draw = ImageDraw.Draw(preview)
    for n, (name, _, image) in enumerate(results):
        col, row = n % 5, n // 5
        y0 = row * (top + H * scale + 12)
        preview.alpha_composite(image.resize((W * scale, H * scale), Image.Resampling.NEAREST),
                                (col * card_w + 10, y0 + top))
        m = report[name]
        draw.text((col * card_w + 10, y0 + 7), f"{n + 1:02d} {name}", fill=(255, 248, 235, 255))
        draw.text((col * card_w + 10, y0 + 20),
                  f"err {m['reconstructionError']:.3f}  noise {m['isolatedPixels']}",
                  fill=(225, 235, 230, 255))
    preview.save(DEBUG / "hero-compression-lab-v1.png")
    print(LAB.relative_to(ROOT))


if __name__ == "__main__":
    main()
