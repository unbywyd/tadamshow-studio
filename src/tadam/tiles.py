"""TILES of a big picture (docs/master-mode-tz.md 8): a location's ring is 15360 px wide — more than a browser's
texture holds, and some 60 MB to download. Next to such a picture lie its tiles, columns TILE px wide (WebP), each
with BLEED px of its neighbours on both sides (taken round the ring: no seam where two tiles meet, nor where the ring
closes), and `<stem>.tiles.json`:

    {"width": 15360, "height": 2560, "source": {"bytes": .., "mtime_ns": .., "sha256": ..},
     "tiles": [{"file": "ring.t0.webp", "x": 0, "w": 2048, "left": 8}, ...]}

`x`, `w`: the part of the picture the tile shows; `left`: where that part starts in the tile's own image. The engine
(stage.gd `_tiles_of`) draws the tiles when they are there and never opens the big picture. Made once, again only
when the picture changes."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path

TILE = 2048          # px of the picture in one tile
BLEED = 8            # px of each neighbour kept on both sides (linear filtering and the first mipmaps reach that far)
WIDE = 4096          # pictures wider than this get tiles
QUALITY = 90         # WebP


def manifest_path(picture: Path) -> Path:
    return picture.with_name(picture.stem + ".tiles.json")


def _sha(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def _fresh(picture: Path, m: Path) -> bool:
    """The tiles next to the picture are its own: same size and time (or, the time changed, the same content)."""
    try:
        d = json.loads(m.read_text(encoding="utf-8"))
        src, st = d["source"], picture.stat()
        if not all((picture.parent / t["file"]).is_file() for t in d["tiles"]):
            return False
        if src["bytes"] == st.st_size and src["mtime_ns"] == st.st_mtime_ns:
            return True
        if src["bytes"] == st.st_size and src["sha256"] == _sha(picture):
            d["source"]["mtime_ns"] = st.st_mtime_ns           # (copied or touched: the same picture)
            m.write_bytes((json.dumps(d, ensure_ascii=False, indent=1) + "\n").encode("utf-8"))
            return True
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return False


def ensure(picture: Path | str) -> Path | None:
    """The tiles of a picture wider than WIDE, made if missing or stale; their manifest, or None (no tiles needed)."""
    from PIL import Image
    picture = Path(picture)
    if os.environ.get("TADAM_NO_TILES"):           # (a check against the whole picture: no tiles made)
        return None
    if not picture.is_file() or picture.suffix.lower() not in (".png", ".jpg", ".jpeg", ".webp"):
        return None
    try:
        with Image.open(picture) as im:
            w, h = im.size
    except OSError:
        return None
    if w <= WIDE:
        return None
    m = manifest_path(picture)
    if m.is_file() and _fresh(picture, m):
        return m
    with Image.open(picture) as im:
        im.load()
        img = im.convert("RGBA" if ("A" in im.getbands() or "transparency" in im.info) else "RGB")
    for old in picture.parent.glob(picture.stem + ".t*.webp"):
        old.unlink()
    tiles = []
    for i, x in enumerate(range(0, w, TILE)):
        tw = min(TILE, w - x)
        tile = Image.new(img.mode, (tw + 2 * BLEED, h))
        # the part and its neighbours, round the ring (a long street's ends: the far end's pixels, never shown)
        left_src = (x - BLEED) % w
        tile.paste(img.crop((left_src, 0, left_src + BLEED, h)), (0, 0))
        tile.paste(img.crop((x, 0, x + tw, h)), (BLEED, 0))
        right_src = (x + tw) % w
        tile.paste(img.crop((right_src, 0, right_src + BLEED, h)), (BLEED + tw, 0))
        name = f"{picture.stem}.t{i}.webp"
        tile.save(picture.parent / name, "WEBP", quality=QUALITY, method=4)
        tiles.append({"file": name, "x": x, "w": tw, "left": BLEED})
    st = picture.stat()
    d = {"width": w, "height": h, "source": {"bytes": st.st_size, "mtime_ns": st.st_mtime_ns, "sha256": _sha(picture)},
         "tiles": tiles}
    tmp = m.with_suffix(".tmp")
    tmp.write_bytes((json.dumps(d, ensure_ascii=False, indent=1) + "\n").encode("utf-8"))
    os.replace(tmp, m)
    return m
