"""The hero SEATED, drawn by the engine: heroes/<slug>/puppet/seated.png (sent with the puppet).

The site's studio draws every hero on its stage from one picture, the portrait — a hero seated on a bench was drawn
standing in front of it, and a squeezed standing picture only confused (the owner, 16.12: «картинка сжимается…
генерировать для героев отдельный сидячий вид?»). So the engine draws the hero seated, as the film shows it: the same
puppet and the same sitting action, on an invisible seat about as high as a chair. Free: no painting, nothing paid.

Two engine runs, a few seconds each: standing (how tall the figure is), then seated. Each is drawn on black and on
white; the difference of the two gives the true see-through (no light or dark rim round the figure), and the engine's
soft ground shadow (black, at most ~0.3 seen) is dropped.

seated.png: transparent, AS TALL AS THE STANDING FIGURE (the empty top included), the seated feet at its bottom, the
body in the middle across: the studio draws it in the box of the standing picture, same height, its own width. The
rig's fingerprint is kept in the picture (a PNG text "rig"): a puppet cut again makes it stale (`tadam hero check`
makes it again).
"""
from __future__ import annotations

import shutil
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image
from PIL.PngImagePlugin import PngInfo

from tadam import engine, render
from tadam.actions import rig_sha
from tadam.engine import EngineError
from tadam.jsonfile import write_json

FILE = "seated.png"
SIZE = (720, 1280)          # the run's picture (9:16); the figure about 900 px tall
FLOOR = 0.9                 # the floor line, a share of the picture's height
HEIGHT = 0.55               # the hero's height in the scene (as a scene's actors have it)
SEAT = 0.16                 # the invisible seat's top over the floor, a share of the standing figure's height (a chair)
SHOT_AT = 1.5               # seconds into the shot: settled


def state(pdir: Path) -> str:
    """'missing' | 'stale' (the puppet was cut again since) | 'ok'."""
    f = Path(pdir) / FILE
    if not f.is_file():
        return "missing"
    try:
        with Image.open(f) as im:
            made_on = im.text.get("rig") if hasattr(im, "text") else None
        return "ok" if made_on == rig_sha(Path(pdir)) else "stale"
    except (OSError, ValueError):
        return "stale"


def matte(on_black: np.ndarray, on_white: np.ndarray) -> np.ndarray:
    """RGBA (0..1) of a figure drawn on black and on white (pure: tests feed it arrays). The ground shadow goes."""
    b = on_black.astype(np.float32) / 255
    w = on_white.astype(np.float32) / 255
    a = np.clip(1 - (w - b).mean(axis=2), 0, 1)
    a = np.where((a < 0.4) & (b.max(axis=2) < 0.08), 0, a)     # (the soft shadow on the ground)
    rgb = np.where(a[..., None] > 1e-3, np.clip(b / np.maximum(a[..., None], 1e-3), 0, 1), 0)
    return np.dstack([rgb, a])


def bounds(alpha: np.ndarray, at_least: float) -> tuple[int, int, int, int]:
    ys, xs = np.nonzero(alpha > at_least)
    if not len(xs):
        raise EngineError("the engine drew no hero")
    return int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())


def cut(stand: np.ndarray, seated: np.ndarray) -> np.ndarray:
    """The seated figure in a box as tall as the standing one, its feet at the bottom, centred where the standing
    figure's middle is (pure)."""
    x0, y0, x1, y1 = bounds(stand[..., 3], 0.5)
    X0, _, X1, Y1 = bounds(seated[..., 3], 0.05)
    mid = (x0 + x1) / 2
    half = max(mid - X0, X1 - mid) + 2
    left, right = int(max(0, mid - half)), int(min(seated.shape[1], mid + half + 1))
    bottom = Y1 + 1
    top = bottom - (y1 - y0 + 1)
    out = np.zeros((bottom - top, right - left, 4), np.float32)
    src_top = max(top, 0)
    out[src_top - top:, :] = seated[src_top:bottom, left:right]
    return out


def make(pdir: Path, log=print, timeout: float = 300, standing: Path | None = None) -> Path:
    """Draw the hero seated; write <pdir>/seated.png. Raises EngineError when the engine cannot.
    `standing`: the standing shot (drawn anyway, to measure the figure) is kept there too, cropped to the figure: the
    picture of the hero as the stage shows it (the master's «Герои» shows it after a hero is made)."""
    pdir = Path(pdir).resolve()
    if not (pdir / "rig.json").is_file():
        raise EngineError(f"{pdir} has no puppet yet")
    engine.ensure_imported()
    tmp = Path(tempfile.mkdtemp(prefix="tadam-seated-"))
    try:
        for name, c in (("black", (0, 0, 0)), ("white", (255, 255, 255))):
            Image.new("RGB", SIZE, c).save(tmp / f"bg_{name}.png")
        Image.new("RGBA", (16, 16), (0, 0, 0, 0)).save(tmp / "none.png")

        def scene(name: str, bg: str, seat_top: float | None) -> Path:
            d = tmp / name
            d.mkdir()
            s = {"format": "9:16", "background": (tmp / f"bg_{bg}.png").as_posix(), "floor": FLOOR, "vignette": 0,
                 "world": "picture", "walk": "front", "faces": "board", "sfx": False, "parallax": False,
                 "clip_loop": False, "seconds": 2.0,
                 "actors": [{"id": "h", "x": 0.5, "depth": 0, "puppet": pdir.as_posix(), "height": HEIGHT}],
                 "script": [{"camera": "wide", "zoom": 1, "x": 0.5, "y": 0.5, "at": 0, "time": 0}]}
            if seat_top is not None:            # (an invisible thing to sit on: the stage seats the hero at once)
                s["pieces"] = [{"id": "seat", "image": (tmp / "none.png").as_posix(), "base": FLOOR, "seat": 0.0,
                                "bias": -1, "rect": [0.3, seat_top, 0.4, FLOOR - seat_top]}]
                s["actors"][0]["sit"] = "seat"
            write_json(d / "scene.json", s, indent=1)
            return d

        def draw(tag: str, seat_top: float | None) -> np.ndarray:
            outs = [tmp / f"{tag}_black.png", tmp / f"{tag}_white.png"]
            shots = [scene(f"{tag}_{bg}", bg, seat_top) for bg in ("black", "white")]
            pl = {"mode": "snap", "fps": 30, "size": list(SIZE), "start": 0, "audio": "", "audio_from": 0.0,
                  "fonts": {"text": render.TEXT_FONT.as_posix(), "italic": render.ITALIC_FONT.as_posix(),
                            "mono": render.MONO_FONT.as_posix()},
                  "shots": [{"id": f"s{i}", "scene": d.as_posix(), "seconds": 2.0, "frames": 60, "card": None,
                             "subs": [], "start": 2.0 * i, "remark": None, "lines_from": 0} for i, d in enumerate(shots)],
                  "snaps": [{"shot": i, "frame": render.snap_frame(SHOT_AT), "out": o.as_posix()}
                            for i, o in enumerate(outs)]}
            f = tmp / f"{tag}.json"
            write_json(f, pl, indent=None)
            said = render._go(render.command(engine.godot(), "snap", f, SIZE,
                                             prefix=render.display_prefix("snap", size=SIZE)), timeout)
            if not all(o.is_file() for o in outs):
                raise EngineError("the engine did not draw the hero:\n" + render._tail(said))
            pics = []
            for o in outs:
                with Image.open(o) as im:
                    pics.append(np.asarray(im.convert("RGB").resize(SIZE, Image.LANCZOS) if im.size != SIZE else im.convert("RGB")))
            return matte(pics[0], pics[1])

        stand = draw("stand", None)
        if standing is not None:
            x0, y0, x1, y1 = bounds(stand[..., 3], 0.05)
            crop = stand[max(0, y0 - 8):y1 + 9, max(0, x0 - 8):x1 + 9]
            Image.fromarray((crop * 255).round().astype(np.uint8), "RGBA").save(standing, optimize=True)
        _, y0, _, y1 = bounds(stand[..., 3], 0.5)
        full = (y1 - y0 + 1) / SIZE[1]
        seated = draw("seat", FLOOR - SEAT * full)
        pic = cut(stand, seated)
        info = PngInfo()
        info.add_text("rig", rig_sha(pdir))
        Image.fromarray((pic * 255).round().astype(np.uint8), "RGBA").save(pdir / FILE, pnginfo=info, optimize=True)
        log(f"{pdir.parent.name}: {FILE} drawn by the engine ({pic.shape[1]}x{pic.shape[0]})")
        return pdir / FILE
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
