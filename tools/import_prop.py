#!/usr/bin/env python3
"""支給された物の絵（拡大・ぼけあり）を 1 コマのドット絵にして、スプライト Doc に入れる。

    python3 tools/import_prop.py atelier/props/clock.png clock 20 32 --erase-hands
    python3 tools/import_prop.py … --dry     # 書き換えず debug/ に確認用 PNG だけ

キャラの取り込み（import_charset.py）と同じ手順を、1 コマの物に当てたもの。
色は legend の意味色キーへ量子化する — どの色を使うかは --keys で選ぶ
（既定は木の物：枠・木・文字盤・ガラス・墨）。

掛け時計だけの事情:
  針と振り子は **コードが時刻から描く**（View.clock）ので、絵からは針を消しておく。
  --erase-hands は文字盤の中心近くの暗い画素を文字盤の色で塗り潰す
  （目盛りは縁に近いので残る）。
"""
import argparse, glob, json, os, sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from import_charset import foreground, shrink, ROOT  # 同じ道具を使い回す
# キャラの絵と違い、物の絵は種類ごとの Doc に散っている（hall / classroom / … / items）。
# だから「その名前の物がもう居るファイル」を探して、そこへ書き戻す。

PALETTE = os.path.join(ROOT, 'assets', 'kaidan.palette.json')
SPRITE_DOCS = sorted(glob.glob(os.path.join(ROOT, 'assets', '*.sprite.json')))
# 新しい物を足すときの行き先（2 種以上の部屋で使い回す物・廊下の物はここ）。
DEFAULT_DOC = os.path.join(ROOT, 'assets', 'hall.sprite.json')
DEBUG = os.path.join(ROOT, 'debug')
# 木の物に使う意味色キー（legend の文字 → キー）。
WOOD_KEYS = ('frame frameShade wood woodLight woodShade '
             'dial canvas glass ink brass').split()


def resolved(keys):
    """色票（make palette の生成物）から、意味色キーの実色を引く。"""
    doc = json.load(open(PALETTE))
    table = doc.get('palette', doc)
    out = {}
    for k in keys:
        rgb = table[k]['rgb']
        out[k] = np.array([v * 255 for v in rgb], float)
    return out


def doc_for(name):
    """その名前の物が居るスプライト Doc のパス（居なければ既定の行き先）。"""
    for path in SPRITE_DOCS:
        if name in json.load(open(path))['sprites']:
            return path
    return DEFAULT_DOC


def chars_for(keys):
    """意味色キー → legend の文字（全 Doc に既にある割り当てを使う）。"""
    legend = {}
    for path in SPRITE_DOCS:
        legend.update(json.load(open(path))['legend'])
    back = {}
    for (ch, key) in legend.items():
        back.setdefault(key, ch)
    return {k: back[k] for k in keys}


def erase_hands(rgb, alpha, center, radius, dial):
    """文字盤の中心まわりの暗い画素を文字盤の色にする（針を消す）。"""
    (cx, cy) = center
    for y in range(rgb.shape[0]):
        for x in range(rgb.shape[1]):
            if alpha[y, x] == 0:
                continue
            if (x - cx) ** 2 + (y - cy) ** 2 > radius ** 2:
                continue
            if rgb[y, x].astype(int).sum() < 260:
                rgb[y, x] = dial


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('src')
    ap.add_argument('name', help='スプライト名（例: clock）')
    ap.add_argument('width', type=int)
    ap.add_argument('height', type=int)
    ap.add_argument('--keys', default=' '.join(WOOD_KEYS))
    ap.add_argument('--art-height', type=int, default=0,
                    help='絵をこの高さへ縮める（既定は枠の高さ）。切り出して使うときに指定する')
    ap.add_argument('--pick', type=int, default=-1,
                    help='絵が横に並んでいるとき、左から何番目を使うか（0 から）')
    ap.add_argument('--crop', default='',
                    help='縮小後の格子から切り出す範囲 x0,y0,x1,y1（端を含む）')
    ap.add_argument('--hollow', default='',
                    help='x0,x1,y0 … その列を y0 行目から下だけ空にする（重なった別の物を抜く）')
    ap.add_argument('--erase-hands', action='store_true')
    ap.add_argument('--clean-dial', action='store_true',
                    help='文字盤の内側のまだら（縮小で濁った画素）を文字盤の色でならす')
    ap.add_argument('--frame', default='idle', help='差し替えるコマの名前（既定 idle）')
    ap.add_argument('--dry', action='store_true')
    args = ap.parse_args()

    a = np.array(Image.open(args.src).convert('RGBA'))
    fg = foreground(a)
    a = a.copy()
    a[..., 3] = np.where(fg, 255, 0)
    ys = np.where(fg.any(axis=1))[0]
    if args.pick >= 0:                      # 横に並んだ絵から 1 つ選ぶ
        prof = fg.any(axis=0)
        (cols, start) = ([], None)
        for (i, v) in enumerate(prof):
            if v and start is None:
                start = i
            if not v and start is not None:
                cols.append((start, i - 1)); start = None
        if start is not None:
            cols.append((start, len(prof) - 1))
        (x0, x1) = cols[args.pick]
        fg = fg.copy()
        fg[:, :x0] = False
        fg[:, x1 + 1:] = False
        ys = np.where(fg.any(axis=1))[0]
    xs = np.where(fg.any(axis=0))[0]
    art = a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    art = art.copy()
    art[..., 3] = np.where(fg[ys.min():ys.max() + 1, xs.min():xs.max() + 1], 255, 0)
    (rgb, alpha) = shrink(art, art.shape[0] / (args.art_height or args.height))
    if args.hollow:
        (hx0, hx1, hy0) = [int(v) for v in args.hollow.split(',')]
        alpha[hy0:, hx0:hx1 + 1] = 0        # 重なって描かれた別の物を抜く
    if args.crop:
        (cx0, cy0, cx1, cy1) = [int(v) for v in args.crop.split(',')]
        rgb = rgb[cy0:cy1 + 1, cx0:cx1 + 1]
        alpha = alpha[cy0:cy1 + 1, cx0:cx1 + 1]
    # 余白を落として、枠の中で左右中央・下端そろえにする
    m = alpha > 110
    if m.any():
        ys2 = np.where(m.any(axis=1))[0]
        xs2 = np.where(m.any(axis=0))[0]
        rgb = rgb[ys2.min():ys2.max() + 1, xs2.min():xs2.max() + 1]
        alpha = alpha[ys2.min():ys2.max() + 1, xs2.min():xs2.max() + 1]

    keys = args.keys.split()
    pal = resolved(keys)
    ch = chars_for(keys)
    # 文字盤＝一番明るい面。その重心を中心とみなす（針消し・文字盤ならしの両方で使う）。
    light = (rgb.astype(int).sum(2) > 480) & (alpha > 0)
    center = (float(np.where(light)[1].mean()), float(np.where(light)[0].mean()))
    if args.erase_hands:
        erase_hands(rgb, alpha, center, rgb.shape[1] / 5.0, pal['dial'])
        print(f'  針を消した（文字盤の中心 {center[0]:.1f},{center[1]:.1f}）')

    # 枠の中で左右の中央に置く（コード側が中心を決め打ちで使うので、寄っていると針がずれる）
    ox = (args.width - rgb.shape[1]) // 2
    oy = args.height - rgb.shape[0]
    rows = []
    cols = np.array([pal[k] for k in keys])
    for y in range(args.height):
        line = []
        for x in range(args.width):
            (sy, sx) = (y - oy, x - ox)
            if not (0 <= sy < rgb.shape[0] and 0 <= sx < rgb.shape[1]) or alpha[sy, sx] < 110:
                line.append('.')
            else:
                d = ((cols - rgb[sy, sx].astype(float)) ** 2).sum(axis=1)
                line.append(ch[keys[int(d.argmin())]])
        rows.append(''.join(line))
    print(f'  置いた位置 x+{ox} y+{oy} / 絵の大きさ {rgb.shape[1]}×{rgb.shape[0]}')
    if args.clean_dial:
        # 文字盤の内側は 1 色に均す。縮小で濁った画素が木の色に落ちて、
        # 遠目に「汚れた文字盤」に見えるため（目盛りと縁の真鍮は半径の外なので残る）。
        (cx, cy) = (ox + center[0], center[1])
        r = rgb.shape[1] / 5.0 * 0.85
        dial_ch = ch['dial']
        grid = [list(r_) for r_ in rows]
        for y in range(args.height):
            for x in range(args.width):
                if grid[y][x] in ('.', dial_ch):
                    continue
                if (x - cx) ** 2 + (y - cy) ** 2 <= r ** 2:
                    grid[y][x] = dial_ch
        rows = [''.join(r_) for r_ in grid]

    os.makedirs(DEBUG, exist_ok=True)
    Z = 10
    im = Image.new('RGBA', (args.width * Z, args.height * Z), (20, 17, 24, 255))
    px = Image.new('RGBA', (args.width, args.height), (0, 0, 0, 0))
    p = px.load()
    inv = {v: k for (k, v) in ch.items()}
    for (y, row) in enumerate(rows):
        for (x, c) in enumerate(row):
            if c != '.':
                p[x, y] = tuple(int(round(v)) for v in pal[inv[c]]) + (255,)
    im.alpha_composite(px.resize((args.width * Z, args.height * Z), Image.NEAREST))
    im.save(os.path.join(DEBUG, f'{args.name}_{args.frame}_import.png'))
    print(f'{args.name}/{args.frame} {args.width}×{args.height}'
          f' → debug/{args.name}_{args.frame}_import.png')
    for r in rows:
        print('  ' + r)
    if args.dry:
        return
    target = doc_for(args.name)
    doc = json.load(open(target))
    doc['sprites'][args.name]['frames'][args.frame] = rows
    json.dump(doc, open(target, 'w'), ensure_ascii=False, indent=1)
    print(f'{os.path.relpath(target, ROOT)} の {args.name} を差し替えた')


if __name__ == '__main__':
    sys.exit(main())
