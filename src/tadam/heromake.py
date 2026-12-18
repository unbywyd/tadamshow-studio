"""A NEW HERO FROM A PATTERN (the owner, 17.12): the person picks a pattern (a black-and-white scheme: the whole figure on
the left, the same figure taken apart on the right), says in words who the hero is, and the hero is drawn and cut by
itself. Nobody attaches a picture: we send the pattern and the world's style picture.

    patterns()                      the patterns (data/hero-patterns/<id>/scheme.png + pattern.json)
    style_picture(root)             the world's style: media/hero-style.png, else the first hero's portrait
    make(root, pattern, about, ...) draw (Gemini, ~$0.05) → cut → heroes/<slug>/ in the world folder
    resize(root, slug, height, width) after it is made: taller/shorter (hero.json) and wider/narrower (cut again)
    invent_name(root, about)        DeepSeek reads who the hero is (~$0.0003): a name for the world when none is given
                                    (else the first words), and whether a long top hangs over the trousers

The drawing: Nano Banana 3 keeps the scheme's layout (GPT does not: it moves the legs, drops the pelvis). The models keep
painting a sleeve as a tube (an ellipse at its end), a skirt's waist as an opening, a long neck: the cut closes the ends,
closes the waist and shortens the neck itself, whatever the drawing (see the functions). The background is not
transparent (the Gemini endpoint ignores it): it is keyed out by its colour from the corners.
"""
from __future__ import annotations

import base64
import json
import threading
import os
import re
import shutil
import time
import urllib.request
from pathlib import Path

import cv2
import numpy as np

from tadam.jsonfile import write_json
from tadam.puppet import cut_skin

PATTERNS = Path(__file__).resolve().parent / "data" / "hero-patterns"
MODEL = "gemini-nano-banana-3"
PRICE_USD = 0.05
# the pieces' box of a rig's template (1024x1536 sheet): the drawing's pieces are fitted into it
TEMPLATE_BOXES = {"humanoid-a-skirt-knee": (40, 27, 915, 1273), "humanoid-a": (132, 32, 893, 1499)}
WIDTHS = (0.8, 1.25)                   # how much narrower / wider than drawn a hero can be made


class HeroMakeError(Exception):
    pass


PREVIEW = "standing.png"      # the assembled puppet, standing, drawn by the engine (seated.make keeps it)


def _hips(pdir: Path) -> None:
    """The depth rules of a made hero. The thighs UNDER the pelvis, always (the owner, 17.12: thighs over it, tried on a wolf and a fox, looked wrong;
    the pelvis's lower edge covers the hip joints like a puppet's socket): the rig template's own z, in rig.json."""
    rig = json.loads((pdir / "rig.json").read_text(encoding="utf-8"))
    base = cut_skin.rigkit.load_rig(rig["rig"].split("@")[0])["parts"]
    for n in ("thigh_l", "thigh_r"):
        if n in rig["parts"]:
            rig["parts"][n]["z"] = base[n].get("z", 20)
    # the head IN FRONT of the chest, as most heroes look right (the owner, 18.12: a moose, a pig); or the neck UNDER
    # the collar (meta.json "neck": "under" - the owner, 17.12: «шея должна быть сзади под воротником», a thin man in a
    # shirt): the head with its neck is one piece, so the whole head goes just under the chest
    ps = rig["parts"]
    mf = pdir / "meta.json"
    meta = json.loads(mf.read_text(encoding="utf-8")) if mf.is_file() else {}
    if "head" in ps and "chest" in ps:
        if meta.get("neck", "over") == "over":
            ps["head"]["z"] = max(base.get("head", {}).get("z", 50), ps["chest"]["z"] + 2)
        else:
            ps["head"]["z"] = ps["chest"]["z"] - 2
    _gloves_into(pdir, rig)
    write_json(pdir / "rig.json", rig, indent=1)


GLOVES = ("black", "skin", "sleeve")    # the gloves' colour (engine/puppet.gd _glove_tint): as drawn, the hand's, the arm's
NECKS = ("over", "under")               # the head in front of the chest (the default) or the neck under the collar


def _gloves_into(pdir: Path, rig: dict) -> None:
    """The gloves' colour the hero was given (meta.json "gloves") into its rig ("gloves_colour", what the engine reads);
    black, the default, is left out."""
    mf = pdir / "meta.json"
    meta = json.loads(mf.read_text(encoding="utf-8")) if mf.is_file() else {}
    g = meta.get("gloves")
    if g in GLOVES and g != "black":
        rig["gloves_colour"] = g
    else:
        rig.pop("gloves_colour", None)


def _pictures(pdir: Path, log) -> None:
    """The puppet as the stage shows it: standing.png (the preview) and seated.png (the studio's seated picture), one
    engine run. No engine here: the master shows the drawing instead. A hero drawn as pieces only has no whole figure
    to show: its portrait (the site's picture of the hero) is the puppet standing, else its drawing."""
    from tadam import seated
    try:
        seated.make(pdir, log=log, standing=pdir / PREVIEW)
    except Exception as e:            # (EngineError, no Godot: the hero is made all the same)
        log(f"no engine picture: {e}")
    if not (pdir / "portrait.png").is_file():
        src = pdir / PREVIEW if (pdir / PREVIEW).is_file() else pdir / "drawing.png"
        if src.is_file():
            frame_portrait(src, pdir / "portrait.png")


PAPER = (248, 244, 234)     # the paper of the world's first painted portraits


def frame_portrait(src: Path, dst: Path) -> None:
    """The site's picture of a hero framed like the first painted ones: 1024x1536 paper, the whole figure standing in
    it with thin margins. A figure cut tight (a tall narrow picture) would be blown up to its head by the cards, which
    fill their box by width."""
    im = cv2.imdecode(np.fromfile(str(src), np.uint8), cv2.IMREAD_UNCHANGED)
    if im is None:
        raise HeroMakeError(f"not a picture: {src.name}")
    if im.ndim == 2:
        im = cv2.cvtColor(im, cv2.COLOR_GRAY2BGR)
    if im.shape[2] == 3:
        im = alpha_of(np.dstack([cv2.cvtColor(im, cv2.COLOR_BGR2RGB), np.full(im.shape[:2], 255, np.uint8)]))
    else:
        im = cv2.cvtColor(im, cv2.COLOR_BGRA2RGBA)
    ys, xs = np.nonzero(im[..., 3] > 20)
    if not len(xs):
        raise HeroMakeError(f"an empty picture: {src.name}")
    fig = im[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    W, H, top, bottom = 1024, 1536, 30, 1500
    k = min((bottom - top) / fig.shape[0], W * 0.9 / fig.shape[1])
    fig = cv2.resize(fig, (max(1, round(fig.shape[1] * k)), max(1, round(fig.shape[0] * k))), interpolation=cv2.INTER_AREA)
    out = np.empty((H, W, 3), np.float32)
    out[:] = PAPER
    x, y = (W - fig.shape[1]) // 2, bottom - fig.shape[0]
    a = fig[..., 3:4].astype(np.float32) / 255
    box = out[y:y + fig.shape[0], x:x + fig.shape[1]]
    box[:] = box * (1 - a) + fig[..., :3].astype(np.float32) * a
    ok, buf = cv2.imencode(".png", cv2.cvtColor(out.round().astype(np.uint8), cv2.COLOR_RGB2BGR))
    dst.write_bytes(buf.tobytes())


# ── patterns and the style ────────────────────────────────────────────────────

def patterns() -> list[dict]:
    out = []
    for d in sorted(PATTERNS.iterdir()) if PATTERNS.is_dir() else []:
        meta = d / "pattern.json"
        if (d / "scheme.png").is_file() and meta.is_file():
            p = json.loads(meta.read_text(encoding="utf-8"))
            out.append({"id": d.name, **p})
    return sorted(out, key=lambda p: (p.get("order", 99), p["id"]))


BUILDS = ("thin", "mid", "full", "fat")     # the bodies of the patterns: худой, средний, полный, толстый
CHILD_HEIGHT = 0.78                         # a child is this share of a grown-up's height


# what is worn below the waist: trousers (the default: with nothing said the model copied the scheme's briefs),
# shorts, underwear (as the scheme), a skirt, a coat. Trousers, shorts and underwear are drawn on the body's own
# pieces; a skirt and a coat are a piece of their own (a sheet with it: <pattern>-skirt / -coat).
LOWERS = ("trousers", "shorts", "underwear", "skirt", "coat")


def choose(sex: str, lower: str = "", build: str = "mid") -> str:
    """The owner, 17.12: no pattern picker — a woman or a man, what is worn below the waist, the build from the
    description. The pattern is <w|m>-<build>[-skirt|-coat] (his sheets, data/hero-patterns)."""
    s = {"woman": "w", "man": "m"}.get(sex)
    if not s:
        raise HeroMakeError("say a woman or a man")
    lower = lower or "trousers"
    if lower not in LOWERS:
        raise HeroMakeError(f"no such clothes: {lower!r}")
    piece = lower if lower in ("skirt", "coat") else ""
    pid = f"{s}-{build if build in BUILDS else 'mid'}" + (f"-{piece}" if piece else "")
    if not (PATTERNS / pid / "pattern.json").is_file():
        raise HeroMakeError({"coat": "a coat is only for a man yet", "skirt": "a skirt is only for a woman yet"}.get(lower, f"no pattern {pid}"))
    return pid


def pattern(pid: str) -> dict:
    hit = next((p for p in patterns() if p["id"] == pid), None)
    if not hit:
        raise HeroMakeError(f"no pattern {pid!r}")
    return hit


def style_picture(root: Path, hero: str = "") -> Path:
    """The style a new hero is drawn in: a hero of the world named (its portrait), else the world's own picture, else
    the portrait of its first hero."""
    if hero:
        if not re.fullmatch(r"[a-z][a-z0-9_]{0,40}", hero) or not (root / "heroes" / hero / "puppet" / "portrait.png").is_file():
            raise HeroMakeError(f"no hero {hero!r} with a portrait to take the style from")
        return root / "heroes" / hero / "puppet" / "portrait.png"
    own = root / "media" / "hero-style.png"
    if own.is_file():
        return own
    for d in sorted((root / "heroes").iterdir()) if (root / "heroes").is_dir() else []:
        if (d / "puppet" / "portrait.png").is_file() and not d.name.startswith("_"):
            return d / "puppet" / "portrait.png"
    raise HeroMakeError("the world has no style picture (media/hero-style.png) and no hero with a portrait")


# ── the drawing ───────────────────────────────────────────────────────────────

# (the owner, 17.12: the legs hang UNDER the pelvis; a pelvis wider than both legs stuck out at the sides)
PELVIS_RULE = ("Бёдра (трусы, шорты или верх брюк) — одна плотная деталь не шире двух ног вместе: ноги крепятся ПОД "
               "ней, её нижний край лежит поверх ног.\n")


def _parts(p: dict, hat: bool) -> str:
    """The pattern's pieces; without a hat its «головной убор …» piece is left out."""
    if hat:
        return re.sub(r"\s*\(если у героя его нет[^)]*\)", "", p["parts"])
    return re.sub(r"головной убор[^,(]*(\([^)]*\))?\s*,\s*", "", p["parts"])


def _wear(lower: str, what: str) -> str:
    """The line on what is worn below the waist (LOWERS), with the owner's own words on it, if any."""
    w = f" ({what})" if what else ""
    return {
        "trousers": f"Низ — ДЛИННЫЕ ШТАНЫ{w}: пояс и верх штанов на детали трусов, штанины на деталях бёдер и голеней — "
                    "ноги до самой обуви в штанинах из той же ткани. Трусов не рисуй, отдельной детали штанов не добавляй.\n",
        "shorts": f"Низ — ШОРТЫ{w}: пояс и шорты на детали трусов, на деталях бёдер — штанины шорт из той же ткани; "
                  "голени — ноги героя (кожа, мех, носки — по описанию). Трусов не рисуй.\n",
        "underwear": f"Низ — нижнее бельё, как на схеме{w}.\n",
        "skirt": f"Юбка{w} — отдельная деталь, как на схеме; под ней на детали трусов — трусы или шорты в тон, ноги — "
                 "по описанию.\n",
        "coat": f"Низ плаща (пальто){w} — отдельная деталь, как на схеме; верх плаща — на детали майки, рукава — на "
                "деталях рук; на детали трусов и на ногах — штаны (по описанию), до обуви.\n",
    }.get(lower, "")


def pieces_prompt(p: dict, about: str, hat: bool | None = None, headwear: str = "", lower: str = "",
                  lower_about: str = "") -> str:
    """A pattern of PIECES ONLY: the text that drew the fox and the moose (17.12) — the sheet redrawn as it is, the
    hero inside the pieces' outlines; the hat's place is the headwear's piece or stays empty."""
    if hat is True:
        head = (f"Головной убор: {headwear}. Нарисуй его на месте шляпы со схемы, отдельной деталью; на самой голове "
                "его нет.\n")
    else:
        head = ("Отдельной шляпы нет: если на схеме есть шляпа отдельной деталью, её не рисуй; всё, что у героя на "
                "голове по описанию (платок, волосы, уши, рога), рисуй на самой голове.\n")
    if p.get("child"):
        head += ("Герой — РЕБЁНОК: детское лицо (большие глаза, круглые щёки, маленький нос), детская мимика и детская "
                 "одежда; детали те же по форме и месту, как на схеме.\n")
    return (
        "Первая картинка — лист деталей бумажной куклы (целой фигуры на нём нет). Нарисуй ТОЧНО такой же лист: те же "
        "детали, той же формы и размера, на тех же местах, с теми же скруглёнными концами и тем же пустым местом между "
        "деталями; ни одной детали не добавляй, не убирай и не соединяй. Вторая картинка — только образец СТИЛЯ "
        "рисования (манера, штрих, фактура, цвета, обводка); этого персонажа НЕ рисуй.\n"
        f"Герой: {about}. Лицо (морда) смотрит прямо на зрителя.\n"
        "Контуры всех деталей оставь как на схеме: одежда, мех, обувь — всё внутри них. Где на схеме одежда (майка, "
        "трусы), там одежда героя по описанию; открытые части тела — кожа, мех или шерсть героя.\n"
        f"{head}"
        f"{_wear(lower, lower_about)}"
        "Каждая деталь — плоская бумажная аппликация, видна только снаружи: без отверстий, срезов-эллипсов и изнанки. "
        "Белый фон.\n"
        "IMPORTANT: redraw the sheet exactly — the same pieces, the same shapes, sizes and places; every piece is a flat "
        "paper cut-out seen from the outside only."
    )


def prompt(p: dict, about: str, hat: bool | None = None, headwear: str = "", lower: str = "", lower_about: str = "") -> str:
    """The text that worked (17.12, the girl-cat postwoman): the scheme for the layout only, the picture for the style
    only, who the hero is, the pieces, the neck, the outside only — at the end, in Russian and once more in English.
    `hat` (the owner, 17.12: a switch «головной убор» and what is on the head): True — `headwear` on the head on the
    left and as a piece of its own beside the head on the right (cut apart, worn over a recorded face); False — the head
    bare and the scheme's hat not drawn; None — as the description says."""
    if p.get("layout") == "pieces":
        return pieces_prompt(p, about, hat, headwear, lower, lower_about)
    if hat is True:
        head = (f"Головной убор: {headwear}. Слева он на голове; справа — отдельной деталью рядом с головой, как шляпа на "
                "схеме, а голова справа без него.\n")
    elif hat is False:
        head = "Головного убора нет: голова открыта и слева, и справа; шляпу со схемы не рисуй, её место оставь пустым.\n"
    else:
        head = ""
    return (
        "Первая картинка — схема: от неё бери ТОЛЬКО раскладку и формы деталей. Вторая картинка — только образец СТИЛЯ "
        "рисования (манера, штрих, фактура, цвета); этого персонажа НЕ рисуй.\n"
        f"Нарисуй нового героя: {about}. Слева целиком, справа он же, разложенный на отдельные детали, как на схеме. "
        "Это плоская кукла: шарниры не рисовать, не деревянная.\n"
        f"Детали: {_parts(p, hat is not False)}. Каждая часть отдельно, как на схеме.\n"
        f"{head}"
        f"{'' if p.get('skirt') else PELVIS_RULE}"
        "Шея — как на схеме: узкая ровная полоска примерно в треть ширины головы, с закруглённым низом; без пышного "
        "воротника и без расширения к плечам.\n"
        "Каждая деталь нарисована только С ВНЕШНЕЙ СТОРОНЫ, как вырезанная из бумаги аппликация. Концы рукавов и ног, "
        "пояс, верх и низ бёдер — закрытый закруглённый или ровный край той же ткани, как контуры на схеме. Никаких "
        "эллипсов среза, отверстий, полых труб, видимой изнанки или задней стенки пояса. Вырез ворота закрыт: под "
        "воротником шея или рубашка, а не тёмная изнанка.\n"
        "IMPORTANT: every piece is a flat paper cut-out seen from the outside only — no tube openings, no ellipses at "
        "sleeve ends, trouser ends, waistband or neckline, never show the inside of a garment. The neck is a narrow "
        "straight strip like in the scheme."
    )


def draw(scheme: Path, style: Path, text: str, key: str | None = None) -> tuple[bytes, dict]:
    replay = os.environ.get("TADAM_HERO_REPLAY")
    if replay:              # (tests: a drawing made before, after a while, instead of a paid one)
        time.sleep(6)
        return Path(replay).read_bytes(), {"model": "replay", "seconds": 6, "usd_est": 0}
    key = key or os.environ.get("GOOGLE_GEMINI_KEY")
    if not key:
        raise HeroMakeError("no GOOGLE_GEMINI_KEY: start the master with it (skey run --only GOOGLE_GEMINI_KEY -- tadam master …)")
    parts = [{"text": text}] + [{"inline_data": {"mime_type": "image/png", "data": base64.b64encode(_png(p)).decode()}} for p in (scheme, style)]
    body = {"contents": [{"role": "user", "parts": parts}],
            "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": "16:9", "imageSize": "2K"}}}
    req = urllib.request.Request(f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent",
                                 data=json.dumps(body).encode(), headers={"content-type": "application/json", "x-goog-api-key": key})
    t = time.time()
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            d = json.loads(r.read())
    except urllib.error.HTTPError as e:
        raise HeroMakeError(f"Gemini: {e.code} {e.read()[:300].decode('utf-8', 'replace')}") from None
    data = None
    for c in d.get("candidates", []):
        for part in c.get("content", {}).get("parts", []):
            blob = part.get("inline_data") or part.get("inlineData")
            if blob and not part.get("thought"):
                data = base64.b64decode(blob["data"])
    if data is None:
        raise HeroMakeError("Gemini drew nothing: " + json.dumps(d, ensure_ascii=False)[:300])
    return data, {"model": MODEL, "seconds": round(time.time() - t, 1), "usage": d.get("usageMetadata"), "usd_est": PRICE_USD}


def _png(p: Path) -> bytes:
    im = cv2.imread(str(p), cv2.IMREAD_UNCHANGED)
    if im is not None and im.ndim == 3 and im.shape[2] == 4:          # a portrait on transparency: on paper
        a = im[..., 3:4] / 255.0
        im = (im[..., :3] * a + 245 * (1 - a)).astype(np.uint8)
    ok, buf = cv2.imencode(".png", im)
    return buf.tobytes() if ok else p.read_bytes()


# ── the cut ───────────────────────────────────────────────────────────────────

def alpha_of(rgba, lo=30, hi=450):      # hi: ink on paper is ~600 away; a grey step between them is a mix of both
    """The background gone: a real alpha if there is one, else the flat paper keyed out by its corner colour. The edge is
    SOFT: in a thin band next to the paper the alpha follows how far a pixel is from the paper colour, and the paper is
    taken out of its colour (no white fringe). Nothing inside is eaten (the owner, 17.12: the old hard key, grown into
    the piece, ate the ink outline and light fur — torn edges)."""
    if (rgba[..., 3] < 10).mean() > 0.2:
        return rgba
    rgb = rgba[..., :3].astype(np.float32)
    c = np.median(np.concatenate([rgb[:8, :8].reshape(-1, 3), rgb[-8:, -8:].reshape(-1, 3)]), 0)
    diff = np.abs(rgb - c).sum(2)
    paper = diff < lo
    n, lab = cv2.connectedComponents(paper.astype(np.uint8))
    edge = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
    paper = np.isin(lab, list(edge))
    band = cv2.dilate(paper.astype(np.uint8), np.ones((5, 5), np.uint8)).astype(bool) & ~paper
    a = np.ones(diff.shape, np.float32)
    a[paper] = 0.0
    a[band] = np.clip((diff[band] - lo) / (hi - lo), 0.0, 1.0)
    soft = band & (a > 0)
    col = rgb.copy()
    col[soft] = np.clip((rgb[soft] - (1 - a[soft])[:, None] * c) / a[soft][:, None], 0, 255)
    out = rgba.copy()
    out[..., :3] = col.astype(np.uint8)
    out[..., 3] = (a * 255).round().astype(np.uint8)
    return out



def _components(sheet, min_area=0):
    a = (sheet[..., 3] > 20).astype(np.uint8)
    n, lab, st, cen = cv2.connectedComponentsWithStats(a)
    return [i for i in range(1, n) if st[i][4] > min_area], lab, st, cen


def _head(sheet):
    ids, lab, st, _ = _components(sheet, 3000)
    i = min((j for j in ids if 300 < st[j][0] + st[j][2] / 2 < 724), key=lambda j: st[j][1])
    return i, lab, st


def put_hat(sheet, hat, k=0.55):
    """The hat painted onto the head piece as the whole figure wears it: about half the head's width, at its top."""
    out = sheet.copy()
    i, lab, st = _head(sheet)
    hx, hy, hw, hh, _ = st[i]
    w2 = max(1, int(hw * k))
    h2 = max(1, int(hat.shape[0] * w2 / hat.shape[1]))
    hat2 = cv2.resize(hat, (w2, h2), interpolation=cv2.INTER_AREA)
    px, py = hx + (hw - w2) // 2, max(0, hy + int(0.02 * hh))
    reg = out[py:py + h2, px:px + w2].astype(float)
    al = hat2[..., 3:4] / 255.0
    reg[..., :3] = reg[..., :3] * (1 - al) + hat2[..., :3] * al
    reg[..., 3] = np.maximum(reg[..., 3], hat2[..., 3])
    out[py:py + h2, px:px + w2] = reg.astype(np.uint8)
    return out


def _template_box(rig: str):
    if rig in TEMPLATE_BOXES:
        return TEMPLATE_BOXES[rig]
    a = cv2.imread(str(Path(__file__).resolve().parent / "data" / "rigs" / rig / "template.png"), cv2.IMREAD_UNCHANGED)
    if a is None:
        raise HeroMakeError(f"no template for the rig {rig!r}")
    m = a[..., :3].min(-1) < 240 if a.shape[2] == 3 else (a[..., 3] > 20) & (a[..., :3].min(-1) < 240)
    ys, xs = np.nonzero(m)
    return int(xs.min()) + 2, int(ys.min()) + 2, int(xs.max()) - 2, int(ys.max()) - 2


def _stretch(sheet, rig: str, w: float, mid: float, log):
    """Wider or narrower: every piece moves away from (or towards) the middle as if the whole sheet were stretched
    (the gaps between the pieces stay), and the body, the arms and the legs get `w` times their width; the head, the
    hands and the feet keep theirs (a squeezed face or shoe looks broken, and a narrow foot is too thin at the ankle).
    Which piece is which: the nearest part of the rig's template."""
    parts = cut_skin.rigkit.load_rig(rig)["parts"]
    centres = {n: (b["box"][0] + b["box"][2] / 2, b["box"][1] + b["box"][3] / 2) for n, b in parts.items()}
    ids, lab, st, cen = _components(sheet, 300)
    out = np.zeros_like(sheet)
    for i in ids:
        x, y, bw, bh, _ = st[i]
        name = min(centres, key=lambda n: (centres[n][0] - cen[i][0]) ** 2 + (centres[n][1] - cen[i][1]) ** 2)
        piece = sheet[y:y + bh, x:x + bw].copy()
        piece[lab[y:y + bh, x:x + bw] != i] = 0
        k = 1.0 if name in KEEP_WIDTH else w
        nw = max(1, int(round(bw * k)))
        if nw != bw:
            piece = cv2.resize(piece, (nw, bh), interpolation=cv2.INTER_AREA if nw < bw else cv2.INTER_CUBIC)
        nx = int(round(mid + (x + bw / 2 - mid) * w - nw / 2))
        nx = min(max(nx, 0), out.shape[1] - nw)
        reg = out[y:y + bh, nx:nx + nw]
        take = piece[..., 3] > reg[..., 3]
        reg[take] = piece[take]
    log(f"width x{w:.2f}")
    return out


def _side_piece(sheet):
    """The big piece beside the body in the lower half (a skirt, a coat's skirt — or one Gemini added): the biggest piece
    lying wholly to one side of the body column, at least a third of the biggest piece. The column is measured by the
    head's width, not the sheet's: Gemini's sheet is 16:9 with a narrow figure in it (a girl's skirt, 17.12, stayed
    on the right). Returns (index, labels, stats, the body's middle) or None."""
    ids, lab, st, cen = _components(sheet, 800)
    if not ids:
        return None
    H = sheet.shape[0]
    head = min(ids, key=lambda i: st[i][1])                    # the top piece in the middle: the head (its neck)
    mid, hw = cen[head][0], st[head][2]
    big = max(st[i][4] for i in ids)
    side = [i for i in ids if cen[i][1] > 0.45 * H and st[i][4] > big / 3
            and (st[i][0] > mid + 0.6 * hw or st[i][0] + st[i][2] < mid - 0.6 * hw)]
    if not side:
        return None
    return max(side, key=lambda i: st[i][4]), lab, st, mid


def _drop_extra(sheet, log):
    """A pattern with no skirt and no coat, and Gemini drew one beside the body anyway (a pig's «мешковатые штаны»,
    17.12: 16 pieces for 15 places): that piece is left out, nothing else."""
    got = _side_piece(sheet)
    if not got:
        return sheet
    sk, lab, st, _ = got
    out = sheet.copy()
    out[lab == sk] = 0
    log(f"an extra piece beside the body left out (at x {st[sk][0]}): the pattern has no skirt or coat")
    return out


def _skirt_left(sheet, log):
    """A skirt laid on the RIGHT of the pieces (the owner's skirt scheme, 17.12) goes to the left, where the rig's
    template has it: moved as it is, mirrored about the body's middle."""
    got = _side_piece(sheet)
    if not got:
        return sheet
    sk, lab, st, mid = got
    H = sheet.shape[0]
    x, y, w, h, _ = st[sk]
    if x < mid:                                               # already on the left
        return sheet
    nx = int(round(2 * mid - (x + w)))
    pad = max(0, -nx)                                         # (no room on the left: the sheet grows)
    out = np.concatenate([np.zeros((H, pad, 4), sheet.dtype), sheet], axis=1) if pad else sheet.copy()
    m = lab[y:y + h, x:x + w] == sk
    out[y:y + h, x + pad:x + pad + w][m] = 0
    out[y:y + h, nx + pad:nx + pad + w][m] = sheet[y:y + h, x:x + w][m]
    log(f"the skirt moved to the left ({x} -> {nx})")
    return out


def cut(drawing: bytes, p: dict, pdir: Path, log=print, width: float = 1.0) -> dict:
    """The drawing (whole figure left, pieces right) into a puppet in `pdir`: sheet.png on the rig's template, the hat
    apart (hat.png, and painted on the head), then the kit's cutter. Returns its report.
    `width` makes the hero wider (>1) or narrower than drawn: the body, the arms and the legs are stretched across
    BEFORE the cut (see _stretch), so the joints follow and a raised arm keeps its length (a puppet stretched on the
    stage would grow a longer arm when it lifts it)."""
    im = cv2.imdecode(np.frombuffer(drawing, np.uint8), cv2.IMREAD_UNCHANGED)
    if im is None:
        raise HeroMakeError("the drawing is not a picture")
    if im.ndim == 2:
        im = cv2.cvtColor(im, cv2.COLOR_GRAY2BGR)
    if im.shape[2] == 3:
        im = np.dstack([im, np.full(im.shape[:2], 255, np.uint8)])
    im = alpha_of(cv2.cvtColor(im, cv2.COLOR_BGRA2RGBA))
    H, W = im.shape[:2]
    if p.get("layout") == "pieces":                            # pieces only: the whole sheet; the portrait is the
        whole, right = None, im.copy()                         # puppet standing (_pictures)
        (pdir / "portrait.png").unlink(missing_ok=True)
    else:
        whole, right = im[:, :int(W * 0.49)].copy(), im[:, int(W * 0.51):].copy()
    ids, lab, st, _ = _components(right)
    for i in [j for j in range(1, lab.max() + 1) if st[j][4] <= 800]:
        right[lab == i] = 0
    big = [i for i in ids if st[i][4] > 800]
    top = [i for i in big if st[i][1] < 0.15 * H]
    hat = None
    if len(top) > 1:                                           # the hat: the top piece farthest to the right
        hi = max(top, key=lambda i: st[i][0])
        x, y, w, h, _ = st[hi]
        if p.get("hat"):
            hat = right[y:y + h, x:x + w].copy()
            hat[lab[y:y + h, x:x + w] != hi] = 0
        else:                                                  # (asked bare-headed and drawn one all the same: not a piece)
            log("a hat drawn though none was asked: left out")
        right[lab == hi] = 0
    if p.get("layout") == "pieces":
        right = _skirt_left(right, log) if p.get("skirt") else _drop_extra(right, log)
    ys, xs = np.nonzero(right[..., 3] > 20)
    if not len(xs):
        raise HeroMakeError("no pieces on the drawing")
    crop = right[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    width = min(max(float(width or 1.0), WIDTHS[0]), WIDTHS[1])
    x0, y0, x1, y1 = _template_box(p["rig"])
    k = min((x1 - x0) / (crop.shape[1] * width), (y1 - y0) / crop.shape[0])
    crop = cv2.resize(crop, (int(crop.shape[1] * k), int(crop.shape[0] * k)), interpolation=cv2.INTER_AREA)
    sheet = np.zeros((1536, 1024, 4), np.uint8)
    ox = (x0 + x1 - crop.shape[1]) // 2
    sheet[y0:y0 + crop.shape[0], ox:ox + crop.shape[1]] = crop
    if abs(width - 1.0) > 0.004:
        sheet = _stretch(sheet, p["rig"], width, (x0 + x1) / 2, log)
    # nothing is painted over the drawing (the owner, 17.12: «не надо ничего дорисовывать, не нравится — пусть
    # пересобирают»): no shortened neck, no closed sleeve ends or waist tops
    if hat is not None:
        hat = cv2.resize(hat, (max(1, int(hat.shape[1] * k)), max(1, int(hat.shape[0] * k))), interpolation=cv2.INTER_AREA)
        cv2.imwrite(str(pdir / "hat.png"), cv2.cvtColor(hat, cv2.COLOR_RGBA2BGRA))
        sheet = put_hat(sheet, hat)
    if whole is not None:
        cv2.imwrite(str(pdir / "portrait.png"), cv2.cvtColor(whole, cv2.COLOR_RGBA2BGRA))
    cv2.imwrite(str(pdir / "sheet.png"), cv2.cvtColor(sheet, cv2.COLOR_RGBA2BGRA))
    return cut_skin.cut(pdir, p["rig"], log=lambda s: None)


# ── a hero in the world ───────────────────────────────────────────────────────

TRANSLIT = dict(zip("абвгдеёжзийклмнопрстуфхцчшщъыьэюя", ["a", "b", "v", "g", "d", "e", "e", "zh", "z", "i", "y", "k", "l", "m", "n", "o", "p", "r",
                                                         "s", "t", "u", "f", "h", "ts", "ch", "sh", "sch", "", "y", "", "e", "yu", "ya"]))


def slug_for(root: Path, name: str) -> str:
    s = "".join(TRANSLIT.get(ch, ch) for ch in name.lower())
    s = re.sub(r"[^a-z0-9]+", "_", s).strip("_")[:24] or "hero"
    s = s if s[0].isalpha() else f"h_{s}"
    out, n = s, 2
    while (root / "heroes" / out).exists():
        out, n = f"{s}_{n}", n + 1
    return out


def make(root: Path, pid: str, about: str, name: str = "", slug: str = "", style: str = "", log=print, on_phase=None,
         hat: bool | None = None, headwear: str = "", sex: str = "", age: str = "adult", lower: str = "",
         build: str = "", gloves: str = "black", lower_about: str = "") -> dict:
    """Draw and cut a new hero into the world folder (or again into `slug`: «Пересобрать»). Either a pattern `pid`, or
    the choices (the owner, 17.12): `sex` woman|man, `age` adult|child, `lower` ""|skirt|coat, `build` (empty: DeepSeek
    picks it from the description, with the name). Returns {"slug", "passed", "problems", "draw": {...}, "seconds",
    "pattern", "build"}."""
    root = Path(root)
    about = " ".join(about.split())[:600]
    if len(about) < 3:
        raise HeroMakeError("say who the hero is")
    child = age == "child"
    if gloves not in GLOVES:
        raise HeroMakeError(f"the gloves are one of {', '.join(GLOVES)}")
    lower_about = " ".join((lower_about or "").split())[:200]
    if not pid:
        lower = lower or "trousers"
    invented: dict = {}
    if not pid:                          # (the build decides the sheet, so it is asked before drawing, with the name)
        if build not in BUILDS:
            invented = invent_name(root, about, child=child) or {}
            build = invented.get("build") or "mid"
        pid = choose(sex, lower, build)
    p = pattern(pid)
    if child:
        p = {**p, "child": True, "height": round(p.get("height", 0.27) * CHILD_HEIGHT, 3)}
    headwear = " ".join((headwear or "").split())[:200]
    if hat is True and len(headwear) < 2:
        raise HeroMakeError("say what is on the head")
    if hat is not None:
        p = {**p, "hat": bool(hat) and bool(p.get("hat"))}
    given = " ".join((name or "").split())[:40]
    name = given or " ".join(re.split(r"[,.:;]", about)[0].split())[:40]
    again = bool(slug and re.fullmatch(r"[a-z][a-z0-9_]{0,40}", slug))
    slug = slug if again else slug_for(root, name)
    t = time.time()
    (on_phase or (lambda _: None))("draw")
    style_pic = style_picture(root, style)
    # (no name given: DeepSeek thinks of one while the hero is drawn — unless it was asked already, for the build)
    namer = threading.Thread(target=lambda: invented.update(invent_name(root, about, child=child) or {}), daemon=True)
    if not invented:
        namer.start()
    hat_sheet = PATTERNS / pid / "scheme-hat.png"
    scheme = hat_sheet if hat is True and p.get("hat") and hat_sheet.is_file() else PATTERNS / pid / "scheme.png"
    data, info = draw(scheme, style_pic, prompt(p, about, hat, headwear, lower if not p.get("legacy") else "", lower_about))
    if namer.is_alive() or namer.ident:
        namer.join(30)
    if not given and invented.get("ru"):
        name = invented["ru"]
        if not again:
            slug = slug_for(root, name)
    else:
        invented = {}
    (on_phase or (lambda _: None))("cut")
    d = root / "heroes" / slug
    tmp = root / "heroes" / f"_{slug}.new"
    shutil.rmtree(tmp, ignore_errors=True)
    (tmp / "puppet").mkdir(parents=True)
    (tmp / "puppet" / "drawing.png").write_bytes(data)
    write_json(tmp / "puppet" / "meta.json", {"name": slug, "character": about, "rig": p["rig"], "pattern": pid, "style": style or style_pic.relative_to(root).as_posix(), "draw": info, "width": 1.0,
                                                          "hat": bool(p.get("hat")), "headwear": headwear if hat else "",
                                                          "age": "child" if child else "adult", "build": p.get("build", ""), "gloves": gloves,
                                                          "lower": lower, "lower_about": lower_about})
    # (the movements a puppet of this rig takes: as the style hero's, else as any hero's of the world)
    acts = next((a for a in [style_pic.parent / "actions.json", *sorted((root / "heroes").glob("*/puppet/actions.json"))] if a.is_file()), None)
    if acts:
        shutil.copy(acts, tmp / "puppet" / "actions.json")
    rep = cut(data, p, tmp / "puppet", log)
    if not (tmp / "puppet" / "rig.json").is_file():          # (the cutter gave up: say why, not «no rig.json»)
        raise HeroMakeError("the drawing did not cut: " + "; ".join(rep.get("sheet_problems") or ["no puppet"]))
    _hips(tmp / "puppet")
    _pictures(tmp / "puppet", log)
    write_json(tmp / "hero.json", {"version": 1, "name": {"ru": name, "en": invented.get("en") or slug},
                                               "trait": {"ru": invented.get("trait_ru") or about[:120], "en": invented.get("trait_en") or ""},
                                               "height": p.get("height", 0.27)})
    shutil.rmtree(d, ignore_errors=True)
    tmp.rename(d)
    problems = list(rep.get("sheet_problems") or []) + [f"{n}: {x}" for n, r in (rep.get("parts") or {}).items() for x in r.get("problems") or []]
    return {"slug": slug, "name": name, "named": "deepseek" if invented.get("ru") else "given" if given else "words",
            "passed": bool(rep.get("passed")), "problems": problems, "draw": info, "seconds": round(time.time() - t, 1),
            "pattern": pid, "build": p.get("build", ""), "child": child,
            "preview": f"heroes/{slug}/puppet/{PREVIEW}" if (d / "puppet" / PREVIEW).is_file() else ""}


# ── its size, after it is made ────────────────────────────────────────────────

def _hero_dir(root: Path, slug: str) -> Path:
    if not re.fullmatch(r"[a-z][a-z0-9_]{0,40}", slug or "") or not (Path(root) / "heroes" / slug / "puppet").is_dir():
        raise HeroMakeError(f"no hero {slug!r}")
    return Path(root) / "heroes" / slug


def size_of(root: Path, slug: str) -> dict:
    """{"height", "width", "can_width", "widths"}: the width can change only for a hero cut from a drawing here (made
    from a pattern)."""
    d = _hero_dir(root, slug)
    hero = json.loads((d / "hero.json").read_text(encoding="utf-8")) if (d / "hero.json").is_file() else {}
    meta = json.loads((d / "puppet" / "meta.json").read_text(encoding="utf-8")) if (d / "puppet" / "meta.json").is_file() else {}
    can = (d / "puppet" / "drawing.png").is_file() and any(p["id"] == meta.get("pattern") for p in patterns())
    return {"height": float(hero.get("height", 0.36)), "width": float(meta.get("width", 1.0)), "can_width": can, "widths": list(WIDTHS),
            "gloves": meta.get("gloves") if meta.get("gloves") in GLOVES else "black", "neck": _neck_now(d / "puppet")}


def _neck_now(pdir: Path) -> str:
    """How the head lies now, read from the rig (a hero made before the neck rule has its head in front)."""
    try:
        ps = json.loads((pdir / "rig.json").read_text(encoding="utf-8"))["parts"]
        return "under" if ps["head"]["z"] < ps["chest"]["z"] else "over"
    except (OSError, KeyError, ValueError):
        return "under"


def resize(root: Path, slug: str, height: float | None = None, width: float | None = None, log=print,
           gloves: str | None = None, neck: str | None = None) -> dict:
    """Taller or shorter: its "height" in hero.json (a share of the frame's height). Wider or narrower: cut again from
    its own drawing, stretched (see cut); everything else in the puppet folder (movements, the master's settings) stays.
    Returns size_of() plus "passed"/"problems" when it was cut again."""
    root = Path(root)
    d = _hero_dir(root, slug)
    out: dict = {}
    if height is not None:
        hj = d / "hero.json"
        hero = json.loads(hj.read_text(encoding="utf-8")) if hj.is_file() else {"version": 1}
        hero["height"] = round(min(max(float(height), 0.12), 0.6), 3)
        write_json(hj, hero)
    if gloves is not None and gloves not in GLOVES:
        raise HeroMakeError(f"the gloves are one of {', '.join(GLOVES)}")
    if neck is not None and neck not in NECKS:
        raise HeroMakeError(f"the neck is one of {', '.join(NECKS)}")
    if gloves is not None or neck is not None:
        # the gloves' colour, the neck: into meta.json and the rig (the depth rules again), the pictures again (no cut)
        pdir = d / "puppet"
        mf = pdir / "meta.json"
        meta = json.loads(mf.read_text(encoding="utf-8")) if mf.is_file() else {}
        changed = False
        meta.setdefault("neck", _neck_now(pdir))      # (as it lies now: a hero made before the rule keeps its head in front)
        if gloves is not None and meta.get("gloves", "black") != gloves:
            meta["gloves"] = gloves
            changed = True
        if neck is not None and _neck_now(pdir) != neck:
            meta["neck"] = neck
            changed = True
        if changed:
            write_json(mf, meta)
            _hips(pdir)
            _pictures(pdir, log)
    now = size_of(root, slug)
    if width is not None and abs(float(width) - now["width"]) > 0.004:
        if not now["can_width"]:
            raise HeroMakeError("this hero was not made from a pattern here: its width cannot change")
        w = min(max(float(width), WIDTHS[0]), WIDTHS[1])
        meta = json.loads((d / "puppet" / "meta.json").read_text(encoding="utf-8"))
        tmp, old = d / "_puppet.new", d / "_puppet.old"
        shutil.rmtree(tmp, ignore_errors=True)
        shutil.rmtree(old, ignore_errors=True)
        shutil.copytree(d / "puppet", tmp)
        pat = pattern(meta["pattern"])
        rep = cut((tmp / "drawing.png").read_bytes(), {**pat, "hat": meta.get("hat", pat.get("hat"))}, tmp, log, width=w)
        _hips(tmp)
        meta["width"] = round(w, 3)
        write_json(tmp / "meta.json", meta)
        _pictures(tmp, log)
        (d / "puppet").rename(old)        # (swapped only when the cut went through: a failed cut leaves it as it was)
        tmp.rename(d / "puppet")
        shutil.rmtree(old, ignore_errors=True)
        out = {"passed": bool(rep.get("passed")),
               "problems": list(rep.get("sheet_problems") or []) + [f"{n}: {x}" for n, r in (rep.get("parts") or {}).items() for x in r.get("problems") or []]}
    return {**size_of(root, slug), **out}


# ── a name, when none is given ────────────────────────────────────────────────

DEEPSEEK_URL = "https://api.deepseek.com/chat/completions"


def invent_name(root: Path, about: str, timeout: float = 25, child: bool = False) -> dict | None:
    """The owner, 17.12: no name typed → not the first words of the description but a name thought of for this world:
    DeepSeek (DEEPSEEK_API_KEY; one short call, ~$0.0005) gets the world's title and tagline, the heroes it has and who
    the new one is. Returns {"ru", "en", "trait_ru", "trait_en", "build"} or None (no key, no answer: the caller keeps
    the words); "build" (17.12) is the body the description speaks of: thin|mid|full|fat — it picks the sheet."""
    key = os.environ.get("DEEPSEEK_API_KEY")
    if not key:
        return None
    root = Path(root)
    try:
        world = json.loads((root / "world.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        world = {}
    title = (world.get("title") or {}).get("ru", "")
    tagline = (world.get("tagline") or {}).get("ru", "")
    names = []
    for d in sorted((root / "heroes").iterdir()) if (root / "heroes").is_dir() else []:
        try:
            n = json.loads((d / "hero.json").read_text(encoding="utf-8")).get("name") or {}
            t = json.loads((d / "hero.json").read_text(encoding="utf-8")).get("trait") or {}
        except (OSError, ValueError):
            continue
        if isinstance(n, dict) and n.get("ru") and not d.name.startswith(("_", "w_")):
            names.append(f"{n['ru']} — {t.get('ru', '') if isinstance(t, dict) else ''}".strip(" —"))
    ask = (f"Рубрика мультфильмов «{title}». {tagline}\n"
           f"Герои рубрики (имя — черта): {'; '.join(names[:20]) or 'пока нет'}.\n"
           f"Новый герой: {'ребёнок; ' if child else ''}{about}\n\n"
           "Придумай ему имя для титров: 1–3 слова по-русски, в духе рубрики и её героев (прозвище, должность или имя), "
           "не пересказ описания и не повтор имён выше. И черту — до 6 слов, как у героев выше.\n"
           "И фигуру по описанию: thin (худой, тощий), mid (обычный), full (полный, пухлый), fat (толстый, жирный); "
           "если про фигуру ничего не сказано — mid.\n"
           'Ответь только JSON: {"ru": "...", "en": "...", "trait_ru": "...", "trait_en": "...", "build": "..."}')
    body = json.dumps({"model": os.environ.get("DEEPSEEK_MODEL", "deepseek-flash"), "max_tokens": 2000,
                       "messages": [{"role": "user", "content": ask}]}).encode("utf-8")
    req = urllib.request.Request(os.environ.get("DEEPSEEK_URL", DEEPSEEK_URL), data=body, method="POST",
                                 headers={"content-type": "application/json", "authorization": f"Bearer {key}"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            got = json.loads(r.read().decode("utf-8"))
        text = got["choices"][0]["message"]["content"] or ""
        m = re.search(r"\{.*\}", text, re.S)
        out = json.loads(m.group(0)) if m else {}
    except Exception:
        return None
    ru = " ".join(str(out.get("ru") or "").split()).strip("«»\"' .")[:40]
    if not ru:
        return None
    clip = lambda k, n: " ".join(str(out.get(k) or "").split())[:n]
    b = str(out.get("build") or "").strip().lower()
    return {"ru": ru, "en": clip("en", 40), "trait_ru": clip("trait_ru", 80), "trait_en": clip("trait_en", 80),
            "build": b if b in BUILDS else "mid", "usage": got.get("usage")}
