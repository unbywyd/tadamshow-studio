"""THE WORKSHOP (`tadam workshop`): the engine's window engine/workshop.tscn on this world's heroes and the proof
bodies, and its talk with Claude through files in <world>/.tadam/workshop/:

    state.json   what is chosen now (hero, action, the pose in the action's measures, how many poses are fixed)
    poses.json   the poses fixed in this session, each with its way in (time, ease, hold)
    cmd.json     a request to the open window: {"n": <number>, "do": "fix" | "pose" | "play", ...}

`tadam workshop pose` prints the pose of the moment (state.json); `--fix` asks the window to keep it ("fix this
one") and waits until it has. `tadam action from-poses <id>` turns poses.json into a draft action.
"""
from __future__ import annotations

import json
import subprocess
import time
from pathlib import Path

from tadam import engine, proof
from tadam.jsonfile import write_json
from tadam.paths import engine_dir
from tadam.world import World, read_json

WINDOW = (1110, 960)        # the window (the stage 720 and the panel 740 wide, shown at 3/4)
HAND_PACE = 1.6             # arm lengths a second (engine/workshop.gd HAND_PACE)
EASES = ("inout", "out", "in", "linear")


class WorkshopError(RuntimeError):
    pass


def state_dir(root: Path | str) -> Path:
    return World(root).work_dir() / "workshop"


def _heroes_of(root: Path | str) -> list[dict]:
    heroes = []
    w = World(root)
    for s in w.heroes():
            pdir = w.puppet_dir(s)
            if not (pdir / "rig.json").is_file():
                continue
            try:
                hj = w.hero_json(s)
            except Exception:           # (a hero.json the check complains about: the workshop still shows it)
                hj = {}
            h = hj.get("height")
            name = hj.get("name")
            title = (name.get("ru") or name.get("en")) if isinstance(name, dict) else (name or s)
            heroes.append({"id": s, "title": str(title), "dir": pdir.resolve().as_posix(),
                           "height": float(h) if isinstance(h, (int, float)) else 0.42,
                           "checks": (pdir / "actions.json").resolve().as_posix(),
                           "ready": readiness(pdir),
                           # (a try-out of the owner's, "test": true in hero.json: the master's picker folds it away)
                           **({"test": True} if hj.get("test") is True else {})})
    return heroes


def readiness(pdir: Path | str) -> dict:
    """How complete a hero is, for a person: the steps a hero goes through (drawn and cut, the face oval, the
    movement check) and how many of the engine's actions it plays cleanly. {"percent", "items": [{title, ok, say}]}."""
    from tadam import actions as table
    pdir = Path(pdir)
    items = []
    rep, _ = read_json(pdir / "report.json")
    rep = rep if isinstance(rep, dict) else {}
    ok_parts, all_parts = rep.get("parts_ok", 0), rep.get("parts_total", 15)
    drawn = bool(rep.get("passed")) and ok_parts == all_parts
    items.append({"title": "Нарисован и разрезан", "ok": drawn,
                  "say": f"все {all_parts} частей на месте" if drawn else
                         f"частей в порядке: {ok_parts} из {all_parts}" if rep else "нет отчёта о сборке"})
    rig, _ = read_json(pdir / "rig.json")
    board = ((rig or {}).get("parts", {}).get("head", {}) if isinstance(rig, dict) else {}).get("board")
    items.append({"title": "Окно для лица", "ok": bool(board),
                  "say": "есть: сюда встанет записанное лицо" if board else "нет: лицо записи некуда поставить"})
    st, data = table.state(pdir)
    acts = (data or {}).get("actions", {}) if isinstance(data, dict) else {}
    s1 = (data or {}).get("stage1", []) if isinstance(data, dict) else []
    bad1 = (data or {}).get("stage1_failed", []) if isinstance(data, dict) else []
    items.append({"title": "Проверка движений", "ok": st == "passed",
                  "say": {"passed": f"пройдена: обязательных {len(s1) - len(bad1)} из {len(s1)}",
                          "failed": f"не пройдена: {', '.join(bad1)}",
                          "stale": "устарела: герой менялся после проверки (tadam hero check)",
                          "missing": "ещё не было (tadam hero check)"}[st]})
    good = sum(1 for a in acts.values() if a.get("pass"))
    total = len(acts)
    items.append({"title": "Чисто играет действий", "ok": total > 0 and good == total,
                  "say": f"{good} из {total}" if total else "неизвестно до проверки"})
    share = (good / total) if total else 0.0
    percent = round(100 * (sum(1 for i in items[:3] if i["ok"]) + share) / 4)
    return {"percent": percent, "items": items,
            "bad": sorted(k for k, a in acts.items() if not a.get("pass"))}


def world_title(root: Path | str) -> str:
    data, _ = read_json(Path(root) / "world.json")
    t = data.get("title") if isinstance(data, dict) else None
    if isinstance(t, dict):
        return str(t.get("ru") or t.get("en") or Path(root).name)
    return str(t or Path(root).name)


def recent_file() -> Path:
    return engine_dir().parent / "out" / "workshop" / "recent.json"


def known_worlds(current: Path | str | None) -> list[Path]:
    """The rubrics the window can switch between: this one, the world folders beside it, the ones opened lately,
    and the kit's own sample world. Each keeps its own heroes, actions and poses."""
    found: list[Path] = []

    def add(p: Path) -> None:
        p = Path(p).resolve()
        if (p / "world.json").is_file() and p not in found:
            found.append(p)
    if current is not None:
        add(Path(current))
        parent = Path(current).resolve().parent
        for d in sorted(parent.iterdir()) if parent.is_dir() else []:
            if d.is_dir() and not d.name.startswith("."):
                add(d)
    rec, _ = read_json(recent_file())
    for r in rec if isinstance(rec, list) else []:
        if isinstance(r, str):
            add(Path(r))
    ex = engine_dir().parent / "examples"
    for d in sorted(ex.iterdir()) if ex.is_dir() else []:
        if d.is_dir():
            add(d)
    return found


def remember(root: Path | str) -> None:
    rec, _ = read_json(recent_file())
    rec = [r for r in (rec if isinstance(rec, list) else []) if isinstance(r, str)]
    me = Path(root).resolve().as_posix()
    rec = [me] + [r for r in rec if r != me]
    write_json(recent_file(), rec[:12], indent=1)


def locations(root: Path | str | None) -> list[dict]:
    """The world's LOCATIONS (its sets: docs/environment-tz.md) as the window shows them: each one's scene part as a
    shot gets it (resolve.py: the pictures as absolute paths, its life, light, colour), its title. A set that names an
    unsafe file or has no picture is left out."""
    if root is None:
        return []
    from tadam import resolve
    w = World(Path(root))
    out = []
    for slug in w.sets():
        part, bad = resolve._set_part(w, slug)
        if bad or not part.get("background"):
            continue
        st, _ = read_json(w.set_dir(slug) / "set.json")
        name = st.get("name") if isinstance(st, dict) else None
        title = name.get("ru") or name.get("en") if isinstance(name, dict) else name
        out.append({"id": slug, "title": str(title or slug), "dir": w.set_dir(slug).resolve().as_posix(), "scene": part,
                    "thumb": _thumb(Path(root), slug, Path(str(part["background"])))})
    return out


def _thumb(root: Path, slug: str, picture: Path) -> str:
    """A small card picture of a location for the window's chooser (its middle, 160 px wide), made once and again only
    when the picture changes: a ring's picture is 15360 px wide, too slow to open just for a card. "" when none."""
    try:
        stat = picture.stat()
    except OSError:
        return ""
    out = state_dir(root) / "thumbs" / f"{slug}-{int(stat.st_mtime)}-{stat.st_size}.png"
    if out.exists():
        return out.resolve().as_posix()
    try:
        from PIL import Image
        with Image.open(picture) as im:
            w, h = im.size
            cw = min(w, int(h * 1.6))
            card = im.crop(((w - cw) // 2, 0, (w - cw) // 2 + cw, h)).convert("RGB")
            card = card.resize((160, max(1, round(160 * h / cw))), Image.LANCZOS)
        out.parent.mkdir(parents=True, exist_ok=True)
        for old in out.parent.glob(f"{slug}-*.png"):
            old.unlink()
        card.save(out)
        return out.resolve().as_posix()
    except Exception:
        return ""


def world_entry(root: Path | str, core: bool = False) -> dict:
    root = Path(root).resolve()
    acts = (root / "actions").as_posix()
    return {"root": root.as_posix(), "title": world_title(root), "heroes": _heroes_of(root),
            "state_dir": state_dir(root).resolve().as_posix(), "actions_dir": acts,
            "save_dir": (engine_dir() / "actions").resolve().as_posix() if core else acts, "locations": locations(root)}


def config(root: Path | str | None, hero: str | None = None, core: bool = False, with_proof: bool = True) -> dict:
    heroes = _heroes_of(root) if root is not None else []
    bodies = []
    if with_proof or not heroes:
        broot = proof.ensure(log=lambda *_: None)
        for n in proof.names():
            bodies.append({"id": "proof:" + n, "title": "проба: " + proof.TITLES.get(n, n),
                           "dir": (broot / n / "puppet").resolve().as_posix(), "height": 0.4})
    ids = [h["id"] for h in heroes + bodies]
    if hero and hero not in ids and "proof:" + hero in ids:
        hero = "proof:" + hero
    if hero and hero not in ids:
        raise WorkshopError(f"no hero {hero!r} with a puppet here (heroes: {', '.join(h['id'] for h in heroes) or 'none'})")
    cfg = {"lang": "ru", "hero": hero or (ids[0] if ids else ""), "heroes": heroes, "proof": bodies, "core": core}
    if root is not None:
        cfg["state_dir"] = state_dir(root).resolve().as_posix()
        cfg["actions_dir"] = (Path(root) / "actions").resolve().as_posix()
        cfg["save_dir"] = cfg["actions_dir"]
    if core:
        cfg["save_dir"] = (engine_dir() / "actions").resolve().as_posix()
    cfg["world"] = Path(root).resolve().as_posix() if root is not None else ""
    cfg["world_title"] = world_title(root) if root is not None else ""
    cfg["worlds"] = [world_entry(r, core) for r in known_worlds(root)]
    cfg["locations"] = locations(root)
    # (the window opens with the heroes in the world's first location: its own room, not a bare floor)
    cfg["location"] = cfg["locations"][0]["id"] if cfg["locations"] else ""
    return cfg


def command(cfg_file: Path, window: tuple[int, int] = WINDOW) -> list[str]:
    return [engine.godot(), "--path", str(engine_dir()), "--resolution", f"{window[0]}x{window[1]}",
            "--position", "60,30", "res://workshop.tscn", "--", f"--config={Path(cfg_file).as_posix()}"]


def open_window(root: Path | str | None, hero: str | None = None, core: bool = False, wait: bool = False):
    """The workshop window: the scene, driven by commands (`tadam workshop run`); people use `tadam master` (the
    browser: everything the old panel of buttons had is there, the proof bodies and the core library too)."""
    engine.ensure_imported()
    cfg = config(root, hero, core)
    cfg["panel"] = False
    if root is not None:
        remember(root)
    base = state_dir(root) if root is not None else engine_dir().parent / "out" / "workshop"
    base.mkdir(parents=True, exist_ok=True)
    f = base / "config.json"
    write_json(f, cfg, indent=1)
    cmd = command(f)
    if wait:
        return subprocess.run(cmd)
    return subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def read_state(root: Path | str) -> dict:
    st, err = read_json(state_dir(root) / "state.json")
    if not isinstance(st, dict):
        raise WorkshopError("no open workshop here (no .tadam/workshop/state.json): `tadam workshop` first")
    return st


def ask(root: Path | str, do: str, wait: float = 6.0, **more) -> dict:
    """Send a request to the open window and wait until it says it has seen it (state.json cmd_seen)."""
    d = state_dir(root)
    old, _ = read_json(d / "cmd.json")
    st0 = read_state(root)
    n = max((int(old.get("n", 0)) if isinstance(old, dict) else 0), int(st0.get("cmd_seen", 0))) + 1
    write_json(d / "cmd.json", {"n": n, "do": do, **more}, indent=1)
    end = time.monotonic() + wait
    while time.monotonic() < end:
        st, _ = read_json(d / "state.json")
        if isinstance(st, dict) and int(st.get("cmd_seen", 0)) >= n:
            return st
        time.sleep(0.15)
    raise WorkshopError("the workshop window did not answer: is it open (and on the «Позы» tab for a fix)?")


def web_recipe(root: Path | str, hero: str | None = None, base_url: str = "/world", proof_url: str | None = None,
               core: bool = False) -> dict:
    """The recipe that starts the workshop in a BROWSER (engine/web_boot.gd "workshop"; docs/master-mode-tz.md):
    {"files": [{"url", "path"}], "workshop": its config, "actions": the world's own (with `core`: the core
    library's)}. The world's files go to user://world/ (the heroes, the actions, the locations, their small cards; a
    big picture with tiles goes as its tiles only), the config's paths point there; no other worlds, no state folder,
    no panel (the page draws the controls). `proof_url`: the proof bodies too (user://proof/, served there)."""
    from urllib.parse import quote
    root = Path(root).resolve()
    rp = root.as_posix()
    cfg = config(root, hero, core=core, with_proof=proof_url is not None)
    cfg["worlds"], cfg["state_dir"], cfg["panel"] = [], "", False
    text = json.dumps(cfg, ensure_ascii=False).replace(rp + "/", "user://world/").replace(json.dumps(rp), json.dumps("user://world"))
    broot = proof.root().resolve().as_posix() if proof_url is not None else ""
    if broot:
        text = text.replace(broot + "/", "user://proof/")
    cfg = json.loads(text)
    # (the browser saves into its own user://; the page hands the files to `tadam master`, which writes them)
    cfg["save_dir"] = cfg["actions_dir"] = "user://world/actions"
    tiled = {m.with_name(m.name[: -len(".tiles.json")]) for m in root.glob("sets/*/*.tiles.json")}
    files = []

    def add(p: Path) -> None:
        rel = p.relative_to(root).as_posix()
        files.append({"url": f"{base_url}/{quote(rel)}", "path": f"user://world/{rel}"})

    for top in ("heroes", "actions", "sets"):
        for p in sorted((root / top).rglob("*")) if (root / top).is_dir() else []:
            if not p.is_file() or p.suffix in (".bak", ".tmp", ".import", ".off") or p.with_suffix("") in tiled                     or (top == "heroes" and p.name in ("sheet.png", "portrait.png", "report.json", "drawing.png")):   # (the cutter's, not the engine's)
                continue
            add(p)
    for p in sorted((root / "media" / "props").glob("*.png")):     # (the props a page gives into the hands)
        add(p)
    for p in (root / "world.json", *sorted((state_dir(root) / "thumbs").glob("*.png"))):
        if p.is_file():
            add(p)
    if broot:
        for body in cfg.get("proof", []):
            d = proof.root() / str(body["id"]).removeprefix("proof:") / "puppet"
            for p in sorted(d.rglob("*")):
                if p.is_file() and p.suffix in (".json", ".png", ".bin") and not p.name.startswith("_")                         and p.name not in ("sheet.png", "report.json", "check.jpg"):
                    rel = p.relative_to(proof.root()).as_posix()
                    files.append({"url": f"{proof_url}/{quote(rel)}", "path": f"user://proof/{rel}"})
    lib = engine_dir() / "actions" if core else root / "actions"
    own = sorted(p.stem for p in lib.glob("*.json") if not p.name.endswith(".check.json")) if lib.is_dir() else []
    return {"files": files, "workshop": cfg, "actions": own}


def run(root: Path | str, cmds: list[str], wait: float = 20.0) -> dict:
    """Commands of the workshop's language (docs/master-mode-tz.md 4) to the open window, in order; once it has run
    them (a command that makes the stage again: the rest after it, on the new stage) its state and the events they
    gave: {"state": .., "events": [..]}."""
    d = state_dir(root)
    ev = d / "events.jsonl"
    seen = len(ev.read_text(encoding="utf-8").splitlines()) if ev.is_file() else 0
    ask(root, "run", wait=wait, cmds=[str(c) for c in cmds])
    # (the commands after one that rebuilt the stage run on the new stage: the window says "busy" until they have)
    end, calm = time.monotonic() + wait, 0
    while time.monotonic() < end and calm < 2:
        time.sleep(0.3)
        now, _ = read_json(d / "state.json")
        calm = calm + 1 if isinstance(now, dict) and not now.get("busy", False) else 0
    st, _ = read_json(d / "state.json")
    lines = ev.read_text(encoding="utf-8").splitlines() if ev.is_file() else []
    events = []
    for line in lines[seen:]:
        try:
            events.append(json.loads(line))
        except ValueError:
            pass
    return {"state": st if isinstance(st, dict) else {}, "events": events}


# ------------------------------------------------------------------------------------------------ from poses

def _v(a) -> tuple[float, float]:
    return (float(a[0]), float(a[1])) if isinstance(a, (list, tuple)) and len(a) == 2 else (0.0, 0.0)


def _dist(a, b) -> float:
    (x0, y0), (x1, y1) = _v(a), _v(b)
    return ((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5


def _num(x) -> float:
    return float(x) if isinstance(x, (int, float)) else 0.0


def _hand_of(arm: dict) -> list[float]:
    """Where an arm's hand is, by its pose: a place, or angles (an even upper arm and forearm: for the way's length)."""
    if "raise" in arm:
        import math
        r, e = math.radians(_num(arm["raise"])), math.radians(_num(arm.get("elbow", 0)))
        return [0.5 * math.sin(r) + 0.5 * math.sin(r + e), 0.5 * math.cos(r) + 0.5 * math.cos(r + e)]
    return arm.get("at", [0, 0])


def way_time(a: dict, b: dict) -> float:
    """The time from pose a to pose b: the longest way at HAND_PACE (engine/workshop.gd way_time, the same)."""
    far = 0.0
    for ch in ("arm_l", "arm_r"):
        if isinstance(a.get(ch), dict) and isinstance(b.get(ch), dict):
            far = max(far, _dist(_hand_of(a[ch]), _hand_of(b[ch])))
    la, lb = a.get("legs"), b.get("legs")
    if isinstance(la, dict) and isinstance(lb, dict):
        far = max(far, 1.5 * abs(_num(la.get("drop", 0)) - _num(lb.get("drop", 0))))
        for f in ("foot_l", "foot_r"):
            far = max(far, 1.5 * _dist(la.get(f, [0, 0]), lb.get(f, [0, 0])))
    ba, bb = a.get("body"), b.get("body")
    if isinstance(ba, dict) and isinstance(bb, dict):
        far = max(far, abs(_num(ba.get("lean", 0)) - _num(bb.get("lean", 0))) / 40.0)
    tilt = lambda h: _num(h.get("tilt", 0)) if isinstance(h, dict) else _num(h)
    far = max(far, abs(tilt(a.get("head", 0)) - tilt(b.get("head", 0))) / 50.0)
    for ch in ("arm_l", "arm_r"):
        if isinstance(a.get(ch), dict) and isinstance(b.get(ch), dict):
            far = max(far, 3.0 * abs(_num(a[ch].get("shoulder", 0)) - _num(b[ch].get("shoulder", 0))))
    return round(round(min(max(far / HAND_PACE + 0.15, 0.25), 2.0) / 0.05) * 0.05, 2)


def from_poses(poses: list[dict], aid: str, title: str | None = None, group: str = "gesture",
               keep_times: bool = True, base: dict | None = None) -> dict:
    """A draft action from the poses (in order): a phase a pose with only what changed from the pose before, its
    time (the pose's own, or by the length of the way), then back to rest. Claude refines it afterwards.
    `base`: the rest pose the first one starts from (the window's rest pose; without it everything of the first
    pose counts as changed)."""
    if not poses:
        raise WorkshopError("no poses: fix some in the workshop first («Фикс» or `tadam workshop pose --fix`)")
    phases, used = [], []
    prev: dict = base or {}
    for p in poses:
        pose = json.loads(json.dumps(p.get("pose") or {}))
        # a shoulder raised (or the head drawn in) in the pose before and not in this one goes back down here
        for ch in ("arm_l", "arm_r"):
            if isinstance(prev.get(ch), dict) and isinstance(pose.get(ch), dict) and "shoulder" in prev[ch]                     and "shoulder" not in pose[ch]:
                pose[ch]["shoulder"] = 0.0
        if isinstance(prev.get("head"), dict) and not isinstance(pose.get("head"), dict):
            pose["head"] = {"tilt": _num(pose.get("head", 0)), "drop": 0.0}
        t = float(p["time"]) if keep_times and p.get("time") else way_time(prev or pose, pose)
        ph: dict = {"time": round(t, 2)}
        if p.get("ease", "inout") in EASES and p.get("ease", "inout") != "inout":
            ph["ease"] = p["ease"]
        if p.get("hold"):
            ph["loop"] = True
        for ch in ("legs", "body", "head", "arm_l", "arm_r"):
            if ch in pose and json.dumps(pose[ch], sort_keys=True) != json.dumps(prev.get(ch), sort_keys=True):
                ph[ch] = pose[ch]
                if ch not in used:
                    used.append(ch)
        phases.append(ph)
        prev = pose
    phases.append({"name": "return", "time": 0.45, **{ch: "rest" for ch in used}})
    return {"id": aid, "title": title or aid, "group": group, "params": {"side": "right"}, "phases": phases}


def read_poses(root: Path | str) -> tuple[list[dict], dict | None]:
    """The poses fixed in the window, and the rest pose they start from."""
    d, _ = read_json(state_dir(root) / "poses.json")
    if not isinstance(d, dict):
        return [], None
    return d.get("poses", []), d.get("rest") if isinstance(d.get("rest"), dict) else None
