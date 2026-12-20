"""Build compact desktop atlases without writing to the source sheets."""
from pathlib import Path
from concurrent.futures import ProcessPoolExecutor
import json
import math
from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "game/assets/pets/dsh1"
OUT = SOURCE / "desktop"


def pack(pair):
    index, entry = pair
    w, h = entry["frameW"], entry["frameH"]
    cols, count = entry["columns"], entry["frameCount"]
    x, y, right, bottom = entry["cropBox"]
    # A single canvas scale shared across actions. Keep up to 1.08x screen resolution.
    scale = min(.625, w / (right - x), h / (bottom - y))
    dw, dh = round((right - x) * scale), round((bottom - y) * scale)
    ncols = math.ceil(math.sqrt(count * dh / dw))
    rows = math.ceil(count / ncols)
    size = ncols * (dw + 2), rows * (dh + 2)
    if max(size) > 4096:
        ratio = 4020 / max(size)
        dw, dh = int(dw * ratio), int(dh * ratio)
        size = ncols * (dw + 2), rows * (dh + 2)
    assert max(size) <= 4096
    sheet = Image.new("RGBA", size)
    mask = Image.new("L", (dw, dh))
    with Image.open(SOURCE / "sprites" / entry["webp"]) as src:
        assert src.size == (cols * w, entry["rows"] * h)
        for i in range(count):
            left, top = i % cols * w, i // cols * h
            frame = src.crop((left, top, left+w, top+h)).resize((dw, dh), Image.Resampling.LANCZOS)
            mask = ImageChops.lighter(mask, frame.getchannel("A"))
            sheet.paste(frame, (i % ncols * (dw+2)+1, i // ncols * (dh+2)+1))
    assert mask.getbbox()
    name = f"{index:03}"
    path = OUT / (name + ".fish")
    # Transparent borders contain ringing after downsampling. Quantize alpha only.
    sheet.putalpha(sheet.getchannel("A").point(lambda p: round(p / 17) * 17))
    sheet.save(path, "WEBP", quality=82, method=4)
    # Max alpha per cell keeps thin props and moving limbs inside the Windows region.
    mask.reduce(3).point(lambda p: 255 if p > 3 else 0).save(OUT / (name + ".mask"), "PNG")
    with Image.open(path) as check:
        assert check.size == size and check.mode == 'RGBA'
        check.load()
    return dict(entry, file=name, frameW=dw, frameH=dh, columns=ncols, rows=rows,
                bytes=path.stat().st_size, pixels=sheet.width*sheet.height)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    data = json.loads((SOURCE / "manifest.json").read_text(encoding="utf8"))
    actions = data["animations"]
    with ProcessPoolExecutor(max_workers=4) as pool:
        packed = list(pool.map(pack, enumerate(actions.values())))
    data["animations"] = dict(zip(actions, packed))
    (OUT / "index.json").write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf8")
    print(len(packed), sum(e["bytes"] for e in packed), max(e["pixels"] for e in packed))


if __name__ == "__main__":
    main()
