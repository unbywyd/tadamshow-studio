"""The focus and the set pieces in the checks: a cue on a phrase counts the SPEAKER's phrases (resolve), and the
engine's --check finds a talker behind a set piece (covered), a hidden listener (hidden), a talker out of focus
(soft) and a focus pulled onto a hero nobody sees (focus_hidden). The engine part needs Godot 4.7."""
from __future__ import annotations

import json

import pytest

from tadam import doctor, engine, resolve
from tadam.world import World, read_json, write_json

needs_godot = pytest.mark.skipif(doctor.find_godot(doctor.System())[0] is None, reason="Godot 4.7 is not installed")


def _script(w: World) -> dict:
    s, _ = read_json(w.episode_dir("1") / "script.json")
    return s


def test_a_phrase_cue_counts_the_speakers_phrases(world):
    w = World(world)
    s = _script(w)
    s["shots"][0]["camera"] = [{"phrase": 2, "focus": "det", "time": 0.5},       # no who: the speaker's
                               {"phrase": 1, "who": "det", "do": "nod"},           # a listener's move on the line
                               {"phrase": 1, "who": "cow", "do": "nod"},           # the speaker's own: as it was
                               {"phrase": 1, "voice": "det", "do": "nod"},         # said: kept
                               {"at": 1, "camera": "close", "on": "cow"}]          # no phrase: nothing added
    scene = resolve.shot_scene(w, s, s["shots"][0])
    assert [ln.get("voice") for ln in scene["script"] if "camera" in ln or "do" in ln or "focus" in ln] == \
        ["cow", "cow", None, "det", None]


def _big_piece(w: World) -> None:
    """A wall-sized crate between the front of the stage and the depth: whoever stands deep is behind it."""
    sd = w.root / "sets" / "barn"
    st = json.loads((sd / "set.json").read_text(encoding="utf-8"))
    st["pieces"] = [{"id": "crate", "image": "crate.png", "rect": [0.0, 0.05, 1.0, 0.68], "base": 0.8}]
    write_json(sd / "set.json", st)


def _problems(w: World, s: dict, shot_id: str) -> dict:
    write_json(w.episode_dir("1") / "script.json", s)
    for d in resolve.write_scenes(w, "1", s):
        if d.name == shot_id:
            spec, _ = read_json(d / "scene.json")
            res = engine.run_check(d, float(spec.get("seconds", 3)), timeout=300)
            assert res is not None, "the engine did not play the scene to its end"
            return res.get("problems", {})
    raise AssertionError(f"no scene {shot_id}")


@needs_godot
def test_the_engine_finds_a_talker_behind_a_piece_and_a_hidden_listener(world):
    w = World(world)
    _big_piece(w)
    s = _script(w)
    s["shots"][0]["actors"] = [{"id": "cow", "x": 0.35, "depth": 0.6}, {"id": "det", "x": 0.7, "depth": 0.7}]
    got = _problems(w, s, "sh1")
    assert "covered|cow" in got and "hidden|det" in got, got
    # in front of the piece: nothing to say
    s["shots"][0]["actors"] = [{"id": "cow", "x": 0.35, "depth": 0.0}, {"id": "det", "x": 0.7, "depth": 0.05}]
    got = _problems(w, s, "sh1")
    assert not any(k.split("|")[0] in ("covered", "hidden") for k in got), got


@needs_godot
def test_the_engine_finds_a_soft_talker_and_a_focus_on_a_hidden_hero(world):
    w = World(world)
    _big_piece(w)
    s = _script(w)
    sh = s["shots"][0]
    sh["actors"] = [{"id": "cow", "x": 0.4, "depth": 0.0}, {"id": "det", "x": 0.7, "depth": 0.7}]
    sh["focus"] = {"on": "cow", "aperture": 1.5}
    sh["camera"] = [{"at": 0, "camera": "two", "on": ["cow", "det"]}, {"at": 0.1, "focus": "det", "time": 0.2}]
    got = _problems(w, s, "sh1")
    assert "soft|cow" in got and "focus_hidden|det" in got, got
    # the focus stays on the one who speaks: neither
    sh["camera"] = [{"at": 0, "camera": "two", "on": ["cow", "det"]}]
    got = _problems(w, s, "sh1")
    assert "soft|cow" not in got and "focus_hidden|det" not in got, got
