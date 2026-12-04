"""THE MASTER MODE ON YOUR OWN COMPUTER (docs/master-mode-tz.md М6): `tadam master [hero]` opens the workshop of the
browser — the same page as the studio's «Режим мастера» — on the world folder, and what it saves (a world's action,
a location's set.json) is written into the folder itself. Nothing goes to the server: `tadam push` sends it as usual.

A small server on 127.0.0.1 serves:
    /                     the page (data/master/, built from the studio's sandbox)
    /master-config.js     where the page finds the engine, the recipe and the save
    /lab/engine/index.*   the web engine, downloaded from tadamshow.com once and kept (~/.tadam/web-engine/): offline after
    /engine/workshop.pck  its pack (the site's current one, or --pack <file>)
    /recipe.json          workshop.web_recipe: the world's files and the workshop's config
    /world/<path>         the world's files
    POST /save            {"files": {path: json}} → written into the folder (actions/<id>.json, sets/<slug>/set.json only;
                          the file as it was kept once as <file>.bak)
"""
from __future__ import annotations

import json
import re
import shutil
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from tadam import workshop
from tadam.world import write_json

SITE = "https://tadamshow.com/lab/engine/"
PAGE = Path(__file__).resolve().parent / "data" / "master"
SAVABLE = re.compile(r"^(actions/[a-z][a-z0-9_]{0,59}\.json|sets/[a-z0-9][a-z0-9_-]{0,59}/set\.json)$")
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
    cur_file.write_text(json.dumps({"pack": pack}) + "\n", encoding="utf-8")
    return {"js": cache / "index.js", "wasm": cache / "index.wasm", "pack": cache / pack}


def save_files(root: Path, files: dict) -> list[str]:
    """What the page saved, into the world's folder: only a world's actions and locations' set.json, JSON objects."""
    if not isinstance(files, dict) or not files:
        raise MasterError("nothing to save")
    out = []
    for path, value in files.items():
        if not isinstance(path, str) or not SAVABLE.match(path) or not isinstance(value, dict):
            raise MasterError(f"the master saves a world's actions and locations' set.json only, as JSON objects: {path!r}")
        target = (root / path).resolve()
        if not target.is_relative_to(root.resolve()):
            raise MasterError(f"outside the world: {path!r}")
        if path.startswith("sets/") and not target.parent.is_dir():
            raise MasterError(f"no location {target.parent.name}")
        bak = target.with_name(target.name + ".bak")
        if target.is_file() and not bak.exists():
            shutil.copy2(target, bak)
        target.parent.mkdir(parents=True, exist_ok=True)
        write_json(target, value, indent=1)
        out.append(path)
    return out


def make_handler(root: Path, hero: str | None, engine: dict[str, Path]):
    root = root.resolve()
    title = workshop.world_title(root)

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
            if p == "/master-config.js":
                conf = {"pack": "/engine/workshop.pck", "recipe": "/recipe.json", "engine": "/lab/engine/index", "save": "/save", "title": title}
                return self._send(f"window.tadamMaster = {json.dumps(conf, ensure_ascii=False)};\n".encode("utf-8"), TYPES[".js"])
            if p == "/lab/engine/index.js":
                return self._file(engine["js"])
            if p == "/lab/engine/index.wasm":
                return self._file(engine["wasm"])
            if p == "/engine/workshop.pck":
                return self._file(engine["pack"])
            if p == "/recipe.json":
                try:
                    return self._json(workshop.web_recipe(root, hero, base_url="/world"))
                except Exception as e:          # (a broken world: the page says why)
                    return self._json({"error": str(e)}, 500)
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
            if urllib.parse.urlsplit(self.path).path != "/save":
                return self._send(b"not found", "text/plain", 404)
            try:
                n = int(self.headers.get("content-length") or 0)
                body = json.loads(self.rfile.read(min(n, 8 << 20)).decode("utf-8")) if n else {}
                return self._json({"written": save_files(root, body.get("files"))})
            except (MasterError, ValueError) as e:
                return self._json({"error": str(e)}, 400)

    return Handler


def serve(root: Path | str, hero: str | None = None, port: int = 0, open_browser: bool = True, pack: str | None = None,
          log=print) -> None:
    root = Path(root)
    if not (root / "world.json").is_file():
        raise MasterError(f"{root} is not a world folder (no world.json)")
    engine = ensure_engine(log)
    if pack:
        engine["pack"] = Path(pack).resolve()
        if not engine["pack"].is_file():
            raise MasterError(f"no pack {pack}")
    server = ThreadingHTTPServer(("127.0.0.1", port), make_handler(root, hero, engine))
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
