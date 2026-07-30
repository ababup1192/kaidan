#!/usr/bin/env python3
"""選定済み24x32静止画から、接続を保証した歩行アニメ3案を機械生成する。"""

from __future__ import annotations

import json
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from build_hero_compression_lab import PALETTE, PAL, NAMES, nearest_labels


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "atelier" / "hero-rm2000-animation-candidates"
DEBUG = ROOT / "debug" / "atelier"
FRONT = ROOT / "atelier" / "hero-rm2000-nearest-ten" / "10-w19-xp4-y0.png"
SIDE = ROOT / "atelier" / "hero-rm2000-pose-candidates" / "side-hybrid.png"
SIT = ROOT / "atelier" / "hero-rm2000-pose-candidates" / "sit-skirt-b.png"
LYING = ROOT / "atelier" / "hero-rm2000-final10" / "lying.png"
ACTIVE_DOC = ROOT / "assets" / "chars.sprite.json"
ADOPT_DOC = ROOT / "atelier" / "kaidan-a-site-exact.sprite.json"
W, H = 24, 32
EMPTY = -1
INK = NAMES.index("ink")
SKIN = NAMES.index("skin")
SKIN_SHADE = NAMES.index("skinShade")
WHITE = NAMES.index("white")
WHITE_SHADE = NAMES.index("whiteShade")
ACCENT = NAMES.index("accent")
SHOE = NAMES.index("shoe")
SHOE_LIGHT = NAMES.index("shoeLight")
SHOE_SHADE = NAMES.index("shoeShade")
GAME_GLYPHS = ["e", "+", "h", "*", "s", "S", "k", "e", "E",
               "W", "D", "D", "b", "r", "_"]


def labels_of(path: Path) -> np.ndarray:
    rgba = np.asarray(Image.open(path).convert("RGBA"), dtype=np.uint8)
    labels = nearest_labels(rgba[..., :3]).astype(np.int16)
    labels[rgba[..., 3] == 0] = EMPTY
    return labels


def image_of(labels: np.ndarray) -> Image.Image:
    rgba = np.zeros((H, W, 4), dtype=np.uint8)
    mask = labels != EMPTY
    rgba[mask, :3] = PAL[labels[mask]]
    rgba[mask, 3] = 255
    return Image.fromarray(rgba, "RGBA")


def shifted(base: np.ndarray, dx: int = 0, dy: int = 0) -> np.ndarray:
    out = np.full_like(base, EMPTY)
    for y in range(H):
        for x in range(W):
            if base[y, x] == EMPTY:
                continue
            nx, ny = x + dx, y + dy
            if 0 <= nx < W and 0 <= ny < H:
                out[ny, nx] = base[y, x]
    return out


def shift_upper(base: np.ndarray, dx: int) -> np.ndarray:
    """脚を接地させたまま頭・胴・スカートだけを1px重心側へ送る。"""
    if dx == 0:
        return base.copy()
    out = base.copy()
    region = base[:26].copy()
    out[:26] = EMPTY
    for y in range(26):
        for x in range(W):
            if region[y, x] == EMPTY:
                continue
            nx = x + dx
            if 0 <= nx < W:
                out[y, nx] = region[y, x]
    return out


def dilate(mask: np.ndarray) -> np.ndarray:
    out = mask.copy()
    out[1:] |= mask[:-1]
    out[:-1] |= mask[1:]
    out[:, 1:] |= mask[:, :-1]
    out[:, :-1] |= mask[:, 1:]
    return out


def line_mask(points: list[tuple[int, int]], width: int = 1) -> np.ndarray:
    image = Image.new("1", (W, H), 0)
    ImageDraw.Draw(image).line(points, fill=1, width=width, joint="curve")
    return np.asarray(image, dtype=bool)


def paint_limb(out: np.ndarray, points: list[tuple[int, int]], color: int) -> None:
    fill = line_mask(points, 1)
    outline = dilate(fill)
    out[outline] = INK
    out[fill] = color


def paint_arm(out: np.ndarray, points: list[tuple[int, int]], color: int) -> None:
    """1px芯＋外周1px。手だけ2pxにして低解像度でも腕と読ませる。"""
    fill = line_mask(points, 1).copy()
    hand_x, hand_y = points[-1]
    fill[hand_y, hand_x] = True
    second_x = hand_x - 1 if hand_x > points[-2][0] else hand_x + 1
    if 0 <= second_x < W:
        fill[hand_y, second_x] = True
    outline = dilate(fill)
    out[outline] = INK
    out[fill] = color


def paint_shoe(out: np.ndarray, x0: int, x1: int, y: int,
               color: int, facing_left: bool) -> None:
    mask = np.zeros((H, W), dtype=bool)
    mask[max(0, y - 1):min(H, y + 1), max(0, x0):min(W, x1)] = True
    if facing_left and x0 > 0:
        mask[y, x0 - 1] = True
    if not facing_left and x1 < W:
        mask[y, x1] = True
    outline = dilate(mask)
    out[outline] = INK
    out[mask] = color
    # 1pxのつやは動いても消えない靴の記号。
    hx = x0 if facing_left else max(x0, x1 - 1)
    if 0 <= y - 1 < H and 0 <= hx < W:
        out[y - 1, hx] = SHOE_LIGHT if color == SHOE else color


def clear_lower(out: np.ndarray) -> None:
    out[26:, 4:20] = EMPTY


def clear_arm_from_skin(out: np.ndarray, box: tuple[int, int, int, int]) -> None:
    x0, y0, x1, y1 = box
    skin = np.zeros((H, W), dtype=bool)
    skin[y0:y1, x0:x1] = np.isin(out[y0:y1, x0:x1], (SKIN, SKIN_SHADE))
    erase = dilate(skin)
    scope = np.zeros((H, W), dtype=bool)
    scope[y0:y1, x0:x1] = True
    out[erase & scope] = EMPTY


def front_walk(base: np.ndarray, phase: int, arm_amp: int,
               stride: int, lean: int) -> np.ndarray:
    if phase == 1:
        return base.copy()
    sign = -1 if phase == 0 else 1
    # 解説どおり踏み出しコマは全身を1px下げる。
    out = shifted(base, dy=1)
    upper_dx = sign * lean
    out = shift_upper(out, upper_dx)

    # 元の小さな手を輪郭ごと消し、肩につながる2本の腕として再描画する。
    clear_arm_from_skin(out, (3, 18, 9, 24))
    clear_arm_from_skin(out, (14, 18, 20, 24))
    left_joint = (6 + upper_dx, 18)
    right_joint = (15 + upper_dx, 18)
    left_end = (6 + upper_dx, 20 + (arm_amp if sign > 0 else 0))
    right_end = (15 + upper_dx, 20 + (arm_amp if sign < 0 else 0))
    paint_limb(out, [left_joint, left_end], SKIN)
    paint_limb(out, [right_joint, right_end], SKIN_SHADE)

    clear_lower(out)
    left_hip = (9 + upper_dx, 25)
    right_hip = (12 + upper_dx, 25)
    if sign < 0:
        # 左足を左下へ、右足を奥へ引く。
        paint_limb(out, [right_hip, (12, 28)], SKIN_SHADE)
        paint_shoe(out, 11, 14, 30, SHOE_SHADE, False)
        paint_limb(out, [left_hip, (8 - stride, 28)], SKIN)
        paint_shoe(out, 7 - stride, 10 - stride, 30, SHOE, True)
    else:
        paint_limb(out, [left_hip, (9, 28)], SKIN_SHADE)
        paint_shoe(out, 7, 10, 30, SHOE_SHADE, True)
        paint_limb(out, [right_hip, (13 + stride, 28)], SKIN)
        paint_shoe(out, 13 + stride, 16 + stride, 30, SHOE, False)
    return out


def side_walk(base: np.ndarray, phase: int, arm_amp: int,
              stride: int, lean: int) -> np.ndarray:
    if phase == 1:
        return base.copy()
    sign = -1 if phase == 0 else 1
    out = shifted(base, dy=1)
    upper_dx = sign * lean
    out = shift_upper(out, upper_dx)

    # 近い腕と奥の腕を肩から逆方向へ振る。奥側は一段暗い。
    # 元の腕を服の影へ戻してから、近い腕だけを独立した輪郭で描く。
    # 横24pxでは奥腕まで全面表示するとV字のノイズになるため、奥腕は胴に隠す。
    x0, y0, x1, y1 = (8, 17, 17, 24)
    old_skin = np.zeros((H, W), dtype=bool)
    old_skin[y0:y1, x0:x1] = np.isin(out[y0:y1, x0:x1], (SKIN, SKIN_SHADE))
    repair = dilate(old_skin)
    scope = np.zeros((H, W), dtype=bool)
    scope[y0:y1, x0:x1] = True
    out[repair & scope] = WHITE_SHADE
    shoulder = (11 + upper_dx, 18)
    near_end_x = 11 + upper_dx - sign * arm_amp
    near_elbow = (11 + upper_dx - sign, 19)
    # 近い腕は最前面。肩から手まで連続した濃い輪郭を持つ。
    paint_arm(out, [shoulder, near_elbow, (near_end_x, 22)], SKIN)

    clear_lower(out)
    near_hip = (10 + upper_dx, 25)
    far_hip = (12 + upper_dx, 25)
    if sign < 0:
        paint_limb(out, [far_hip, (13 + stride, 28)], SKIN_SHADE)
        paint_shoe(out, 13 + stride, 16 + stride, 30, SHOE_SHADE, False)
        paint_limb(out, [near_hip, (8 - stride, 28)], SKIN)
        paint_shoe(out, 7 - stride, 10 - stride, 30, SHOE, True)
    else:
        paint_limb(out, [far_hip, (8 - stride, 28)], SKIN_SHADE)
        paint_shoe(out, 7 - stride, 10 - stride, 30, SHOE_SHADE, True)
        paint_limb(out, [near_hip, (13 + stride, 28)], SKIN)
        paint_shoe(out, 13 + stride, 16 + stride, 30, SHOE, False)
    return out


def back_of(front: np.ndarray) -> np.ndarray:
    out = front.copy()
    for y in range(7, 16):
        for x in range(3, 21):
            if out[y, x] in (SKIN, SKIN_SHADE, NAMES.index("blush"),
                              NAMES.index("eye"), NAMES.index("eyeLight")):
                out[y, x] = NAMES.index("hair")
    return out


def mirror(image: np.ndarray) -> np.ndarray:
    return np.fliplr(image).copy()


def shift_head(sit: np.ndarray, dx: int) -> np.ndarray:
    out = sit.copy()
    head = sit[8:19].copy()
    out[8:19] = EMPTY
    for y in range(head.shape[0]):
        for x in range(W):
            if head[y, x] == EMPTY:
                continue
            nx = x + dx
            if 0 <= nx < W:
                out[8 + y, nx] = head[y, x]
    # 首元は肌色2pxで必ず胴へ接続し、にじみではなく回転軸として見せる。
    out[18, 11:13] = SKIN_SHADE
    return out


def component_count(image: np.ndarray) -> int:
    mask = image != EMPTY
    seen = np.zeros_like(mask)
    count = 0
    for y in range(H):
        for x in range(W):
            if not mask[y, x] or seen[y, x]:
                continue
            count += 1
            todo = deque([(y, x)])
            seen[y, x] = True
            while todo:
                yy, xx = todo.popleft()
                for ny, nx in ((yy - 1, xx), (yy + 1, xx),
                               (yy, xx - 1), (yy, xx + 1)):
                    if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        todo.append((ny, nx))
    return count


def save_review_gif(path: Path, frames: dict[str, np.ndarray]) -> None:
    order = [("down1", "left1", "wake0"), ("down0", "left0", "wake1"),
             ("down1", "left1", "wake0"), ("down2", "left2", "wake2")]
    scale = 14
    panel_w, panel_h = W * scale, H * scale
    images = []
    for names in order:
        canvas = Image.new("RGBA", (panel_w * 3, panel_h), (103, 131, 132, 255))
        for col, name in enumerate(names):
            sprite = image_of(frames[name]).resize((panel_w, panel_h), Image.Resampling.NEAREST)
            canvas.alpha_composite(sprite, (col * panel_w, 0))
        images.append(canvas.convert("P", palette=Image.Palette.ADAPTIVE))
    images[0].save(path, save_all=True, append_images=images[1:],
                   duration=[150, 150, 150, 150], loop=0, disposal=2)


def make_contact(variants: dict[str, dict[str, np.ndarray]]) -> None:
    names = ["down0", "down1", "down2", "left0", "left1", "left2"]
    scale = 10
    label_h = 24
    cell_w, cell_h = W * scale, H * scale + label_h
    sheet = Image.new("RGBA", (cell_w * 6, cell_h * 3), (103, 131, 132, 255))
    draw = ImageDraw.Draw(sheet)
    for row, (variant, frames) in enumerate(variants.items()):
        draw.text((6, row * cell_h + 6), variant.upper(), fill=(255, 248, 225, 255))
        for col, name in enumerate(names):
            sprite = image_of(frames[name]).resize((W * scale, H * scale), Image.Resampling.NEAREST)
            sheet.alpha_composite(sprite, (col * cell_w, row * cell_h + label_h))
    sheet.save(DEBUG / "hero-rm2000-animation-candidates-contact.png")


def rows(image: np.ndarray) -> list[str]:
    glyphs = "0123456789ABCDE"
    return ["".join("." if int(v) == EMPTY else glyphs[int(v)] for v in row)
            for row in image]


def game_rows(image: np.ndarray) -> list[str]:
    return ["".join("." if int(v) == EMPTY else GAME_GLYPHS[int(v)] for v in row)
            for row in image]


def torch_overlay(base_rows: list[str], old_rows: list[str]) -> list[str]:
    grid = [list(row) for row in base_rows]
    for y in range(H):
        for x in range(W):
            if old_rows[y][x] in "tTn":
                grid[y][x] = old_rows[y][x]
    return ["".join(row) for row in grid]


def write_adoption_candidate(frames: dict[str, np.ndarray]) -> None:
    """現行の家具類を保持し、girlだけA案へ差し替えたswap用Docを作る。"""
    active = json.loads(ACTIVE_DOC.read_text(encoding="utf-8"))
    old_frames = active["sprites"]["girl"]["frames"]
    new_frames = {name: game_rows(image) for name, image in frames.items()}
    for direction in ("down", "left", "right", "up"):
        for phase in (0, 1, 2):
            name = f"{direction}{phase}"
            new_frames[f"{name}t"] = torch_overlay(new_frames[name], old_frames[f"{name}t"])
    active["note"] = (
        "主人公はRPGツクール2000規格24×32・3コマ×4方向。"
        "A案（ドット工房準拠）を採用し、踏み出しで全身を1px沈める。"
    )
    active["sprites"]["girl"]["note"] = (
        "10番nearest正面、C顔+B体の横向き、扇型の女の子座り、既存の倒れを採用。"
        "歩行A案は立ち→左足→立ち→右足。腕は肩から手まで輪郭を閉じ、全コマ1連結成分を検査済み。"
    )
    active["sprites"]["girl"]["frames"] = new_frames
    ADOPT_DOC.write_text(json.dumps(active, ensure_ascii=False, indent=1) + "\n",
                         encoding="utf-8")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    DEBUG.mkdir(parents=True, exist_ok=True)
    front = labels_of(FRONT)
    side = labels_of(SIDE)
    back = back_of(front)
    sit = labels_of(SIT)
    lying = labels_of(LYING)
    settings = {
        "a_site_exact": {"arm": 1, "stride": 0, "lean": 0,
                         "note": "解説準拠。全身1px沈み、腕振りと歩幅は最小。"},
        "b_natural": {"arm": 2, "stride": 1, "lean": 0,
                      "note": "沈み1px、腕と歩幅を1pxだけ広げる。"},
        "c_body_sway": {"arm": 2, "stride": 1, "lean": 1,
                        "note": "Bに加え、上半身を接地足側へ1px揺らす。"},
    }
    variants: dict[str, dict[str, np.ndarray]] = {}
    for variant, setting in settings.items():
        frames: dict[str, np.ndarray] = {}
        for phase in (0, 1, 2):
            frames[f"down{phase}"] = front_walk(front, phase, setting["arm"],
                                                 setting["stride"], setting["lean"])
            frames[f"up{phase}"] = front_walk(back, phase, setting["arm"],
                                               setting["stride"], setting["lean"])
            frames[f"left{phase}"] = side_walk(side, phase, setting["arm"],
                                                setting["stride"], setting["lean"])
            frames[f"right{phase}"] = mirror(frames[f"left{phase}"])
        frames["lying"] = lying
        frames["wake0"] = sit
        frames["wake1"] = shift_head(sit, -1)
        frames["wake2"] = shift_head(sit, 1)

        target = OUT / variant
        target.mkdir(parents=True, exist_ok=True)
        for name, image in frames.items():
            image_of(image).save(target / f"{name}.png")
        save_review_gif(DEBUG / f"hero-rm2000-{variant}-review.gif", frames)
        variants[variant] = frames

    # 手・足を含め、各コマの本体が分離していないことを機械検査する。
    disconnected = {f"{variant}/{name}": component_count(image)
                    for variant, frames in variants.items()
                    for name, image in frames.items()
                    if component_count(image) != 1}
    if disconnected:
        raise RuntimeError(f"detached sprite components: {disconnected}")

    glyphs = "0123456789ABCDE"
    doc = {
        "version": 1,
        "note": "選定済み静止画から機械生成した24x32歩行3案。全コマ1連結成分を検査済み。",
        "entityId": "kaidan.hero.animation-candidates.v1",
        "palette": {name: {"rgb": [round(v / 255, 8) for v in rgb]}
                    for name, rgb in PALETTE.items()},
        "legend": {glyphs[n]: name for n, name in enumerate(NAMES)},
        "sprites": {
            variant: {"note": settings[variant]["note"], "anchor": {"x": 0, "y": 0},
                      "frames": {name: rows(image) for name, image in frames.items()}}
            for variant, frames in variants.items()
        },
    }
    (OUT / "kaidan-animation-candidates.sprite.json").write_text(
        json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    make_contact(variants)
    write_adoption_candidate(variants["a_site_exact"])


if __name__ == "__main__":
    main()
