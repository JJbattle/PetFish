#!/usr/bin/env python3
"""Repack hunmer/aboutme-pets WebP spritesheets into compact PNG grids.

The upstream spritesheets are huge (640x360 frames in an 8-column grid, up to
5120x16200 pixels) and carry a lot of transparent margin.  Godot textures must
stay well under GPU limits, so this script:

  1. decodes each per-action WebP spritesheet,
  2. slices it into frames (row-major grid from the action metadata),
  3. crops every frame to the union alpha bounding box (+padding),
  4. repacks the cropped frames into a near-square grid, downscaling only as
     much as needed so the packed atlas fits MAX_DIM,
  5. writes one compact PNG per action plus a Godot-friendly manifest.

Usage:
    python -I tools/process_pet_sprites.py [pack] [src_root] [out_root]

Defaults: pack=dsh1, src_root=tools/_debug/aboutme-pets, out_root=game/assets/pets
"""
import json
import math
import os
import sys

from PIL import Image

MAX_DIM = 4096
ALPHA_THRESHOLD = 8
PAD = 4


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def slice_frames(sheet: Image.Image, fw, fh, columns, frame_count):
    frames = []
    for i in range(frame_count):
        col = i % columns
        row = i // columns
        box = (col * fw, row * fh, col * fw + fw, row * fh + fh)
        frames.append(sheet.crop(box))
    return frames


def union_bbox(frames):
    """Union of per-frame alpha bounding boxes, padded and clipped."""
    lo_x = lo_y = 1 << 30
    hi_x = hi_y = -1
    for fr in frames:
        a = fr.getchannel("A")
        b = a.getbbox()  # bbox of non-zero alpha
        if b is None:
            continue
        lo_x = min(lo_x, b[0])
        lo_y = min(lo_y, b[1])
        hi_x = max(hi_x, b[2])
        hi_y = max(hi_y, b[3])
    if hi_x < 0:
        return None
    lo_x = max(0, lo_x - PAD)
    lo_y = max(0, lo_y - PAD)
    hi_x = min(frames[0].width, hi_x + PAD)
    hi_y = min(frames[0].height, hi_y + PAD)
    return (lo_x, lo_y, hi_x, hi_y)


def choose_layout(n, bw, bh, max_dim):
    """Return (columns, rows, sw, sh) fitting n frames in max_dim.

    `sw`,`sh` are floored and aspect-preserving so the packed atlas never
    exceeds max_dim (flooring can only shrink it) and stays undistorted.
    """
    best_c, best_scale = 1, 0.0
    for c in range(1, n + 1):
        r = math.ceil(n / c)
        s = min(max_dim / (c * bw), max_dim / (r * bh))
        if s > best_scale:
            best_scale, best_c = s, c
    scale = min(1.0, best_scale)
    c = best_c
    r = math.ceil(n / c)
    sw = max(1, int(bw * scale))
    sh = max(1, int(sw * bh / bw))
    return c, r, sw, sh


def process_action(action, src_dir, out_sprites_dir):
    sid = action["id"]
    src_webp = action["sources"]["webp"]
    src_path = os.path.join(src_dir, src_webp)
    if not os.path.exists(src_path):
        return None  # not downloaded yet; caller re-runs

    meta = action["spritesheet"]
    fw, fh = meta["frameWidth"], meta["frameHeight"]
    columns = meta["columns"]
    count = meta["frameCount"]

    sheet = Image.open(src_path).convert("RGBA")
    frames = slice_frames(sheet, fw, fh, columns, count)
    bbox = union_bbox(frames)
    if bbox is None:
        return {"id": sid, "error": "empty (no opaque pixels)"}
    lo_x, lo_y, hi_x, hi_y = bbox
    cropped = [fr.crop(bbox) for fr in frames]
    bw, bh = hi_x - lo_x, hi_y - lo_y

    c, r, sw, sh = choose_layout(count, bw, bh, MAX_DIM)
    downscale = sw / bw

    atlas = Image.new("RGBA", (c * sw, r * sh), (0, 0, 0, 0))
    for i, fr in enumerate(cropped):
        if downscale < 1.0:
            fr = fr.resize((sw, sh), Image.LANCZOS)
        x = (i % c) * sw
        y = (i // c) * sh
        atlas.paste(fr, (x, y))

    webp_name = f"{sid}.webp"
    atlas.save(os.path.join(out_sprites_dir, webp_name), "WEBP",
               quality=90, method=4)

    entry = {
        "webp": webp_name,
        "frameW": sw,
        "frameH": sh,
        "columns": c,
        "rows": r,
        "frameCount": count,
        "fps": meta.get("fps", 12),
        "category": action.get("category", ""),
        "facing": action.get("facing", "left"),
        "cropBox": [lo_x, lo_y, hi_x, hi_y],
        "cropW": bw,
        "cropH": bh,
    }
    if "moving" in action:
        entry["moving"] = action["moving"]
    return {"id": sid, "entry": entry}


def main():
    pack = sys.argv[1] if len(sys.argv) > 1 else "dsh1"
    src_root = sys.argv[2] if len(sys.argv) > 2 else "tools/_debug/aboutme-pets"
    out_root = sys.argv[3] if len(sys.argv) > 3 else "game/assets/pets"

    src_dir = os.path.join(src_root, "pets", pack)
    out_dir = os.path.join(out_root, pack)
    out_sprites = os.path.join(out_dir, "sprites")
    os.makedirs(out_sprites, exist_ok=True)

    actions = load_json(os.path.join(src_dir, "actions.json"))
    manifest = load_json(os.path.join(src_dir, "manifest.json"))

    # Process idle + walk first so the mascot's active states are ready to test
    # before the full 167-action batch finishes.
    idle_id = manifest.get("idleAnimationId")
    walk_id = (manifest.get("movement") or {}).get("leftAnimationId")
    def _key(a):
        aid = a["id"]
        return 0 if aid == idle_id else (1 if aid == walk_id else 2)

    animations = {}
    errors = []
    done = 0
    skipped = 0
    total = len(actions["animations"])
    ordered = sorted(actions["animations"], key=_key)

    def _write_manifest():
        out_manifest = {
            "pack": pack,
            "name": manifest.get("name", pack),
            "canvasWidth": manifest.get("canvasWidth"),
            "canvasHeight": manifest.get("canvasHeight"),
            "idle": manifest.get("idleAnimationId"),
            "walk": (manifest.get("movement") or {}).get("leftAnimationId"),
            "drag": (manifest.get("movement") or {}).get("dragAnimationId"),
            "speed": (manifest.get("movement") or {}).get("speed", 40),
            "fps": 12,
            "animations": animations,
        }
        with open(os.path.join(out_dir, "manifest.json"), "w",
                  encoding="utf-8") as f:
            json.dump(out_manifest, f, ensure_ascii=False, indent=1)

    for action in ordered:
        res = process_action(action, src_dir, out_sprites)
        if res is None:
            skipped += 1
            continue
        if "error" in res:
            errors.append((action["id"], res["error"]))
            continue
        animations[res["id"]] = res["entry"]
        done += 1
        _write_manifest()  # keep manifest current so partial output is usable
        if done % 20 == 0:
            print(f"  processed {done}/{total} skipped={skipped} "
                  f"errors={len(errors)}", flush=True)

    # Preserve attribution alongside the repacked assets.
    for notice in ["NOTICE.txt", "LICENSE-assets.txt", "LICENSE-code.txt",
                   "BATCH-source.txt"]:
        p = os.path.join(src_dir, notice)
        if os.path.exists(p):
            with open(p, encoding="utf-8", errors="replace") as fin:
                with open(os.path.join(out_dir, notice), "w", encoding="utf-8") as fo:
                    fo.write(fin.read())

    print(f"\nDone: {done} actions repacked, {skipped} skipped (missing), "
          f"{len(errors)} errors", flush=True)
    for sid, err in errors[:40]:
        print(f"  ERROR {sid}: {err}", flush=True)


if __name__ == "__main__":
    main()
