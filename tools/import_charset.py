#!/usr/bin/env python3
"""支給されたキャラ画像（拡大・ぼけあり）を、うちのスプライト Doc に取り込む。

    python3 tools/import_charset.py            # 変換して assets/kaidan.sprite.json を書き換える
    python3 tools/import_charset.py --dry      # 書き換えずに確認用 PNG（debug/）だけ出す
    python3 tools/import_charset.py --height 28

元画像は atelier/girl/*.png に置いてある。やっていること:

  1. α（または明るさ）で前景を取り、行帯・列帯に切ってコマを 1 枚ずつ拾う。
     矢印などの細い帯は幅で捨てる。
  2. 立ち姿は「全コマ共通の倍率」で縮小する — コマごとに倍率を変えると背丈が揺れる。
     倍率は --height（枠 24×32 の中で立ち姿が占める高さ）から決める。
     倒れ姿だけは横に長いので、枠 24px に収まる倍率へ個別に落とす。
  3. 足元を枠の下端へ、体の中心で左右を合わせて 24×32 に置く。
  4. 色をテーマの基準色から導いた 12 色へ量子化する（＝ドット絵に戻す）。
     髪の明るい面は白でなく灯りの暖色へ寄せて作る（白へ寄せると彩度が抜けて濁る）。
  5. 右向きは左向きコマの左右反転で作る — 素材の 3 行目も左を向いているので、
     そのまま使うと右へ歩くとき「後ろ向きに歩く」ように見える。

素材の並び:
  walk.png  … 行 = 前 / 横 / 横（もう 1 種） / 後、列 = 3 コマ
  wake.png  … 行 = 倒れ 3 コマ / 座り込んで首を振る 3 コマ（矢印つき）
"""
import argparse, json, os, sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'atelier', 'girl')
SPRITE = os.path.join(ROOT, 'assets', 'kaidan.sprite.json')
THEME = os.path.join(ROOT, 'assets', 'kaidan.theme.json')
DEBUG = os.path.join(ROOT, 'debug')
CELL_W, CELL_H = 24, 32          # ツクール2000 のキャラ 1 コマ
MIN_BAND = 110                   # これより細い帯は矢印などの飾り（キャラは 200px 超）


# ── 画像から素のコマを拾う ────────────────────────────────
def foreground(a):
    """α があればα、無ければ「外から届く暗い場所」を背景とみなして前景を取る。

    背景が真っ黒で不透明な素材では、明るさだけで切ると輪郭（ほぼ黒）まで背景に落ちる。
    そこで縁から暗い画素をたどって届いた所だけ背景にし、届かない所は前景として残す
    （＝キャラの中の暗い画素は消えない）。
    """
    if a[..., 3].min() < 250:
        return a[..., 3] > 128
    dark = a[..., :3].astype(int).sum(2) <= 60
    (h, w) = dark.shape
    seen = np.zeros_like(dark)
    stack = [(y, x) for y in (0, h - 1) for x in range(w) if dark[y, x]]
    stack += [(y, x) for x in (0, w - 1) for y in range(h) if dark[y, x]]
    for (y, x) in stack:
        seen[y, x] = True
    while stack:
        (y, x) = stack.pop()
        for (ny, nx) in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
            if 0 <= ny < h and 0 <= nx < w and dark[ny, nx] and not seen[ny, nx]:
                seen[ny, nx] = True
                stack.append((ny, nx))
    return ~seen


def bands(mask, axis, minlen):
    prof = mask.any(axis=axis)
    out, start = [], None
    for (i, v) in enumerate(prof):
        if v and start is None:
            start = i
        if not v and start is not None:
            out.append((start, i - 1)); start = None
    if start is not None:
        out.append((start, len(prof) - 1))
    return [b for b in out if b[1] - b[0] + 1 >= minlen]


def cut(path, minlen=MIN_BAND):
    """行帯 × 列帯でコマを切り出す。戻りは行ごとの [RGBA 画像]。"""
    a = np.array(Image.open(path).convert('RGBA'))
    fg = foreground(a)
    a = a.copy()
    a[..., 3] = np.where(fg, 255, 0)      # α の無い素材でも、以降は α だけ見ればよくする
    out = []
    for (y0, y1) in bands(fg, 1, minlen):
        row = []
        for (x0, x1) in bands(fg[y0:y1 + 1], 0, minlen):
            sub = fg[y0:y1 + 1, x0:x1 + 1]
            yy = np.where(sub.any(axis=1))[0]
            xx = np.where(sub.any(axis=0))[0]
            row.append(a[y0 + yy.min():y0 + yy.max() + 1,
                         x0 + xx.min():x0 + xx.max() + 1])
        out.append(row)
    return out


def head_width(img):
    """頭（上から 45% のうち一番広い行）の幅。素材ごとに絵の倍率が違うので、
    背丈でなく頭の幅を物差しにして揃える — 姿勢が変われば背丈は変わるが頭は変わらない。"""
    m = img[..., 3] > 128
    top = m[:max(1, int(m.shape[0] * 0.45))]
    return max(int(row.sum()) for row in top)


def shrink(img, scale):
    """面積平均で縮小する。α を重みにして、背景の色を引きずらないようにする。"""
    (h, w) = img.shape[:2]
    (tw, th) = (max(1, round(w / scale)), max(1, round(h / scale)))
    alpha = np.array(Image.fromarray(img[..., 3]).resize((tw, th), Image.BOX)).astype(float)
    pre = img[..., :3].astype(float) * (img[..., 3:4].astype(float) / 255)
    pre = np.array(Image.fromarray(pre.astype(np.uint8)).resize((tw, th), Image.BOX)).astype(float)
    rgb = np.where(alpha[..., None] > 0, pre / np.maximum(alpha[..., None] / 255, 1e-6), 0)
    return (np.clip(rgb, 0, 255).astype(np.uint8), alpha.astype(np.uint8))


def place(rgb, alpha, cut_a=110):
    """24×32 に、足元を下端・体の中心で左右を合わせて置く。"""
    cell = np.zeros((CELL_H, CELL_W, 4), np.uint8)
    m = alpha > cut_a
    if not m.any():
        return cell
    ys = np.where(m.any(axis=1))[0]
    xs = np.where(m.any(axis=0))[0]
    src = np.dstack([rgb, alpha])[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    (h, w) = (min(src.shape[0], CELL_H), min(src.shape[1], CELL_W))
    src = src[:h, :w]
    cell[CELL_H - h:, (CELL_W - w) // 2:(CELL_W - w) // 2 + w] = src
    cell[..., 3] = np.where(cell[..., 3] > cut_a, 255, 0)
    return cell


# ── 色（テーマの基準色から導く。導出できる値は Doc に置かない）──────
def hx(c):
    return np.array([int(c.lstrip('#')[i:i + 2], 16) for i in (0, 2, 4)], float)


def lighten(c, k):
    return c + (255 - c) * k


def darken(c, k):
    return c * (1 - k)


def blend(a, b, k):
    return a + (b - a) * k


def palette(theme):
    """legend の文字 → 色。ThemeDoc.resolver と同じ式で作る（ここを直したら向こうも直す）。"""
    (hair, skin, dress, ribbon, ink, candle) = (
        hx(theme['hair']), hx(theme['skin']), hx(theme['dress']),
        hx(theme['ribbon']), hx(theme['ink']), hx(theme['candle']))
    return {
        'e': ink,                            # 輪郭と目
        '+': darken(hair, 0.55),             # 髪の陰       hairDeep
        'h': hair,                           # 髪           hair
        'H': blend(hair, candle, 0.35),      # 髪の明るい面 hairLight
        '*': blend(hair, candle, 0.62),      # 髪のつや     hairShine
        's': skin,                           # 肌           skin
        'S': darken(skin, 0.16),             # 肌の陰       skinShade
        'W': lighten(dress, 0.75),           # 服の白い面   dressLight
        'd': dress,                          # 服           dress
        'D': darken(dress, 0.19),            # 服の陰       dressShade
        'b': ribbon,                         # 靴           shoe
        '_': darken(ribbon, 0.35),           # 靴の陰       shoeShade
    }


def quantize(cell, pal):
    keys = list(pal)
    cols = np.array([pal[k] for k in keys])
    rows = []
    for y in range(cell.shape[0]):
        line = []
        for x in range(cell.shape[1]):
            px = cell[y, x]
            if px[3] == 0:
                line.append('.')
            else:
                d = ((cols - px[:3].astype(float)) ** 2).sum(axis=1)
                line.append(keys[int(d.argmin())])
        rows.append(''.join(line))
    return rows


def mirror(rows):
    return [r[::-1] for r in rows]


# 懐中電灯を持ったコマ。素材に該当ポーズが無いので、手元へ描き足す。
# 握るのは右手 — こちらを向いていれば画面の左、後ろ姿なら画面の右に来る。
# 向きで見え方も変わる: 横向きは筒が横を向き（先にレンズ）、正面はレンズがこちらを向き、
# 後ろ向きは尻（黒い筒）だけが見える。t=本体の赤・n=先の黒・T=レンズの光。
TORCH = {
    'down':  ((4, 22), ['tt', 'TT']),      # 右手＝画面の左
    'up':    ((18, 22), ['nn', 'tt']),     # 後ろ姿なので右手＝画面の右
    'left':  ((4, 22), ['Ttt', '.nn']),
    'right': ((17, 22), ['ttT', 'nn.']),
}


def with_torch(rows, where):
    ((x, y), shape) = where
    g = [list(r) for r in rows]
    for (i, part) in enumerate(shape):
        for (j, ch) in enumerate(part):
            if ch != '.' and 0 <= y + i < len(g) and 0 <= x + j < len(g[0]):
                g[y + i][x + j] = ch
    return [''.join(r) for r in g]


# ── 変換 ────────────────────────────────────────────────
def build(height):
    theme = json.load(open(THEME))
    pal = palette(theme)
    walk = cut(os.path.join(SRC, 'walk.png'))
    wake = cut(os.path.join(SRC, 'wake.png'))

    # 立ち姿の倍率は「素材の背丈 → 指定の高さ」で決め、立ち 12 コマで共有する。
    tall = max(img.shape[0] for img in walk[0])
    scale = tall / height
    head = head_width(walk[0][1]) / scale        # 出来上がりの頭の幅（他の素材はこれに合わせる）

    def cell(img, fit_width=False, match_head=False):
        s = scale
        if match_head:                           # 別の紙に描かれた素材は頭の幅で倍率を合わせる
            s = head_width(img) / head
        if fit_width and img.shape[1] / s > CELL_W:
            s = img.shape[1] / (CELL_W - 1)      # 倒れ姿は枠 24px に収める
        return quantize(place(*shrink(img, s)), pal)

    frames = {}
    for (name, row) in (('down', walk[0]), ('left', walk[1]), ('up', walk[3])):
        for (i, img) in enumerate(row):
            frames[f'{name}{i}'] = cell(img)
    for i in range(3):                            # 右は左の反転（素材は 3 行目も左向き）
        frames[f'right{i}'] = mirror(frames[f'left{i}'])
    for name in ('down', 'left', 'right', 'up'):
        for i in range(3):
            frames[f'{name}{i}t'] = with_torch(frames[f'{name}{i}'], TORCH[name])
    frames['lying'] = cell(wake[0][1], fit_width=True)
    for (i, img) in enumerate(wake[1]):                   # 座り込んで首を振る 3 コマ
        frames[f'wake{i}'] = cell(img, match_head=True)
    return (frames, pal, scale)


def preview(frames, pal, path):
    order = [k for k in frames if not k.endswith('t')]
    cols = 10
    Z = 6
    im = Image.new('RGBA', (cols * CELL_W * Z, ((len(order) + cols - 1) // cols) * CELL_H * Z),
                   (20, 17, 24, 255))
    extra = {'t': (90, 70, 54), 'n': (43, 36, 48), 'T': (217, 229, 255)}
    for (i, k) in enumerate(order):
        c = Image.new('RGBA', (CELL_W, CELL_H), (0, 0, 0, 0))
        px = c.load()
        for (y, row) in enumerate(frames[k]):
            for (x, ch) in enumerate(row):
                if ch == '.':
                    continue
                col = extra.get(ch)
                if col is None:
                    col = tuple(int(round(v)) for v in pal[ch])
                px[x, y] = col + (255,)
        im.alpha_composite(c.resize((CELL_W * Z, CELL_H * Z), Image.NEAREST),
                           ((i % cols) * CELL_W * Z, (i // cols) * CELL_H * Z))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--height', type=int, default=28, help='立ち姿が枠 24×32 に占める高さ')
    ap.add_argument('--dry', action='store_true', help='Doc を書き換えず確認用 PNG だけ出す')
    args = ap.parse_args()

    (frames, pal, scale) = build(args.height)
    preview(frames, pal, os.path.join(DEBUG, 'girl_import.png'))
    print(f'倍率 {scale:.2f} / コマ {len(frames)} → debug/girl_import.png')
    if args.dry:
        return
    doc = json.load(open(SPRITE))
    doc['legend'].update({'+': 'hairDeep', '*': 'hairShine', '_': 'shoeShade'})
    doc['sprites']['girl']['frames'] = frames
    json.dump(doc, open(SPRITE, 'w'), ensure_ascii=False, indent=1)
    print('assets/kaidan.sprite.json の girl を差し替えた')


if __name__ == '__main__':
    sys.exit(main())
