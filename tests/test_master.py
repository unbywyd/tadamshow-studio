"""`tadam master` (docs/master-mode-tz.md М6): the master mode of the browser on a world folder — what it saves goes
into the folder (only a world's actions and locations' set.json, the old file kept once as .bak), nothing outside
the world is served, the page finds its config and recipe."""
import json
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

import pytest

from tadam import master


def _world(tmp_path: Path) -> Path:
    root = tmp_path / "w"
    (root / "sets" / "room").mkdir(parents=True)
    (root / "actions").mkdir()
    (root / "world.json").write_text(json.dumps({"slug": "w", "title": {"ru": "Мир"}}), encoding="utf-8")
    (root / "sets" / "room" / "set.json").write_text(json.dumps({"background": "room.png", "floor": 0.9}), encoding="utf-8")
    (tmp_path / "secret.txt").write_text("no", encoding="utf-8")
    return root


def test_save_writes_only_what_the_master_may(tmp_path):
    root = _world(tmp_path)
    out = master.save_files(root, {"actions/sigh_deep.json": {"id": "sigh_deep", "phases": []},
                                   "sets/room/set.json": {"background": "room.png", "floor": 0.8}})
    assert out == ["actions/sigh_deep.json", "sets/room/set.json"]
    assert json.loads((root / "actions" / "sigh_deep.json").read_text(encoding="utf-8"))["id"] == "sigh_deep"
    assert json.loads((root / "sets" / "room" / "set.json").read_text(encoding="utf-8"))["floor"] == 0.8
    assert json.loads((root / "sets" / "room" / "set.json.bak").read_text(encoding="utf-8"))["floor"] == 0.9
    master.save_files(root, {"sets/room/set.json": {"background": "room.png", "floor": 0.7}})
    assert json.loads((root / "sets" / "room" / "set.json.bak").read_text(encoding="utf-8"))["floor"] == 0.9   # (kept once)
    for bad in [{"heroes/x/hero.json": {}}, {"../evil.json": {}}, {"actions/../../x.json": {}}, {"actions/X.json": {}},
                {"sets/nowhere/set.json": {}}, {"actions/a.json": [1, 2]}, {}]:
        with pytest.raises(master.MasterError):
            master.save_files(root, bad)


def test_the_server_serves_the_world_its_recipe_and_nothing_outside(tmp_path, monkeypatch):
    root = _world(tmp_path)
    eng = tmp_path / "eng"
    eng.mkdir()
    for n in ("index.js", "index.wasm", "film-1.pck"):
        (eng / n).write_bytes(b"x")
    monkeypatch.setattr(master.workshop, "web_recipe", lambda r, h, base_url: {"files": [], "workshop": {"world": "user://world"}})
    server = ThreadingHTTPServer(("127.0.0.1", 0), master.make_handler(root, None, {"js": eng / "index.js", "wasm": eng / "index.wasm", "pack": eng / "film-1.pck"}))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}"
    try:
        get = lambda p: urllib.request.urlopen(base + p, timeout=5)
        assert "window.tadamMaster" in get("/master-config.js").read().decode("utf-8")
        assert json.loads(get("/recipe.json").read())["workshop"]["world"] == "user://world"
        assert json.loads(get("/world/sets/room/set.json").read())["floor"] == 0.9
        assert get("/lab/engine/index.wasm").headers["content-type"] == "application/wasm"
        for p in ("/world/../secret.txt", "/world/%2e%2e/secret.txt", "/../secret.txt"):
            with pytest.raises(urllib.error.HTTPError) as e:
                get(p)
            assert e.value.code in (403, 404)
        req = urllib.request.Request(base + "/save", data=json.dumps({"files": {"actions/a.json": {"id": "a"}}}).encode(), headers={"content-type": "application/json"})
        assert json.loads(urllib.request.urlopen(req, timeout=5).read())["written"] == ["actions/a.json"]
        req = urllib.request.Request(base + "/save", data=json.dumps({"files": {"world.json": {}}}).encode(), headers={"content-type": "application/json"})
        with pytest.raises(urllib.error.HTTPError) as e:
            urllib.request.urlopen(req, timeout=5)
        assert e.value.code == 400
    finally:
        server.shutdown()
