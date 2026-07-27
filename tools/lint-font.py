#!/usr/bin/env python3
"""画面に出す字が、それを描くフォントで本当に描けるかを検査する（make lint-font）。

なぜ要るか: フォントには「cmap に載っているのに中身が空」の字がある（教育漢字版に
常用漢字の「廊」が無い等）。エンジンは空のグリフをそのまま焼くので、画面では
**その字だけ黙って消える**。抜けたことに気付けるのは目視だけなので、機械で見張る。

字は 2 本ある（人魂と語りの毛筆 = default、女の子の手書き = girl）ので、
**その言葉を実際に描くフォントとだけ突き合わせる**。全部のフォントに全部の字を
要求すると、片方にしか出ない言葉のせいで嘘の NG が出る。

どの言葉がどのフォントで出るかは FONT_OF_KEY が持つ（実体は World.girlVoice を
付けて開く言葉 = View.talk が Fonts.Font.Girl で描く物）。女の子の言葉を足したら
ここにも欄の名前を足すこと。

見る字: assets/*.map.json と assets/kaidan.game.json の、画面に出るフィールドの文字
（note や id は出ないので数えない）。フォントは project.json の fonts[] から引く。
"""
import glob
import json
import pathlib
import sys

SKIP_KEYS = {"note", "//", "id", "kind", "to"}

# 欄の名前 → その言葉を描くフォント名（project.json の fonts[].name）。
# ここに無い欄は既定フォント（人魂と語りの毛筆）で出る。
FONT_OF_KEY = {
    "opening": "girl",  # 歩き出す前の女の子のひとりごと（kaidan.game.json）
    "reply": "girl",    # 人魂へのひとこと（*.map.json の soul.reply）
}
DEFAULT_FONT = "default"


def chars_by_font() -> dict:
    """フォント名 → {文字: どこに書いてある物か} を集める。"""
    found = {}

    def walk(value, key, origin, font):
        if isinstance(value, str):
            if key not in SKIP_KEYS:
                for ch in value:
                    found.setdefault(font, {}).setdefault(ch, set()).add(f"{origin}:{key}")
        elif isinstance(value, list):
            for item in value:
                walk(item, key, origin, font)
        elif isinstance(value, dict):
            for k, item in value.items():
                walk(item, k, origin, FONT_OF_KEY.get(k, font))

    for path in sorted(glob.glob("assets/*.map.json")) + ["assets/kaidan.game.json"]:
        walk(json.loads(pathlib.Path(path).read_text()), None, pathlib.Path(path).name,
             DEFAULT_FONT)
    return found


def main() -> int:
    try:
        from fontTools.pens.boundsPen import BoundsPen
        from fontTools.ttLib import TTFont
    except ImportError:
        print("fontTools がありません: python3 -m pip install --user fonttools", file=sys.stderr)
        return 1
    project = json.loads(pathlib.Path("project.json").read_text())
    fonts = {f["name"]: f["path"] for f in project.get("fonts", [])}
    wanted = chars_by_font()
    unknown = sorted(set(wanted) - set(fonts))
    if unknown:
        print(f"NG: project.json に無いフォント名を指している: {' '.join(unknown)}")
        return 1
    bad = 0
    checked = 0
    for name, chars in sorted(wanted.items()):
        path = fonts[name]
        font = TTFont(path, fontNumber=0, lazy=True)
        cmap = font.getBestCmap()
        glyphs = font.getGlyphSet()
        for ch, where in sorted(chars.items()):
            if ch.isspace():
                continue
            checked += 1
            if ord(ch) not in cmap:
                reason = "cmap に無い"
            else:
                pen = BoundsPen(glyphs)
                glyphs[cmap[ord(ch)]].draw(pen)
                reason = "中身が空" if pen.bounds is None else None
            if reason:
                bad += 1
                print(f"{name}({path}): '{ch}' が{reason} ← {' '.join(sorted(where))}")
    if bad:
        print(f"NG: {bad} 字が画面で消える（別の字に書き換えるか、その字を持つフォントにする）")
        return 1
    print(f"OK: 画面に出る字はすべて描ける（{checked} 字 / フォント {len(wanted)} 本）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
