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
    assert out["written"] == ["actions/sigh_deep.json", "sets/room/set.json"] and out["kept"] == {}
    assert json.loads((root / "actions" / "sigh_deep.json").read_text(encoding="utf-8"))["id"] == "sigh_deep"
    assert json.loads((root / "sets" / "room" / "set.json").read_text(encoding="utf-8"))["floor"] == 0.8
    assert json.loads((root / "sets" / "room" / "set.json.bak").read_text(encoding="utf-8"))["floor"] == 0.9
    master.save_files(root, {"sets/room/set.json": {"background": "room.png", "floor": 0.7}})
    assert json.loads((root / "sets" / "room" / "set.json.bak").read_text(encoding="utf-8"))["floor"] == 0.9   # (kept once)
    for bad in [{"heroes/x/hero.json": {}}, {"../evil.json": {}}, {"actions/../../x.json": {}}, {"actions/X.json": {}},
                {"sets/nowhere/set.json": {}}, {"actions/a.json": [1, 2]}, {}]:
        with pytest.raises(master.MasterError):
            master.save_files(root, bad)


def test_a_thing_of_another_place_or_a_hand_prop_becomes_the_places_own(tmp_path):
    root = _world(tmp_path)
    (root / "sets" / "yard").mkdir()
    (root / "media" / "props").mkdir(parents=True)
    (root / "world.json").write_text(json.dumps({"slug": "w", "title": {"ru": "Мир"}, "props": {"props/case.png": {"about": {"ru": "чемодан", "en": "case"}}}}), encoding="utf-8")
    (root / "sets" / "yard" / "set.json").write_text(json.dumps({"background": "yard.png", "pieces": [{"id": "lamp", "image": "lamp.png", "name": "фонарь"}, {"id": "desk", "image": "desk.png"}]}), encoding="utf-8")
    for path, data in [("sets/yard/lamp.png", b"lamp"), ("sets/yard/desk.png", b"yard desk"), ("sets/room/desk.png", b"room desk"), ("media/props/case.png", b"case")]:
        (root / path).write_bytes(data)
    saved = {"background": "room.png", "pieces": [
        {"id": "desk", "image": "desk.png"},
        {"id": "t1", "image": "../../sets/yard/lamp.png", "rect": [0.1, 0.5, 0.1, 0.2]},
        {"id": "t2", "image": "../../media/props/case.png", "rect": [0.3, 0.6, 0.1, 0.1]},
        {"id": "t3", "image": "../../sets/yard/desk.png", "name": "стол со двора"}]}
    out = master.save_files(root, {"sets/room/set.json": saved})
    assert out["adopted"] == {"sets/room/lamp.png": "sets/yard/lamp.png", "sets/room/case.png": "media/props/case.png", "sets/room/desk_2.png": "sets/yard/desk.png"}
    st = json.loads((root / "sets" / "room" / "set.json").read_text(encoding="utf-8"))
    assert [p["image"] for p in st["pieces"]] == ["desk.png", "lamp.png", "case.png", "desk_2.png"]
    assert [p.get("name") for p in st["pieces"]] == [None, "фонарь", {"ru": "чемодан", "en": "case"}, "стол со двора"]
    assert st["pieces"][1]["rect"] == [0.1, 0.5, 0.1, 0.2]
    assert (root / "sets" / "room" / "lamp.png").read_bytes() == b"lamp" and (root / "sets" / "room" / "desk_2.png").read_bytes() == b"yard desk"
    assert (root / "sets" / "room" / "desk.png").read_bytes() == b"room desk"            # (the place's own desk is not touched)
    # saved again as the page has it now: nothing is copied a second time
    again = master.save_files(root, {"sets/room/set.json": st})
    assert again["adopted"] == {} and sorted(p.name for p in (root / "sets" / "room").glob("*.png")) == ["case.png", "desk.png", "desk_2.png", "lamp.png"]
    for bad in ["../../world.json", "../../sets/room/desk.png", "../../sets/yard/nothing.png", "../../../secret.txt", "../../heroes/x/head.png", "../../media/music/a.mp3"]:
        with pytest.raises(master.MasterError):
            master.save_files(root, {"sets/room/set.json": {"background": "room.png", "pieces": [{"id": "x", "image": bad}]}})


def test_the_server_serves_the_world_its_recipe_and_nothing_outside(tmp_path, monkeypatch):
    root = _world(tmp_path)
    eng = tmp_path / "eng"
    eng.mkdir()
    for n in ("index.js", "index.wasm", "film-1.pck"):
        (eng / n).write_bytes(b"x")
    monkeypatch.setattr(master.workshop, "web_recipe", lambda r, h, base_url, proof_url, core: {"files": [], "workshop": {"world": "user://world"}})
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


def _episode(root: Path, n: int, script: dict) -> None:
    d = root / "episodes" / str(n)
    d.mkdir(parents=True)
    (d / "script.json").write_text(json.dumps(script, ensure_ascii=False), encoding="utf-8")


def test_only_for_new_keeps_the_old_as_a_version_and_renames_the_episodes(tmp_path):
    root = _world(tmp_path)
    acts = root / "actions"
    (acts / "hug.json").write_text(json.dumps({"id": "hug", "title": "обнять", "pair": {"partner": "hug_b"}, "phases": [1]}), encoding="utf-8")
    (acts / "hug_b.json").write_text(json.dumps({"id": "hug_b", "partner_only": True, "phases": [1]}), encoding="utf-8")
    (acts / "nod.json").write_text(json.dumps({"id": "nod", "phases": [1]}), encoding="utf-8")
    _episode(root, 1, {"title": {"ru": "Первая"}, "shots": [{"beats": [{"do": "hug"}, {"react": "nod"}]}]})
    _episode(root, 2, {"title": {"ru": "Вторая"}, "shots": [{"beats": [{"do": "wave"}]}]})
    assert master.usage(root, "hug") == {"episodes": [{"n": 1, "title": "Первая"}], "scenes": 0}
    assert master.usage(root, "wave")["episodes"] == [{"n": 2, "title": "Вторая"}]

    out = master.save_files(root, {"actions/hug.json": {"id": "hug", "phases": [2]}}, keep_old=["hug", "nod"])
    assert out["kept"] == {"hug": "hug__v1", "hug_b": "hug_b__v1"}          # (nod is not saved anew: nothing to keep)
    old = json.loads((acts / "hug__v1.json").read_text(encoding="utf-8"))
    assert old["phases"] == [1] and old["pair"]["partner"] == "hug_b__v1" and old["title"] == "обнять (версия 1)"
    assert json.loads((acts / "hug.json").read_text(encoding="utf-8"))["phases"] == [2]
    s1 = json.loads((root / "episodes" / "1" / "script.json").read_text(encoding="utf-8"))
    assert s1["shots"][0]["beats"] == [{"do": "hug__v1"}, {"react": "nod"}]

    # again: the next version; the first one is still called by episode 1, so it stays
    out = master.save_files(root, {"actions/hug.json": {"id": "hug", "phases": [3]}}, keep_old=["hug"])
    assert out["kept"] == {}                                               # (nothing calls «hug» itself any more)
    # «Обновить везде» on a version nobody calls any more: it goes
    (root / "episodes" / "1" / "script.json").write_text(json.dumps({"shots": [{"beats": [{"do": "hug"}]}]}), encoding="utf-8")
    out = master.save_files(root, {"actions/hug.json": {"id": "hug", "phases": [4]}})
    assert sorted(out["removed"]) == ["actions/hug__v1.json", "actions/hug_b__v1.json"]
    assert not (acts / "hug__v1.json").exists()


def test_core_saves_actions_into_the_library(tmp_path, monkeypatch):
    root = _world(tmp_path)
    eng = tmp_path / "engine"
    (eng / "actions").mkdir(parents=True)
    monkeypatch.setattr(master, "engine_dir", lambda: eng)
    out = master.save_files(root, {"actions/bow_deep.json": {"id": "bow_deep"}, "sets/room/set.json": {"background": "room.png"}}, keep_old=["bow_deep"], core=True)
    assert out["written"] == ["engine/actions/bow_deep.json", "sets/room/set.json"] and out["kept"] == {}
    assert (eng / "actions" / "bow_deep.json").is_file() and not (root / "actions" / "bow_deep.json").exists()
