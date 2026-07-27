#!/usr/bin/env python
"""効果音を測る物差し。参考録音と assets/sfx/*.wav を**同じ手順で**測るためにある。

  python3 tools/sfx-measure.py assets/sfx/tick.wav          … 1 本を測る
  python3 tools/sfx-measure.py ref_tick.wav --split         … 録音を打ごとに切って測る

出る値: 帯ごとのエネルギー配分 / 純音らしさ(100〜2000Hz の 最大÷平均) /
1ms 刻み包絡の山の数と平均間隔 / 長さ / ピーク / 低群÷高群 /
頭からの時間ごとに一番強い高さ(頭は金属・あとは木、の確かめ用)。

**SfxBake.flix の gain はこの物差しから出した**: 山の位置は参考の山をそのまま使い、
重みは「参考の帯ごとの配分 ÷ 測った配分」を各山に掛けるのを 30 回繰り返して求める
（0.35 乗ずつ寄せる）。q や山を 1 本変えたら重みは引き直しになる。
比べるときは必ず立ち上がりをそろえる（realign）— 頭の無音の長さで値が 2 割動く。

numpy が要る（開発用の道具でゲームの実行には要らない）: python3 -m pip install numpy
"""
import sys, wave, math, json
import numpy as np


def load(path):
    w = wave.open(path, 'rb')
    n = w.getnframes()
    sw = w.getsampwidth()
    ch = w.getnchannels()
    sr = w.getframerate()
    raw = w.readframes(n)
    if sw == 2:
        a = np.frombuffer(raw, dtype='<i2').astype(np.float64) / 32768.0
    elif sw == 1:
        a = (np.frombuffer(raw, dtype=np.uint8).astype(np.float64) - 128) / 128.0
    else:
        raise SystemExit('unsupported width %d' % sw)
    if ch > 1:
        a = a.reshape(-1, ch).mean(axis=1)
    return sr, a


def env_ms(x, sr):
    """1ms 刻みの包絡（各 1ms の最大絶対値）。"""
    hop = max(1, int(round(sr / 1000.0)))
    m = len(x) // hop
    if m == 0:
        return np.abs(x)
    return np.abs(x[:m * hop]).reshape(m, hop).max(axis=1)


def segments(x, sr, thresh_rel=0.12, min_gap_ms=60, min_len_ms=20):
    e = env_ms(x, sr)
    # 移動平均でならす（3ms）
    k = np.ones(3) / 3.0
    es = np.convolve(e, k, mode='same')
    thr = thresh_rel * es.max()
    on = es > thr
    segs = []
    i = 0
    while i < len(on):
        if on[i]:
            j = i
            last = i
            while j < len(on):
                if on[j]:
                    last = j
                elif j - last > min_gap_ms:
                    break
                j += 1
            if last - i >= min_len_ms:
                segs.append((i, last))
            i = j
        else:
            i += 1
    return [(int(a * sr / 1000), int(b * sr / 1000)) for a, b in segs]


def goertzel_mag(x, sr, freqs):
    """指定周波数の振幅（窓は Hann）。"""
    n = len(x)
    w = np.hanning(n)
    xw = x * w
    t = np.arange(n) / sr
    out = []
    for f in freqs:
        c = np.dot(xw, np.cos(2 * math.pi * f * t))
        s = np.dot(xw, np.sin(2 * math.pi * f * t))
        out.append(2.0 * math.hypot(c, s) / n)
    return np.array(out)


def tonality(x, sr):
    """純音らしさ = 100〜2000Hz を 20Hz 刻みで走査した 最大÷平均。"""
    fs = np.arange(100, 2001, 20)
    m = goertzel_mag(x, sr, fs)
    mm = m.mean()
    return (m.max() / mm) if mm > 0 else 0.0


def bands(x, sr):
    """帯ごとのエネルギー割合。**窓を掛けない** — 掛けると頭が消える。
    Hann 窓は先頭を 0 倍にするので、頭の数 ms に集まる金属の一撃がまるごと勘定から落ちる。
    立ち上がりで始まり無音で終わる短い音なので、窓なしで漏れは出ない
    （切り出しを数百サンプルずらしても値は ±0.001 しか動かない）。
    注意: この下の tonality / low_over_high / spec_peaks は goertzel_mag 経由で
    全長 Hann を掛けている（スペクトルの形を見る道具なので尾を重く見る）。
    帯の配分とは数え方が違うので、絶対値を比べるときは同じ関数どうしで比べること。"""
    n = 1
    while n < len(x):
        n *= 2
    X = np.abs(np.fft.rfft(x, n)) ** 2
    f = np.fft.rfftfreq(n, 1.0 / sr)
    edges = [0, 120, 250, 500, 1000, 1500, 2500, 4000, sr / 2]
    tot = X.sum() or 1.0
    out = {}
    for a, b in zip(edges[:-1], edges[1:]):
        sel = (f >= a) & (f < b)
        out['%d-%d' % (a, b)] = round(float(X[sel].sum() / tot), 4)
    return out


def peaks_spectral(x, sr, lo=100, hi=2600, step=5, topn=10):
    fs = np.arange(lo, hi + 1, step)
    m = goertzel_mag(x, sr, fs)
    res = []
    for i in range(1, len(m) - 1):
        if m[i] >= m[i - 1] and m[i] > m[i + 1]:
            res.append((float(fs[i]), float(m[i])))
    res.sort(key=lambda p: -p[1])
    res = res[:topn]
    mx = max((p[1] for p in res), default=1.0) or 1.0
    return [(f, round(v / mx, 2)) for f, v in sorted(res)]


def grains(x, sr):
    """1ms 包絡の山の数と平均間隔（微小衝撃の列の粗さ）。"""
    e = env_ms(x, sr)
    if len(e) < 3:
        return 0, 0.0
    thr = 0.15 * e.max()
    idx = [i for i in range(1, len(e) - 1)
           if e[i] > thr and e[i] >= e[i - 1] and e[i] > e[i + 1]]
    if len(idx) < 2:
        return len(idx), 0.0
    d = np.diff(idx)
    return len(idx), round(float(d.mean()), 2)


def lowhigh(x, sr):
    """低群(150/265/390Hz) ÷ 高群(1465/1590/2005Hz)。"""
    m = goertzel_mag(x, sr, [150, 265, 390, 1465, 1590, 2005])
    lo = m[0] + m[1] + m[2]
    hi = m[3] + m[4] + m[5]
    return round(float(lo / hi), 3) if hi > 0 else 999.0


def head_freq(x, sr, at_ms, win_ms=8, lo=120, hi=3000):
    """一番大きい所から at_ms 後で最も強い周波数（既定は 120〜3000Hz）。"""
    t0 = int(np.argmax(np.abs(x)))
    a = t0 + int(at_ms * sr / 1000)
    b = a + int(win_ms * sr / 1000)
    if b > len(x):
        return 0.0
    seg = x[a:b]
    if np.abs(seg).max() < 1e-6:
        return 0.0
    fs = np.arange(lo, hi + 1, 10)
    m = goertzel_mag(seg, sr, fs)
    return float(fs[int(np.argmax(m))])


def attack_ms(x, sr):
    e = env_ms(x, sr)
    if len(e) == 0:
        return 0
    return int(np.argmax(e))


def tail_ms(x, sr, rel=0.1):
    """ピークの rel 倍を最後に上回る時刻（残りの長さの目安）。"""
    e = env_ms(x, sr)
    thr = rel * e.max()
    idx = np.where(e > thr)[0]
    return int(idx[-1]) if len(idx) else 0


def band_env(x, sr, f0, f1, hop_ms=4, win_ms=16):
    """帯域のエネルギー包絡（hop_ms 刻み）。"""
    hop = int(hop_ms * sr / 1000)
    win = int(win_ms * sr / 1000)
    out = []
    n = 1
    while n < win:
        n *= 2
    f = np.fft.rfftfreq(n, 1.0 / sr)
    sel = (f >= f0) & (f < f1)
    w = np.hanning(win)
    for a in range(0, max(1, len(x) - win), hop):
        seg = x[a:a + win] * w
        X = np.abs(np.fft.rfft(seg, n)) ** 2
        out.append(float(X[sel].sum()))
    return np.array(out), hop_ms


def band_ring_ms(x, sr, f0, f1, rel=0.01):
    """その帯のエネルギーが最大の rel 倍(既定 1% = 振幅で 1/10)を最後に上回る時刻。"""
    e, hop = band_env(x, sr, f0, f1)
    if len(e) == 0 or e.max() <= 0:
        return 0
    idx = np.where(e > rel * e.max())[0]
    return int(idx[-1] * hop) if len(idx) else 0


def realign(x, rel=0.15):
    """先頭の無音を落として立ち上がりに合わせる。"""
    p = np.abs(x).max()
    if p <= 0:
        return x
    idx = np.where(np.abs(x) > rel * p)[0]
    if len(idx) == 0:
        return x
    return x[max(0, idx[0] - 1):]


def describe(x, sr, label):
    n_peaks, mean_gap = grains(x, sr)
    return {
        'label': label,
        'ms': round(1000.0 * len(x) / sr, 1),
        'ms_above10pct': tail_ms(x, sr),
        'peak': round(float(np.abs(x).max()), 3),
        'attack_ms': attack_ms(x, sr),
        'tonality': round(tonality(x, sr), 1),
        'grain_peaks': n_peaks,
        'grain_gap_ms': mean_gap,
        'low_over_high': lowhigh(x, sr),
        'head_f_0ms': head_freq(x, sr, 0),
        'head_f_12ms': head_freq(x, sr, 12),
        'head_f_24ms': head_freq(x, sr, 24),
        'head_f_60ms': head_freq(x, sr, 60),
        'metal_head_f': head_freq(x, sr, 0, 10, 1200, 2700),
        'wood_ring_ms': band_ring_ms(x, sr, 200, 320),
        'metal_ring_ms': band_ring_ms(x, sr, 1400, 2200),
        'bands': bands(x, sr),
        'spec_peaks': peaks_spectral(x, sr),
    }


def main():
    args = sys.argv[1:]
    split = '--split' in args
    args = [a for a in args if not a.startswith('--')]
    path = args[0]
    sr, x = load(path)
    if split:
        segs = segments(x, sr)
        print('# %s  sr=%d  len=%.2fs  events=%d' % (path, sr, len(x) / sr, len(segs)))
        starts = [s / sr for s, _ in segs]
        if len(starts) > 1:
            d = np.diff(starts)
            print('# 間隔: mean=%.3fs min=%.3f max=%.3f' % (d.mean(), d.min(), d.max()))
        for i, (a, b) in enumerate(segs):
            pad = int(0.30 * sr)
            seg = realign(x[a:min(len(x), b + pad)])
            print(json.dumps(describe(seg, sr, '%s#%d@%.3fs' % (path.split("/")[-1], i, a / sr)), ensure_ascii=False))
    else:
        print(json.dumps(describe(realign(x), sr, path.split('/')[-1]), ensure_ascii=False))


main()
