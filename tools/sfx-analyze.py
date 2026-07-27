#!/usr/bin/env python3
"""録音素材を分析して、エンジンが音を「構築」するための記述（assets/kaidan.sfx.json）を作る。

方式（バンド・ボコーダ分析再合成）:
  録音を対数間隔の 64 バンド（biquad バンドパス。Flix 側と同じ式）に割り、
  バンドごとの音量の時間曲線（1.45ms 刻みの折れ線）を測る。これが記述のすべて。
  再合成はエンジンの計算だけ: 決定的なハッシュ雑音 → 同じ biquad → 折れ線を乗算 → 合算。
  波形サンプルは持たない。持つのは「どの高さが・いつ・どれだけ鳴るか」の曲線だけ。

なぜこの方式か（統計合わせ合成の反省）:
  帯 8 本などの統計を合わせても、耳が聴く「帯の中のスペクトル形状」と「包絡の揺れ方」は
  無相関のままだった。この方式は後者 2 つが直接パラメータに写る。合格ラインは
  「本物の別の打どうしの相関」（帯内 0.1〜0.4・変調 0.3〜0.96）— それを超えたら
  この物差しでは本物のばらつきと区別できない。

使い方: /opt/homebrew/bin/python3 tools/sfx-analyze.py   （numpy 要・ffmpeg 要）
  → assets/kaidan.sfx.json と、聴き比べ用の debug/sfx-resynth/*.wav を書く。
"""
import json
import pathlib
import struct
import subprocess
import sys

import numpy as np

SR = 22050
HOP = 32                 # 包絡の刻み（1.45ms。軋みの粒 300 回/秒まで写る）
NBANDS = 64              # 70〜9500Hz を対数間隔で（250-500Hz に約 9 本 = 実測の山の間隔に足りる）
SRC = pathlib.Path("assets/sfx/source")
OUT_JSON = pathlib.Path("assets/kaidan.sfx.json")
OUT_DEMO = pathlib.Path("debug/sfx-resynth")

# (名前, 原本, 開始秒, 長さ秒, 出したいピーク)
# 足音 = 軋む床の速い型と遅い型 / 時計 = 低い金属(tick)と高い金属(tock)の打。
CUTS = [
    ("step1", "軋む床.mp3", 4.79, 0.26, 0.34),
    ("step2", "軋む床.mp3", 2.01, 0.36, 0.40),
    ("tick", "Pendulum_Clock-Hardware02-01(Tick).mp3", 2.08, 0.36, 0.20),
    ("tock", "Pendulum_Clock-Hardware02-01(Tick).mp3", 0.08, 0.36, 0.20),
]


def decode(path):
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(SR),
         "-f", "s16le", "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, dtype='<i2').astype(float) / 32768.0


def band_table():
    """バンドの中心と Q（隣と半分ずつ重なる程度の広さ）。Flix 側はこの表を JSON から読む。"""
    edges = np.geomspace(70.0, 9500.0, NBANDS + 1)
    return [(float(np.sqrt(lo * hi)), float(np.sqrt(lo * hi) / (hi - lo)))
            for lo, hi in zip(edges[:-1], edges[1:])]


def biquad_bp(x, f0, q):
    """2 次のバンドパス（RBJ 型）。Flix の再合成器と同じ係数式にしてある。"""
    w0 = 2 * np.pi * f0 / SR
    al = np.sin(w0) / (2 * q)
    a0 = 1 + al
    b0, b2 = al / a0, -al / a0
    a1, a2 = -2 * np.cos(w0) / a0, (1 - al) / a0
    y = np.zeros(len(x))
    x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x):
        y0 = b0 * v + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, v
        y2, y1 = y1, y0
        y[i] = y0
    return y


def hash_noise(n, seed):
    """決定的な整数ハッシュ雑音（Flix 側の実装と一致させる必要は無い —
    包絡は雑音の列に依らず RMS で決まる。デモ用）。"""
    idx = np.arange(n) + seed * 1000003
    h = (idx * 374761393 + 668265263) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h & 0xFFFF) / 32768.0 - 1.0


def analyze(x):
    n_frames = len(x) // HOP
    bands = []
    for f0, q in band_table():
        b = biquad_bp(x, f0, q)
        env = np.sqrt(np.mean(
            b[: n_frames * HOP].reshape(n_frames, HOP) ** 2, axis=1))
        bands.append(env)
    return np.array(bands)


def resynth(envs, n, seed=7):
    out = np.zeros(n)
    for k, (f0, q) in enumerate(band_table()):
        b = biquad_bp(hash_noise(n, seed + k), f0, q)
        b /= np.sqrt(np.mean(b ** 2)) + 1e-12
        env = np.repeat(envs[k], HOP)[:n]
        env = np.pad(env, (0, n - len(env)), mode='edge')
        out += b * env
    return out


def save_wav(p, x):
    x = np.clip(x, -1, 1)
    import wave
    with wave.open(str(p), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype('<i2').tobytes())


def main():
    OUT_DEMO.mkdir(parents=True, exist_ok=True)
    decoded = {}
    sounds = {}
    for name, src, start, dur, peak in CUTS:
        if src not in decoded:
            decoded[src] = decode(SRC / src)
        x = decoded[src][int(start * SR): int((start + dur) * SR)]
        envs = analyze(x)
        # 記述を小さく: 各バンドを最大 1 に正規化して 3 桁で量子化、鳴らないバンドは落とす。
        entries = []
        for (f0, q), env in zip(band_table(), envs):
            g = float(env.max())
            if g < 1e-4:
                continue
            entries.append({
                "freq": round(f0, 1), "q": round(q, 2), "gain": round(g, 6),
                "env": [round(float(v / g), 3) for v in env],
            })
        sounds[name] = {"peak": peak, "bands": entries}
        # デモ（Python 再合成。Flix 版の答え合わせにも使う）
        y = resynth(envs, len(x))
        y *= peak / (np.abs(y).max() + 1e-12)
        save_wav(OUT_DEMO / f"{name}.resynth.wav", y)
        save_wav(OUT_DEMO / f"{name}.reference.wav", x)
        print(f"{name}: バンド {len(entries)}/{NBANDS} 本・フレーム {envs.shape[1]}")
    doc = {
        "version": 1,
        "note": ("録音素材の分析で得た『音の記述』（バンドごとの音量の時間曲線）。"
                 "生成物（tools/sfx-analyze.py）— 手で直さず、素材か切り出し秒数を変えて作り直す。"
                 "エンジンはこの曲線から音を計算で構築する（波形サンプルは持たない）。"),
        "sampleRate": SR, "hop": HOP,
        "sounds": sounds,
    }
    OUT_JSON.write_text(json.dumps(doc, ensure_ascii=False) + "\n")
    print(f"wrote {OUT_JSON} ({OUT_JSON.stat().st_size // 1024}KB) と {OUT_DEMO}/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
