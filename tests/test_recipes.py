"""The plan of an episode in recipes (tadam/recipes.py, `tadam plan`): a plan becomes a script that passes the check,
the series' frame comes from the world's other episode, the direction notes say what a film lacks, mistakes are named."""
from __future__ import annotations

import json

import pytest

from tadam import check, cli, doctor, recipes
from tadam.world import World, read_json, write_json

needs_godot = pytest.mark.skipif(doctor.find_godot(doctor.System())[0] is None, reason="Godot 4.7 is not installed")

SOUNDS = {"tick", "whoosh", "typewriter"}


def _lines():
    ln = lambda who, ru, en, hint: {"who": who, "text": {"ru": ru, "en": en}, "hint": {"ru": hint, "en": hint}}
    return {
        "det-1": ln("det", "Ночью пропала луна.", "The moon went missing.", "Сонно, без чувств"),
        "cow-1": ln("cow", "Я ничего не видела. Почти ничего.", "I saw nothing. Almost nothing.", "Невинно"),
        "det-2": ln("det", "Почти это сколько?", "Almost is how much?", "Подозрительно"),
        "cow-2": ln("cow", "Она ушла сама.", "She left on her own.", "Спокойно"),
        "det-3": ln("det", "Где?", "Where?", "Резко"),
        "cow-3": ln("cow", "Это не моя луна.", "It is not my moon.", "Тихо, глядя прямо"),
    }


def good_plan():
    return {
        "title": {"ru": "Луна", "en": "The Moon"}, "logline": {"ru": "Пропала луна.", "en": "The moon is gone."},
        "lines": _lines(),
        "shots": [
            {"id": "n0", "recipe": "opening", "narration": {"ru": "Этой ночью пропала луна.", "en": "Tonight the moon went missing."}},
            {"id": "t", "recipe": "title"},
            {"id": "a1", "recipe": "silence", "who": ["det", "cow"]},
            {"id": "s1", "recipe": "portrait", "say": "det-1"},
            {"id": "a2", "recipe": "insert", "spot": "crate", "sound": "tick"},
            {"id": "s2", "recipe": "over_shoulder", "say": "cow-1", "listener": "det"},
            {"id": "s3", "recipe": "looks_down", "say": "det-2"},
            {"id": "a3", "recipe": "reaction", "who": "cow", "do": "think"},
            {"id": "s4", "recipe": "two", "say": "cow-2", "listener": "det", "react": "nod"},
            {"id": "s5", "recipe": "whip", "say": "det-3", "to": "cow"},
            {"id": "a4", "recipe": "insert", "spot": "room"},
            {"id": "s6", "recipe": "pause_hit", "say": "cow-3"},
            {"id": "e", "recipe": "end", "kicker": {"ru": "Продолжение следует", "en": "To be continued"}},
        ],
    }


def test_a_plan_becomes_a_script_that_passes_the_check(world, capsys):
    w = World(world)
    script, notes = recipes.expand(good_plan(), w, "2", SOUNDS)
    assert [n for n in notes if n.level in ("error", "direction")] == [], notes
    # the series' frame is the first episode's: its set, music, cast
    assert script["film"]["set"] == "barn" and script["film"]["music"]["file"] == "theme.mp3"
    assert set(script["cast"]) == {"cow", "det"}
    # every line a step, every hero a listening step and the first instruction
    keys = {s["key"] for r in script["roles"].values() for s in r}
    assert {"det-1", "cow-1", "det-2", "cow-2", "det-3", "cow-3", "cow-listen", "det-listen", "cow-0", "det-0"} <= keys
    # a line said over a shoulder: the speaker at x 0.42 looks at the listener at 0.6, so the person looks at the LEFT
    # mark; two sentences: on the second the eyes go to the lens
    cow1 = next(s for s in script["roles"]["cow"] if s["key"] == "cow-1")
    assert cow1["look"][0] == {"target": "mark_left"} and cow1["look"][1]["target"] == "lens" and cow1["phrases"] == 2
    # the hint is the plan's feeling plus the technical half
    assert cow1["hint"]["ru"].startswith("Невинно") and "метке" in cow1["hint"]["ru"]
    # a hero who speaks is filmed from the head to the knees; close only for the hit
    s1 = next(s for s in script["shots"] if s["id"] == "s1")
    assert s1["camera"][-1]["camera"] == "knees"
    closes = [s["id"] for s in script["shots"] if any(c.get("camera") == "close" and c.get("on") == "cow" for c in s.get("camera", []))]
    assert closes == ["s6"]
    # the title card names the series and this episode
    t = next(s for s in script["shots"] if s["id"] == "t")
    assert t["card"]["sub"]["ru"] == "Луна" and t["card"]["kicker"]["ru"] == "Серия 2"
    # through the command: script.json and episode.json written, the check passes
    write_json(w.episode_dir("2") / "plan.json", good_plan())
    assert cli.main(["--world", str(world), "plan", "2"]) == 0, capsys.readouterr().out
    ep, _ = read_json(w.episode_dir("2") / "episode.json")
    assert ep["title"]["ru"] == "Луна" and ep["logline"]["ru"] == "Пропала луна."   # (the world speaks ru only: no en)
    assert cli.main(["--world", str(world), "check", "2"]) == 0, capsys.readouterr().out


def test_mirror_flips_the_pair_and_the_mark(world):
    p = good_plan()
    p["shots"][5]["mirror"] = True
    script, _ = recipes.expand(p, World(world), "2", SOUNDS)
    cow1 = next(s for s in script["roles"]["cow"] if s["key"] == "cow-1")
    assert cow1["look"][0] == {"target": "mark_right"}


def test_the_direction_notes_say_what_the_film_lacks(world):
    p = good_plan()
    p["shots"] = [{"id": f"s{i}", "recipe": "portrait", "say": k} for i, k in enumerate(_lines())]
    _, notes = recipes.expand(p, World(world), "2", SOUNDS)
    said = " | ".join(n.message for n in notes if n.level == "direction")
    for words in ("opening", "`title`", "`end`", "wordless", "four lines in a row", "two `portrait` in a row",
                  "no `insert`", "no `silence`", "no hit", "4 different line recipes"):
        assert words in said, (words, said)


def test_mistakes_are_named_and_nothing_is_written(world, capsys):
    w = World(world)
    p = good_plan()
    p["shots"] += [{"id": "x1", "recipe": "dolly"}, {"id": "x2", "recipe": "portrait", "say": "det-1"},
                   {"id": "x3", "recipe": "silence", "who": ["moose"]}, {"id": "x4", "recipe": "insert", "spot": "moon"},
                   {"id": "x5", "recipe": "insert", "spot": "crate", "sound": "boom"}, {"id": "x1", "recipe": "title"}]
    _, notes = recipes.expand(p, w, "2", SOUNDS)
    errs = " | ".join(n.message for n in notes if n.level == "error")
    for words in ('unknown recipe "dolly"', 'line "det-1" is said already', '"moose" is not a cast key',
                  'no spot "moon"', 'no sound "boom"', "two shots with one id"):
        assert words in errs, (words, errs)
    write_json(w.episode_dir("2") / "plan.json", p)
    assert cli.main(["--world", str(world), "plan", "2"]) == 1
    assert "nothing written" in capsys.readouterr().out
    assert not (w.episode_dir("2") / "script.json").exists()


def test_spots_of_the_set_and_the_recipes_list(world, capsys):
    w = World(world)
    st, _ = read_json(w.root / "sets" / "barn" / "set.json")
    st["spots"] = {"door": {"about": {"ru": "дверь сарая"}, "from": [0.5, 0.5, 2.0], "to": [0.5, 0.5, 2.4], "sound": "tick"},
                   "crate": {"about": {"ru": "ящик"}}}
    write_json(w.root / "sets" / "barn" / "set.json", st)
    e = recipes.Expander({}, w, "2", SOUNDS)
    sp = e.spots()
    assert sp["door"]["sound"] == "tick" and sp["crate"]["about"]["ru"] == "ящик" and "from" in sp["crate"]
    assert cli.main(["--world", str(world), "plan", "2", "--recipes"]) == 0
    out = json.loads(capsys.readouterr().out)
    assert out["spots"]["door"] == "дверь сарая" and "over_shoulder" in out["recipes"]["with a line"]


@needs_godot
def test_a_planned_episode_passes_the_engine_check(world, capsys):
    w = World(world)
    write_json(w.episode_dir("2") / "plan.json", good_plan())
    assert cli.main(["--world", str(world), "plan", "2"]) == 0
    capsys.readouterr()
    assert cli.main(["--world", str(world), "check", "2", "--engine"]) == 0, capsys.readouterr().out


def test_props_are_held_as_world_json_says(world, capsys):
    """world.json `props`: the size, grip and angle of a picture of media/ in a hand, the same in the kit as on the
    server (resolve.ts); a prop with no words gets the defaults; a plan's prop goes into the speaker's hand."""
    from tadam import resolve
    w = World(world)
    (w.root / "media" / "props").mkdir(parents=True, exist_ok=True)
    src = next((w.root / "sets" / "barn").glob("*.png"))
    for n in ("cup", "key"):
        (w.root / "media" / "props" / f"{n}.png").write_bytes(src.read_bytes())
    wj, _ = read_json(w.root / "world.json")
    wj["props"] = {"props/cup.png": {"about": {"ru": "чашка"}, "fit": 0.38, "grip": [0.9, 0.36], "hold": "keep"},
                   "props/gone.png": {"fit": 0.5}}
    write_json(w.root / "world.json", wj)
    cup = resolve.prop_item(w, "props/cup.png", "det", 0.4)
    assert cup["card"].endswith("media/props/cup") and cup["held"] == {"who": "det", "hand": "right"}
    assert cup["def"] == {"title": "props/cup.png", "fit": 0.38, "grip": [0.9, 0.36], "hold": "keep", "bounce": 0.1}
    key = resolve.prop_item(w, "props/key.png", "det", None)
    assert (key["def"]["fit"], key["def"]["grip"], key["def"]["hold"], key["x"]) == (0.5, [0.5, 0.5], "keep", 0.5)
    # the check: a props entry names a picture that is not there
    issues = check.check_world(w.root)
    assert any(i.code == "media_missing" and "props.props/gone.png" in i.where for i in issues), issues
    # a plan's prop: in the hand of the one who speaks; an unknown one is an error
    p = good_plan()
    p["shots"][6]["prop"] = "props/cup.png"                    # s3: looks_down, det says det-2
    p["shots"][5]["prop"] = "props/moon.png"
    script, notes = recipes.expand(p, w, "2", SOUNDS)
    s3 = next(s for s in script["shots"] if s["id"] == "s3")
    assert [a.get("prop") for a in s3["actors"] if a["id"] == "det"] == ["props/cup.png"]
    assert any('no prop "props/moon.png"' in n.message for n in notes if n.level == "error")
    # the writer sees the props with their words
    assert cli.main(["--world", str(world), "plan", "2", "--recipes"]) == 0
    out = json.loads(capsys.readouterr().out)
    assert out["props"]["props/cup.png"] == "чашка" and out["props"]["props/key.png"] == ""


def test_a_world_names_its_sounds(world):
    """world.json `sounds`: the name of a sound file of media/ as people read it (the site's studio shows it instead of
    the file's name). The check: every entry names a real file, and its name is in the world's languages."""
    w = World(world)
    (w.root / "media" / "music").mkdir(parents=True, exist_ok=True)
    (w.root / "media" / "music" / "port_bell.wav").write_bytes(b"RIFF\x24\0\0\0WAVEfmt " + bytes(32))
    wj, _ = read_json(w.root / "world.json")
    wj["sounds"] = {"music/port_bell.wav": {"name": {"ru": "Портовый колокол", "en": "Port bell"}},
                    "music/gone.wav": {"name": {"ru": "Нет такого"}}}
    write_json(w.root / "world.json", wj)
    issues = check.check_world(w.root)
    assert not any(i.code == "schema" and i.where.startswith("world.json") for i in issues), issues
    assert any(i.code == "media_missing" and "sounds.music/gone.wav" in i.where for i in issues), issues
    assert not any("sounds.music/port_bell.wav" in i.where for i in issues), issues
