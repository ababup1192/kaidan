#!/usr/bin/env python3
"""ImageGenの透過原画を48×72・16色以内の確認用スプライトへ落とす。"""

from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "atelier/mv-front-example/imagegen-tiny-girl-transparent-v1.png"
OUTPUT = ROOT / "atelier/mv-front-example/imagegen-tiny-girl-48x72-v1.png"
PREVIEW = ROOT / "debug/atelier/imagegen-tiny-girl-48x72-v1-8x.png"


def main() -> None:
    source = Image.open(SOURCE).convert("RGBA")
    alpha = source.getchannel("A")
    box = alpha.getbbox()
    if box is None:
        raise ValueError("generated image has no opaque subject")

    subject = source.crop(box)
    subject.thumbnail((46, 70), Image.Resampling.NEAREST)

    # 透明部を暗い輪郭色で一時的に埋め、ディザなしで16色へ整理する。
    matte = Image.new("RGB", subject.size, (38, 20, 28))
    matte.paste(subject.convert("RGB"), mask=subject.getchannel("A"))
    indexed = matte.quantize(colors=16, method=Image.Quantize.MEDIANCUT,
                             dither=Image.Dither.NONE).convert("RGBA")
    indexed.putalpha(subject.getchannel("A").point(lambda value: 255 if value >= 128 else 0))

    canvas = Image.new("RGBA", (48, 72), (0, 0, 0, 0))
    x = (48 - indexed.width) // 2
    y = 71 - indexed.height
    canvas.alpha_composite(indexed, (x, y))
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(OUTPUT)
    canvas.resize((384, 576), Image.Resampling.NEAREST).save(PREVIEW)


if __name__ == "__main__":
    main()
