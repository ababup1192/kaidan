#!/usr/bin/env python3
"""選定済みhero-v5素材をcharsスロットへswap採用する。"""

from __future__ import annotations

import argparse
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
ACTIVE = ROOT / "assets/chars.sprite.json"
ARCHIVE = ROOT / "atelier/archive"
CANDIDATE = ROOT / "atelier/kaidan-hero-v5-selected.sprite.json"
FRONT = ROOT / "atelier/hero-v5-selected-front-walk-v2/hero-v5-selected-front-walk-v2.sprite.json"
SIDE = ROOT / "atelier/hero-v5-selected-side-walk-v3/hero-v5-selected-side-walk-v3.sprite.json"
REST = ROOT / "atelier/hero-v5-selected-rest-poses-v1/hero-v5-selected-rest-poses-v1.sprite.json"


ALIASES = {
    "eye": "ink",
    "white": "dressLight",
    "whiteShade": "dressShade",
    "accent": "dressShade",
    "shoeLight": "shoe",
}


def read(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def selected_frames(path: Path) -> tuple[dict[str, list[str]], dict[str, str]]:
    doc = read(path)
    legend = doc["legend"]
    return doc["sprites"]["selected"]["frames"], legend


def convert_rows(rows: list[str], source_legend: dict[str, str], target_legend: dict[str, str]) -> list[str]:
    target_by_name = {name: glyph for glyph, name in target_legend.items()}
    converted = []
    for row in rows:
        out = []
        for glyph in row:
            if glyph == ".":
                out.append(".")
                continue
            name = ALIASES.get(source_legend[glyph], source_legend[glyph])
            if name not in target_by_name:
                raise KeyError(f"active legend has no semantic color: {name}")
            out.append(target_by_name[name])
        converted.append("".join(out))
    if len(converted) != 32 or any(len(row) != 24 for row in converted):
        raise ValueError("hero frame must be 24x32")
    return converted


def mirror(rows: list[str]) -> list[str]:
    return [row[::-1] for row in rows]


def torch_overlay(base: list[str], old: list[str]) -> list[str]:
    result = [list(row) for row in base]
    for y in range(32):
        for x in range(24):
            if old[y][x] in "tTn":
                result[y][x] = old[y][x]
    return ["".join(row) for row in result]


def build_candidate() -> dict:
    active = read(ACTIVE)
    if active.get("entityId") != "kaidan.chars":
        raise ValueError("assets/chars.sprite.json is not the kaidan.chars slot")

    old = active["sprites"]["girl"]["frames"]
    target_legend = active["legend"]
    front, front_legend = selected_frames(FRONT)
    side, side_legend = selected_frames(SIDE)
    rest, rest_legend = selected_frames(REST)

    frames = dict(old)
    for phase in range(3):
        frames[f"down{phase}"] = convert_rows(front[f"front{phase}"], front_legend, target_legend)
        frames[f"left{phase}"] = convert_rows(side[f"side{phase}"], side_legend, target_legend)
        frames[f"right{phase}"] = mirror(frames[f"left{phase}"])

    sitting = convert_rows(rest["wake0"], rest_legend, target_legend)
    frames["wake0"] = sitting
    frames["wake1"] = sitting
    frames["wake2"] = sitting
    frames["lying"] = convert_rows(rest["lying"], rest_legend, target_legend)

    # 懐中電灯コマは新しい本体へ、旧コマの道具3色だけを重ねる。
    for direction in ("down", "left", "right", "up"):
        for phase in range(3):
            name = f"{direction}{phase}"
            torch_name = f"{name}t"
            frames[torch_name] = torch_overlay(frames[name], old[torch_name])

    active["note"] = (
        "キャラクターのドット絵（女の子24×32・3コマ×4方向、人魂）。"
        "主人公の正面・横歩行、座り静止画、縦19pxの倒れをhero-v5選定素材へ更新。"
    )
    active["sprites"]["girl"]["note"] = (
        "hero-v5選定版。正面と横は立ち→片足→立ち→反対足、上下動1px。"
        "wake0/1/2は同一静止画、lyingは閉じ目で高さ19px。後ろ向きは既存を保持。"
    )
    active["sprites"]["girl"]["frames"] = frames
    return active


def next_archive() -> Path:
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    version = 1
    while (ARCHIVE / f"chars.v{version}.sprite.json").exists():
        version += 1
    return ARCHIVE / f"chars.v{version}.sprite.json"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true", help="候補をcharsスロットへswapする")
    args = parser.parse_args()

    candidate = build_candidate()
    CANDIDATE.write_text(json.dumps(candidate, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    if not args.apply:
        print(CANDIDATE)
        return

    archive = next_archive()
    archive.write_text(ACTIVE.read_text(encoding="utf-8"), encoding="utf-8")
    ACTIVE.write_text(CANDIDATE.read_text(encoding="utf-8"), encoding="utf-8")
    CANDIDATE.unlink()
    print(f"archived={archive}")
    print(f"adopted={ACTIVE}")


if __name__ == "__main__":
    main()
