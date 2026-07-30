#!/usr/bin/env python3
"""立ち絵を基準に、ドット絵工房式の歩行候補と確認 GIF を作る。

採用中の素材は直接変更しない。assets/chars.sprite.json を読み、
atelier/girl-dotkobo-walk.sprite.json に候補を出す。
"""

from __future__ import annotations

import json
import subprocess
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets" / "chars.sprite.json"
PALETTE = ROOT / "assets" / "kaidan.palette.json"
OUTPUT = ROOT / "atelier" / "girl-dotkobo-walk.sprite.json"
PREVIEW_DIR = ROOT / "debug" / "atelier"
WIDTH = 24
HEIGHT = 32
SCALE = 8
BG = (10, 9, 14)


def shift_down(frame: list[str]) -> list[str]:
    """キャラ全体を1px下げる。最下段が切れるのは参考手順どおり。"""
    return ["." * WIDTH, *frame[:-1]]


def rebuild_walk(standing: list[str], posed: list[str]) -> list[str]:
    """下げた立ち絵へ、動かした手足の周辺だけを戻す。

    現行素材の歩行差分は y=18 以降に閉じている。全体を1px下げたあと、
    y=19 以降だけ既存ポーズから移植すれば、頭・首・胴は1枚の立ち絵と
    同じ配列のまま動き、手足の左右差だけが残る。
    """
    base = shift_down(standing)
    limbs = shift_down(posed)
    return [base[y] if y < 19 else limbs[y] for y in range(HEIGHT)]


def rgb_palette(doc: dict, palette: dict) -> dict[str, tuple[int, int, int]]:
    colors: dict[str, tuple[int, int, int]] = {".": BG}
    for glyph, meaning in doc["legend"].items():
        rgb = palette[meaning]["rgb"]
        colors[glyph] = tuple(round(component * 255) for component in rgb)
    return colors


def write_ppm(path: Path, frames: dict[str, list[str]], colors: dict[str, tuple[int, int, int]],
              suffix: str, beat: str) -> None:
    directions = ("down", "left", "right", "up")
    out_width = WIDTH * SCALE * len(directions)
    out_height = HEIGHT * SCALE
    pixels = bytearray(out_width * out_height * 3)
    for column, direction in enumerate(directions):
        frame = frames[f"{direction}{beat}{suffix}"]
        for y, row in enumerate(frame):
            for x, glyph in enumerate(row):
                color = colors[glyph]
                for sy in range(SCALE):
                    start = ((y * SCALE + sy) * out_width + column * WIDTH * SCALE + x * SCALE) * 3
                    pixels[start:start + SCALE * 3] = bytes(color) * SCALE
    path.write_bytes(f"P6\n{out_width} {out_height}\n255\n".encode() + pixels)


def make_gif(doc: dict, suffix: str, name: str) -> None:
    palette = json.loads(PALETTE.read_text())
    colors = rgb_palette(doc, palette)
    frames = doc["sprites"]["girl"]["frames"]
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="girl-dotkobo-") as tmp_name:
        tmp = Path(tmp_name)
        # 立ち→左足→立ち→右足。各コマを2枚ずつ置き、約0.24秒見せる。
        for index, beat in enumerate(("1", "1", "0", "0", "1", "1", "2", "2")):
            write_ppm(tmp / f"{index:02d}.ppm", frames, colors, suffix, beat)
        subprocess.run(
            [
                "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
                "-framerate", "8.333333", "-i", str(tmp / "%02d.ppm"),
                "-filter_complex",
                "split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse=dither=none",
                "-loop", "0", str(PREVIEW_DIR / name),
            ],
            check=True,
        )


def main() -> None:
    doc = json.loads(SOURCE.read_text())
    girl = doc["sprites"]["girl"]
    frames = girl["frames"]
    for direction in ("down", "left", "right", "up"):
        for suffix in ("", "t"):
            standing = frames[f"{direction}1{suffix}"]
            for beat in ("0", "2"):
                key = f"{direction}{beat}{suffix}"
                frames[key] = rebuild_walk(standing, frames[key])

    doc["note"] = (
        "ドット絵。既存の地形・家具・小物を保持した主人公歩行の採用候補。"
        "女の子はRPGツクール2000規格24×32・3コマ×4方向。"
        "歩行0/2は立ち1を1px下げ、手足の周辺だけを差し替えるドット絵工房式。"
        "lying・wake0..2と立ち絵の造形は変更しない。"
    )
    girl["note"] = (
        "0=左足、1=立ち、2=右足、末尾tは懐中電灯所持。再生順は1→0→1→2。"
        "0/2は立ち絵を全体に1px下げ、y=19以降の手足だけを動かした。"
        "頭・首・髪・胴のドットを描き直さず、歩行時のちらつきを抑える。"
    )
    OUTPUT.write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")
    make_gif(doc, "", "girl-dotkobo-walk.gif")
    make_gif(doc, "t", "girl-dotkobo-walk-torch.gif")
    print(OUTPUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
