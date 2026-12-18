"""THE MASTER MODE ON YOUR OWN COMPUTER (docs/master-mode-tz.md М6): `tadam master [hero]` opens the workshop of the
browser — the same page as the studio's «Режим мастера» — on the world folder, and what it saves (a world's action,
a location's set.json) is written into the folder itself. Nothing goes to the server: `tadam push` sends it as usual.

A small server on 127.0.0.1 serves:
    /                     the page (data/master/, built from the studio's sandbox)
    /master-config.js     where the page finds the engine, the recipe and the save
    /lab/engine/index.*   the web engine, downloaded from tadamshow.com once and kept (~/.tadam/web-engine/): offline after
    /engine/workshop.pck  its pack (the site's current one, or --pack <file>)
    /recipe.json          workshop.web_recipe: the world's files and the workshop's config, the proof bodies
    /world/<path>         the world's files
    /proof/<path>         the proof bodies (the kit's out/proof)
    GET /usage?action=<id>  which episodes of the folder call it (for «Обновить везде / Только для новых»)
    POST /save            {"files": {path: json}, "keepOld": [id]} → written into the folder (actions/<id>.json,
                          sets/<slug>/set.json only; the file as it was kept once as <file>.bak). A location saved
                          with a thing of another place or a hand prop gets the picture copied into its own folder
                          (as the site's master does). keepOld: the action
                          as it was stays as `<id>__v<N>` (a pair's other half with it) and the episodes that call it
                          are renamed onto it; a version nothing calls any more goes. With --core the actions go into
                          the core library (engine/actions) instead.
    POST /switch          {"n": i} → another of the known worlds (the page loads again)
    GET  /hero/patterns   «Герои»: the patterns of a new hero (heromake.patterns) and the heroes to take a style from
    GET  /hero/pattern/<id>.png  a pattern's scheme
    POST /hero/make       {"about", "sex" woman|man, "age"? adult|child, "lower"? trousers (default)|shorts|underwear|skirt|coat,
                          "lower_about"? (which ones), "build"?, "name"?, "style"?,
                          "slug"?, "hat"?, "headwear"?, "gloves"? black|skin|sleeve} (or an old "pattern" instead of the choices) → a job drawing and cutting a new hero into
                          the folder (Gemini, ~$0.05: GOOGLE_GEMINI_KEY in the master's environment); one at a time
    GET  /hero/job        that job: {"phase": draw|cut|done|error, "seconds", "result"|"error"}
    POST /hero/open       {"slug"} → the page loads again with that hero on the stage
    GET  /hero/size/<slug> its size: {"height" (share of the frame), "width" (1 = as drawn), "can_width", "widths"}
    POST /hero/size       {"slug", "height"?, "width"?, "gloves"?, "neck"? under|over} → taller/shorter at once, the gloves' colour at once (black|
                          skin|sleeve: the pictures drawn again); wider/narrower = cut again from its
                          drawing (a few seconds, no drawing paid); the page loads again to show it
"""
from __future__ import annotations

import json
import os
import time
import re
import shutil
import threading
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from tadam import heromake, proof, workshop
from tadam.jsonfile import write_json
from tadam.paths import engine_dir
from tadam.world import World, read_json, write_json

SITE = "https://tadamshow.com/lab/engine/"
PAGE = Path(__file__).resolve().parent / "data" / "master"
SAVABLE = re.compile(r"^(actions/[a-z][a-z0-9_]{0,59}\.json|sets/[a-z0-9][a-z0-9_-]{0,59}/set\.json)$")
VERSION = re.compile(r"^(.+)__v(\d+)$")
FOREIGN = re.compile(r"^\.\./\.\./(.+)$")
PICTURE = r"[A-Za-z0-9][A-Za-z0-9_.-]{0,79}\.(?:png|webp|jpg|jpeg)"
THING_OF_SET = re.compile(rf"^sets/([a-z0-9][a-z0-9_-]{{0,59}})/({PICTURE})$")
THING_PROP = re.compile(rf"^media/props/({PICTURE})$")
ACTION_KEYS = ("do", "react")
TYPES = {".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
         ".json": "application/json", ".wasm": "application/wasm", ".pck": "application/octet-stream", ".png": "image/png",
         ".webp": "image/webp", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".svg": "image/svg+xml", ".ogv": "video/ogg",
         ".mp3": "audio/mpeg", ".ogg": "audio/ogg", ".wav": "audio/wav", ".bin": "application/octet-stream"}


class MasterError(Exception):
    pass


def engine_cache() -> Path:
    return Path.home() / ".tadam" / "web-engine"


def _download(url: str, to: Path, log) -> None:
    tmp = to.with_suffix(to.suffix + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": "tadam-kit"})
    with urllib.request.urlopen(req, timeout=60) as r, open(tmp, "wb") as f:
        total, done, step = int(r.headers.get("content-length") or 0), 0, 0
        while chunk := r.read(1 << 20):
            f.write(chunk)
            done += len(chunk)
            if total and done * 10 // total > step:
                step = done * 10 // total
                log(f"  {to.name}: {done * 100 // total}%")
    tmp.replace(to)


def ensure_engine(log=print) -> dict[str, Path]:
    """The web engine and its pack in the cache: the site's current ones (downloaded once), or the last ones kept when
    the site cannot be reached."""
    cache = engine_cache()
    cache.mkdir(parents=True, exist_ok=True)
    cur_file = cache / "current.json"
    try:
        req = urllib.request.Request(SITE + "current.json", headers={"User-Agent": "tadam-kit"})
        with urllib.request.urlopen(req, timeout=10) as r:
            cur = json.loads(r.read().decode("utf-8"))
        online = True
    except (OSError, ValueError):
        if not cur_file.is_file():
            raise MasterError("the web engine is not downloaded yet and tadamshow.com cannot be reached: connect once")
        cur, online = json.loads(cur_file.read_text(encoding="utf-8")), False
    pack = str(cur.get("pack", ""))
    if not re.fullmatch(r"film-\d+[a-z]?\.pck", pack):
        raise MasterError(f"the site names an odd engine pack: {pack!r}")
    for name in ("index.js", "index.wasm", pack):
        if not (cache / name).is_file():
            if not online:
                raise MasterError(f"{name} is not downloaded yet and tadamshow.com cannot be reached")
            log(f"downloading the web engine: {name} ...")
            _download(SITE + name, cache / name, log)
    cur_file.write_bytes((json.dumps({"pack": pack}) + "\n").encode("utf-8"))      # (bytes: LF on every system)
    return {"js": cache / "index.js", "wasm": cache / "index.wasm", "pack": cache / pack}


def action_refs(v, out: set | None = None, depth: int = 0) -> set:
    """The actions a script (a plan) names anywhere in it (as the site's resolve.ts actionRefs)."""
    out = set() if out is None else out
    if depth > 40:
        return out
    if isinstance(v, list):
        for x in v:
            action_refs(x, out, depth + 1)
    elif isinstance(v, dict):
        for k, x in v.items():
            if k in ACTION_KEYS and isinstance(x, str):
                out.add(x)
            else:
                action_refs(x, out, depth + 1)
    return out


def rename_actions(v, names: dict, depth: int = 0):
    """A copy of a script (a plan) with the actions it names renamed (the master's versions)."""
    if depth > 40:
        return v
    if isinstance(v, list):
        return [rename_actions(x, names, depth + 1) for x in v]
    if isinstance(v, dict):
        return {k: (names[x] if k in ACTION_KEYS and isinstance(x, str) and x in names else rename_actions(x, names, depth + 1))
                for k, x in v.items()}
    return v


def _scripts(root: Path) -> list[Path]:
    w = World(root)
    return [p for n in w.episodes() for p in (w.episode_dir(n) / "script.json", w.episode_dir(n) / "plan.json") if p.is_file()]


def _obj(p: Path) -> dict | None:
    data, _ = read_json(p)
    return data if isinstance(data, dict) else None


def _partner(a: dict | None):
    pair = a.get("pair") if isinstance(a, dict) else None
    x = pair.get("partner") if isinstance(pair, dict) else None
    return x if isinstance(x, str) else None


def usage(root: Path, action: str) -> dict:
    """Which episodes of the folder call an action (or the other half of its pair)."""
    partner = _partner(_obj(root / "actions" / f"{action}.json"))
    ids = {action, *([partner] if partner else [])}
    w = World(root)
    eps = []
    for n in w.episodes():
        refs: set = set()
        for f in ("script.json", "plan.json"):
            action_refs(_obj(w.episode_dir(n) / f), refs)
        if refs & ids:
            t = (_obj(w.episode_dir(n) / "script.json") or {}).get("title")
            title = (t.get("ru") or t.get("en")) if isinstance(t, dict) else t
            eps.append({"n": int(n) if n.isdigit() else n, "title": str(title or f"эпизод {n}")})
    return {"episodes": eps, "scenes": 0}


def _write(target: Path, value: dict) -> None:
    bak = target.with_name(target.name + ".bak")
    if target.is_file() and not bak.exists():
        shutil.copy2(target, bak)
    target.parent.mkdir(parents=True, exist_ok=True)
    write_json(target, value, indent=1)


def adopt_things(root: Path, slug: str, value: dict, adopted: dict) -> dict:
    """«Локации»: a thing of ANOTHER place or a hand prop put into this one. The engine names such a picture from the
    set's folder upwards (`../../media/props/case.png`, `../../sets/yard/lamp.png`), while a set's pictures are files
    of its own folder (`tadam check`, the films). So the picture is copied into sets/<slug>/ and the piece names the
    copy; a name another picture holds gets a number (`_2`…). The thing keeps what it is called where it comes from (a
    hand prop's `about` of world.json, the piece's name in its own place) unless the piece has a name already.
    `adopted`: new path → where it came from. The same rule as the site's master."""
    pieces = value.get("pieces")
    if not isinstance(pieces, list):
        return value
    world = _obj(root / "world.json") or {}
    out = []
    for p in pieces:
        m = FOREIGN.match(p["image"]) if isinstance(p, dict) and isinstance(p.get("image"), str) else None
        if not m:
            out.append(p)
            continue
        src_rel = m.group(1)
        s, prop = THING_OF_SET.match(src_rel), THING_PROP.match(src_rel)
        src = root / src_rel
        if not ((s and s.group(1) != slug) or prop) or not src.is_file():
            raise MasterError(f"{src_rel}: not a picture of another location or a hand prop of this world")
        called = p.get("name")
        if not called and prop:
            about = (world.get("props") or {}).get(src_rel[len("media/"):])
            called = about.get("about") if isinstance(about, dict) else None
        if not called and s:
            there = _obj(root / "sets" / s.group(1) / "set.json") or {}
            called = next((x.get("name") for x in there.get("pieces") or [] if isinstance(x, dict) and x.get("image") == s.group(2)), None)
        data = src.read_bytes()
        for n in range(1, 100):
            stem = src.stem if n == 1 else f"{src.stem}_{n}"
            target = root / "sets" / slug / f"{stem}{src.suffix}"
            # (a picture with tiles beside it is not a thing's: never its name)
            if (target.is_file() and target.read_bytes() != data) or target.with_name(f"{stem}.tiles.json").exists():
                continue
            if not target.is_file():
                shutil.copy2(src, target)
            adopted[f"sets/{slug}/{target.name}"] = src_rel
            out.append({**p, "image": target.name, **({"name": called} if called else {})})
            break
        else:
            raise MasterError(f"{src_rel}: no free name for it in sets/{slug}")
    return {**value, "pieces": out}


def save_files(root: Path, files: dict, keep_old: list | None = None, core: bool = False) -> dict:
    """What the page saved, into the world's folder: only a world's actions and locations' set.json, JSON objects
    (with `core`: the actions into the core library). `keep_old`: «Только для новых» (see the module's doc).
    {"written": [paths], "kept": {id: version}, "removed": [paths], "adopted": {new picture: where from}}."""
    if not isinstance(files, dict) or not files:
        raise MasterError("nothing to save")
    root = root.resolve()
    for path, value in files.items():
        if not isinstance(path, str) or not SAVABLE.match(path) or not isinstance(value, dict):
            raise MasterError(f"the master saves a world's actions and locations' set.json only, as JSON objects: {path!r}")
        if path.startswith("sets/") and not (root / path).parent.is_dir():
            raise MasterError(f"no location {(root / path).parent.name}")
    lib = engine_dir() / "actions"

    def where(path: str) -> Path:
        return lib / path[len("actions/"):] if core and path.startswith("actions/") else root / path
    out: dict = {"written": [], "kept": {}, "removed": [], "adopted": {}}
    files = {path: adopt_things(root, path.split("/")[1], value, out["adopted"]) if path.startswith("sets/") else value
             for path, value in files.items()}
    keep = [] if core else [k for k in (keep_old or []) if isinstance(k, str) and f"actions/{k}.json" in files]

    # «Только для новых»: the action as it was, kept as a version, and the episodes calling it renamed onto it
    used: set = set()
    for p in _scripts(root) if keep else []:
        action_refs(_obj(p), used)
    acts = root / "actions"
    for aid in keep:
        old = _obj(acts / f"{aid}.json")
        if not old or aid not in used:
            continue                    # (nothing calls it: there is nothing old to keep)
        n = 1 + max([0] + [int(m.group(2)) for p in acts.glob(f"{aid}__v*.json") if (m := VERSION.match(p.stem)) and m.group(1) == aid])
        out["kept"][aid] = f"{aid}__v{n}"
        partner = _partner(old)
        old_b = _obj(acts / f"{partner}.json") if partner else None
        if old_b:
            out["kept"][partner] = f"{partner}__v{n}"

        def title(x: dict, fb: str) -> str:
            return f"{x['title'] if isinstance(x.get('title'), str) else fb} (версия {n})"
        frozen = {**old, "id": out["kept"][aid], "title": title(old, aid)}
        if old_b:
            frozen["pair"] = {**old["pair"], "partner": out["kept"][partner]}
            write_json(acts / f"{out['kept'][partner]}.json", {**old_b, "id": out["kept"][partner], "title": title(old_b, partner)}, indent=1)
            out["written"].append(f"actions/{out['kept'][partner]}.json")
        write_json(acts / f"{out['kept'][aid]}.json", frozen, indent=1)
        out["written"].append(f"actions/{out['kept'][aid]}.json")
    if out["kept"]:
        for p in _scripts(root):
            v = _obj(p)
            if v and action_refs(v) & set(out["kept"]):
                _write(p, rename_actions(v, out["kept"]))
                out["written"].append(p.relative_to(root).as_posix())

    for path, value in files.items():
        _write(where(path), value)
        out["written"].append(("engine/" if core and path.startswith("actions/") else "") + path)

    # a kept version nothing calls any more goes (the other half of a pair only with its first half)
    if not core and acts.is_dir():
        named = set(out["kept"].values())
        for p in _scripts(root):
            action_refs(_obj(p), named)
        for x in list(named):
            partner = _partner(_obj(acts / f"{x}.json")) if VERSION.match(x) else None
            if partner:
                named.add(partner)
        for p in sorted(acts.glob("*__v*.json")):
            if VERSION.match(p.stem) and p.stem not in named:
                p.unlink()
                out["removed"].append(f"actions/{p.name}")
    return out


def make_handler(root: Path, hero: str | None, engine: dict[str, Path], core: bool = False):
    now = {"root": root.resolve(), "hero": hero}
    stage_now: dict = {}                 # what the master page last said is on its stage (/live/now)
    takes: list = []                     # the owner's takes (Space held), the last 30: GET /live/take[/<n>]
    batch: dict = {}                     # «Передать Claude»: his takes in order, one movement (GET /live/batch)
    _batch_dir = Path(os.environ.get("TADAM_CONFIG_DIR") or Path.home() / ".tadam") / "batches"
    job: dict = {}                       # «Герои»: the new hero being drawn and cut (one at a time)

    def run_job(root: Path, body: dict) -> None:
        def phase(x: str) -> None:
            job["phase"] = x
        try:
            job["result"] = heromake.make(root, str(body.get("pattern") or ""), str(body.get("about") or ""), name=str(body.get("name") or ""),
                                          slug=str(body.get("slug") or ""), style=str(body.get("style") or ""), on_phase=phase, log=lambda _: None,
                                          hat=body["hat"] if isinstance(body.get("hat"), bool) else None,
                                          headwear=str(body.get("headwear") or ""), sex=str(body.get("sex") or ""),
                                          age=str(body.get("age") or "adult"), lower=str(body.get("lower") or ""),
                                          build=str(body.get("build") or ""), gloves=str(body.get("gloves") or "black"),
                                          lower_about=str(body.get("lower_about") or ""))
            job["phase"] = "done"
        except Exception as e:           # (whatever broke, the page says it: a drawing that does not cut, no key, the net)
            job["phase"], job["error"] = "error", str(e)[:500]
        job["seconds"] = round(time.time() - job["started"], 1)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):            # (quiet: the page asks for many files)
            pass

        def _send(self, body: bytes, ctype: str, code: int = 200) -> None:
            self.send_response(code)
            self.send_header("content-type", ctype)
            self.send_header("content-length", str(len(body)))
            self.send_header("cache-control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def _file(self, path: Path) -> None:
            if not path.is_file():
                return self._send(b"not found", "text/plain", 404)
            self._send(path.read_bytes(), TYPES.get(path.suffix.lower(), "application/octet-stream"))

        def _json(self, data, code: int = 200) -> None:
            self._send(json.dumps(data, ensure_ascii=False).encode("utf-8"), "application/json", code)

        def do_GET(self) -> None:
            p = urllib.parse.unquote(urllib.parse.urlsplit(self.path).path)
            if p in ("/", "/index.html"):
                return self._file(PAGE / "index.html")
            root = now["root"]
            if p == "/master-config.js":
                known = workshop.known_worlds(root)
                titles = [workshop.world_title(w) for w in known]
                # (two worlds of one title: the folder tells them apart)
                worlds = [{"title": t if titles.count(t) == 1 else f"{t} · {w.name}", "current": w == root} for w, t in zip(known, titles)]
                conf = {"pack": "/engine/workshop.pck", "recipe": "/recipe.json", "engine": "/lab/engine/index", "save": "/save",
                        "usage": "/usage", "title": workshop.world_title(root), "worlds": worlds, "heroes": "/hero"}
                return self._send(f"window.tadamMaster = {json.dumps(conf, ensure_ascii=False)};\n".encode("utf-8"), TYPES[".js"])
            if p == "/lab/engine/index.js":
                return self._file(engine["js"])
            if p == "/lab/engine/index.wasm":
                return self._file(engine["wasm"])
            if p == "/engine/workshop.pck":
                return self._file(engine["pack"])
            if p == "/recipe.json":
                if now["hero"] and not (root / "heroes" / now["hero"] / "puppet").is_dir():
                    now["hero"] = None          # (its folder was deleted: the page opens on another hero, not on an error)
                try:
                    recipe = workshop.web_recipe(root, now["hero"], base_url="/world", proof_url="/proof", core=core)
                    recipe["workshop"]["live"] = "/live/actions"     # (the engine looks there every second: see below)
                    return self._json(recipe)
                except Exception as e:          # (a broken world: the page says why)
                    return self._json({"error": str(e)}, 500)
            # LIVE ACTIONS (the owner, 13.12: «ты меняешь — я сразу вижу»): the actions the master edits (the core
            # library with --core, else the world's) as names and modified times; the engine asks every second and takes
            # a changed file at once (it plays again) - no page reload, no new pack.
            if p == "/live/batch":
                return self._json(batch or {"empty": "nothing handed over yet: «Передать Claude» on the master page"})
            if p == "/live/take" or p.startswith("/live/take/"):
                if not takes:
                    return self._json({"empty": "no take yet: hold Space on the master page while moving the dots"})
                want = p[len("/live/take/"):]
                if want == "list":
                    return self._json([{"n": t.get("n"), "seconds": t.get("seconds"), "poses": len(t.get("frames", [])), "at": t.get("at"), "action": t.get("action")} for t in takes])
                hit = [t for t in takes if str(t.get("n")) == want] if want else takes[-1:]
                return self._json(hit[0] if hit else {"error": f"no take {want}"}, 200 if hit else 404)
            if p == "/live/now":                 # what the owner has on the stage now (the engine posts it, Claude reads)
                return self._json(stage_now or {"empty": "the master page has not said anything yet"})
            if p == "/live/actions" or p.startswith("/live/actions/"):
                lib = (engine_dir() / "actions") if core else (root / "actions")
                name = p[len("/live/actions/"):] if p.startswith("/live/actions/") else ""
                if not name:
                    files = {f.name: str(f.stat().st_mtime_ns) for f in sorted(lib.glob("*.json")) if not f.name.endswith(".check.json")} if lib.is_dir() else {}
                    q = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
                    want = [n for n in ",".join(q.get("get", [])).split(",") if n in files]
                    # (?get=a.json,b.json: those files' texts in the same answer - one request for a whole batch)
                    texts = {n: (lib / n).read_text(encoding="utf-8") for n in want}
                    return self._json({"files": files, "texts": texts} if want else {"files": files})
                if not re.fullmatch(r"[a-z][a-z0-9_]{0,59}\.json", name):
                    return self._send(b"no", "text/plain", 403)
                return self._file(lib / name)
            if p == "/usage":
                q = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
                aid = (q.get("action") or [""])[0]
                return self._json({"episodes": [], "scenes": 0} if core else usage(root, aid))
            if p.startswith("/proof/"):
                base = proof.root().resolve()
                target = (base / p[len("/proof/"):]).resolve()
                if not target.is_relative_to(base):
                    return self._send(b"no", "text/plain", 403)
                return self._file(target)
            if p == "/hero/patterns":
                heroes = sorted(d.name for d in (root / "heroes").iterdir() if (d / "puppet" / "portrait.png").is_file()) if (root / "heroes").is_dir() else []
                try:
                    default = heromake.style_picture(root).relative_to(root).as_posix()
                except heromake.HeroMakeError:
                    default = ""
                return self._json({"patterns": [{**x, "scheme": f"/hero/pattern/{x['id']}.png"} for x in heromake.patterns()],
                                   "styles": heroes, "style": default, "price": heromake.PRICE_USD,
                                   "key": bool(os.environ.get("GOOGLE_GEMINI_KEY") or os.environ.get("TADAM_HERO_REPLAY")),
                                   "namer": bool(os.environ.get("DEEPSEEK_API_KEY"))})
            m = re.fullmatch(r"/hero/pattern/([a-z0-9-]{1,40})\.png", p)
            if m:
                return self._file(heromake.PATTERNS / m.group(1) / "scheme.png")
            m = re.fullmatch(r"/hero/size/([a-z][a-z0-9_]{0,40})", p)
            if m:
                try:
                    return self._json(heromake.size_of(root, m.group(1)))
                except heromake.HeroMakeError as e:
                    return self._json({"error": str(e)}, 404)
            if p == "/hero/job":
                if not job:
                    return self._json({"phase": "none"})
                return self._json({**job, "seconds": job.get("seconds") or round(time.time() - job["started"], 1)})
            if p.startswith("/world/"):
                target = (root / p[len("/world/"):]).resolve()
                if not target.is_relative_to(root):
                    return self._send(b"no", "text/plain", 403)
                return self._file(target)
            target = (PAGE / p.lstrip("/")).resolve()
            if not target.is_relative_to(PAGE):
                return self._send(b"no", "text/plain", 403)
            return self._file(target)

        def do_POST(self) -> None:
            p = urllib.parse.urlsplit(self.path).path
            if p not in ("/save", "/switch", "/live/now", "/live/take", "/live/batch", "/hero/make", "/hero/open", "/hero/size"):
                return self._send(b"not found", "text/plain", 404)
            try:
                n = int(self.headers.get("content-length") or 0)
                body = json.loads(self.rfile.read(min(n, 8 << 20)).decode("utf-8")) if n else {}
                if p == "/live/batch":
                    batch.clear()
                    batch.update(body if isinstance(body, dict) else {})
                    batch["at"] = time.strftime("%H:%M:%S")
                    try:                     # (kept on disk too, every one: a restart of the master lost his takes)
                        _batch_dir.mkdir(parents=True, exist_ok=True)
                        write_json(_batch_dir / ("batch-%s.json" % time.strftime("%Y%m%d-%H%M%S")), batch, indent=None)
                    except OSError:
                        pass
                    return self._json({"ok": True})
                if p == "/live/take":
                    if isinstance(body, dict) and isinstance(body.get("frames"), list):
                        body["at"] = time.strftime("%H:%M:%S")
                        takes.append(body)
                        del takes[:-30]
                    return self._json({"ok": True})
                if p == "/live/now":
                    stage_now.clear()
                    stage_now.update(body if isinstance(body, dict) else {})
                    stage_now["at"] = time.strftime("%H:%M:%S")
                    return self._json({"ok": True})
                if p == "/hero/make":
                    if job.get("phase") in ("draw", "cut"):
                        raise MasterError("a hero is being made already: wait for it")
                    if not isinstance(body, dict):
                        raise MasterError("nothing asked")
                    job.clear()
                    job.update({"phase": "draw", "started": time.time(), "ask": {k: body.get(k) for k in ("pattern", "about", "name", "style", "slug", "hat", "headwear", "sex", "age", "lower", "lower_about", "build", "gloves")}})
                    threading.Thread(target=run_job, args=(now["root"], body), daemon=True).start()
                    return self._json({"ok": True})
                if p == "/hero/size":
                    if job.get("phase") in ("draw", "cut"):
                        raise MasterError("a hero is being made: wait for it")
                    if not isinstance(body, dict):
                        raise MasterError("nothing asked")
                    num = lambda k: float(body[k]) if isinstance(body.get(k), (int, float)) else None
                    return self._json(heromake.resize(now["root"], str(body.get("slug") or ""), num("height"), num("width"), log=lambda s: None,
                                                      gloves=body["gloves"] if isinstance(body.get("gloves"), str) else None,
                                                      neck=body["neck"] if isinstance(body.get("neck"), str) else None))
                if p == "/hero/open":
                    slug = body.get("slug") if isinstance(body, dict) else None
                    if not isinstance(slug, str) or not re.fullmatch(r"[a-z][a-z0-9_]{0,40}", slug) or not (now["root"] / "heroes" / slug / "hero.json").is_file():
                        raise MasterError("no such hero")
                    now["hero"] = slug
                    return self._json({"ok": True})
                if p == "/switch":
                    worlds = workshop.known_worlds(now["root"])
                    i = body.get("n")
                    if not isinstance(i, int) or not 0 <= i < len(worlds):
                        raise MasterError("no such world")
                    now["root"], now["hero"] = worlds[i].resolve(), None
                    workshop.remember(now["root"])
                    return self._json({"world": workshop.world_title(now["root"])})
                return self._json(save_files(now["root"], body.get("files"), body.get("keepOld"), core=core))
            except (MasterError, heromake.HeroMakeError, ValueError) as e:
                return self._json({"error": str(e)}, 400)

    return Handler


def serve(root: Path | str, hero: str | None = None, port: int = 0, open_browser: bool = True, pack: str | None = None,
          core: bool = False, log=print) -> None:
    root = Path(root)
    if not (root / "world.json").is_file():
        raise MasterError(f"{root} is not a world folder (no world.json)")
    engine = ensure_engine(log)
    if pack:
        engine["pack"] = Path(pack).resolve()
        if not engine["pack"].is_file():
            raise MasterError(f"no pack {pack}")
    workshop.remember(root)
    server = ThreadingHTTPServer(("127.0.0.1", port), make_handler(root, hero, engine, core))
    url = f"http://127.0.0.1:{server.server_port}/#master"
    log(f"the master mode of {workshop.world_title(root) or root.name}: {url}  (Ctrl+C to stop)")
    if open_browser:
        webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
