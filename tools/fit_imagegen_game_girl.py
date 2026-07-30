#!/usr/bin/env python3
"""低情報量で生成した女の子をゲーム実寸24×32・12色へ整える。"""

from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier/mv-front-example/imagegen-game-girl-transparent-v1.png"
OUTPUT = ROOT / "atelier/mv-front-example/imagegen-game-girl-24x32-v1.png"
PREVIEW = ROOT / "debug/atelier/imagegen-game-girl-24x32-v1-12x.png"


def main() -> None:
    source = Image.open(SOURCE).convert("RGBA")
    box = source.getchannel("A").getbbox()
    if box is None:
        raise ValueError("generated image has no opaque subject")

    # ツクール2000の24×32枠内で、左右1px・上0px・下1pxを余白として残す。
    subject = source.crop(box).resize((22, 31), Image.Resampling.NEAREST)
    matte = Image.new("RGB", subject.size, (40, 15, 31))
    matte.paste(subject.convert("RGB"), mask=subject.getchannel("A"))
    indexed = matte.quantize(colors=12, method=Image.Quantize.MEDIANCUT,
                             dither=Image.Dither.NONE).convert("RGBA")
    indexed.putalpha(subject.getchannel("A").point(lambda value: 255 if value >= 128 else 0))

    canvas = Image.new("RGBA", (24, 32), (0, 0, 0, 0))
    canvas.alpha_composite(indexed, (1, 0))
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(OUTPUT)
    canvas.resize((288, 384), Image.Resampling.NEAREST).save(PREVIEW)


if __name__ == "__main__":
    main()
