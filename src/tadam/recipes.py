"""THE PLAN OF AN EPISODE IN RECIPES: episodes/<n>/plan.json -> episodes/<n>/script.json (`tadam plan <n>`).

A plan says WHAT happens, shot by shot, in the words of a director: "an insert: the clock", "over the shoulder: the
cow answers the detective", "a pause and a hit on the punchline". This module films it: where the heroes stand, the
camera and its moves, the focus, the gaze marks of the recording, the technical half of each recording hint. Every
recipe is a shot that worked with live recordings (the first episode the owner approved).
The script it writes is an ordinary script v2: the server, the check and the engine know nothing of plans.

    plan = {
      "title": {"ru", "en"}, "logline": {"ru", "en"},
      "cast": {"cow": "cow", ...}                   cast key -> hero folder (default: the series' cast)
      "lines": {"cow-1": {"who": "cow", "text": {...}, "hint": {...}}, ...}
      "shots": [{"id": "s1", "recipe": "insert", "spot": "clock", "remark": {...}}, ...],
      "series": {...}                               optional: the frame of the series (below)
    }

THE SERIES' FRAME (the same in every episode of a world: the music, the title card, the song of the title and the end,
the narrator's voice, the first instruction screen of a role) is taken from the newest other episode of the world, or
from plan["series"]: {"film": {...}, "narrator": {...}, "card_title": {...}, "title_song": {...}, "end_song": {...},
"info_hint": {...}, "end_kicker": {...}}.

PLACES TO SHOW (inserts) come from the set: set.json "spots": {"clock": {"about": {"ru": "часы на стене"},
"from": [x, y, zoom], "to": [x, y, zoom], "sound": "tick", "parallax": false}}; without them every set piece is a
spot framed by its own picture, plus "room" (the whole set).

THE CAMERA'S GRAMMAR: a hero who speaks is filmed from the head to the knees ("knees": the hands and a gesture are
seen); "medium" only to come closer while a line grows; "close" only for a hit (pause_hit) and over a shoulder.

    script, notes = expand(plan, world)       notes: [Note(level, where, message)], level error | warning | direction
"""
from __future__ import annotations

import copy
import json
import re
from dataclasses import dataclass
from pathlib import Path

from tadam import timing
from tadam.world import World, read_json, write_json

LINE_RECIPES = ("portrait", "looks_down", "looks_up", "over_shoulder", "two", "past_to_listener", "whip", "enter",
                "pause_hit")
SILENT_RECIPES = ("insert", "silence", "reaction", "narrated")
FRAME_RECIPES = ("opening", "title", "end")
RECIPES = LINE_RECIPES + SILENT_RECIPES + FRAME_RECIPES
HITS = ("pause_hit", "whip")

TECH = {   # the technical half of a recording hint, by how the shot is filmed
    "lens": {"ru": "Смотри прямо в объектив.", "en": "Look straight into the lens."},
    "mark": {"ru": "Говори красной метке на экране, как собеседнику.", "en": "Talk to the red mark on the screen as if to the other person."},
    "mark_lens": {"ru": "Говори красной метке, как собеседнику; на последних словах переведи взгляд в объектив.",
                  "en": "Talk to the red mark as if to the other person; on the last words move your eyes to the lens."},
    "low": {"ru": "Телефон у пояса экраном к себе: смотри вниз прямо в объектив, подбородок не прячь.",
            "en": "Phone at your waist, screen to you: look down straight into the lens, do not hide your chin."},
    "high": {"ru": "Телефон на вытянутой руке над головой: смотри вверх в объектив.",
             "en": "Phone above your head at arm's length: look up into the lens."},
    "hit": {"ru": "Сначала две секунды молчи, глядя в объектив, не моргая. Потом реплика.",
            "en": "First two seconds of silence looking into the lens without blinking. Then the line."},
}
LISTEN = {"ru": "Молчи и слушай: смотри в объектив, моргай редко, лицо серьёзное.",
          "en": "Stay silent and listen: look into the lens, blink rarely, keep a serious face."}
INFO = {"ru": "Держи телефон вертикально. Лицо и шея целиком в кадре, свет спереди, не против окна. Секунда тишины до и после слов.",
        "en": "Hold the phone upright. Face and neck fully in frame, light in front of you, not against a window. A second of silence before and after the words."}
END_CARD = {"ru": "Конец", "en": "The End"}


@dataclass
class Note:
    level: str          # error | warning | direction
    where: str
    message: str


def _loc(v, langs) -> dict:
    v = v if isinstance(v, dict) else {"ru": str(v or "")}
    return {lg: str(v.get(lg) or v.get("en") or v.get("ru") or "") for lg in langs}


def _join(a: dict, b: dict, langs) -> dict:
    return {lg: (a.get(lg, "").rstrip() + " " + (b.get(lg) or b.get("en") or b.get("ru") or "")).strip() for lg in langs}


def _sentences(text: str) -> int:
    return len([p for p in timing._SENTENCE.split(str(text or "").strip()) if timing.words(p)])


def series_of(world: World, episode: str) -> dict:
    """The frame of the series, from the newest other episode of the world that has a script (or nothing)."""
    for n in sorted((e for e in world.episodes() if e != str(episode)), key=lambda x: int(x) if x.isdigit() else 0, reverse=True):
        s, _ = read_json(world.episode_dir(n) / "script.json")
        if not isinstance(s, dict) or not isinstance(s.get("film"), dict):
            continue
        out: dict = {"film": copy.deepcopy(s["film"]), "cast": {k: v.get("character") for k, v in (s.get("cast") or {}).items()
                                                                 if isinstance(v, dict)}}
        if isinstance(s.get("narrator"), dict):
            out["narrator"] = copy.deepcopy(s["narrator"])
        for sh in s.get("shots") or []:
            card = sh.get("card") if isinstance(sh, dict) else None
            if isinstance(card, dict) and "card_title" not in out:
                out["card_title"] = card.get("title")
                if sh.get("song"):
                    out["title_song"] = copy.deepcopy(sh["song"])
            elif isinstance(card, dict):
                out["end_kicker"] = card.get("kicker")
                if sh.get("song"):
                    out["end_song"] = copy.deepcopy(sh["song"])
            if isinstance(sh, dict) and isinstance(sh.get("actors"), list) and len(sh["actors"]) == 3 and "row" not in out:
                out["row"] = [a.get("id") for a in sh["actors"] if isinstance(a, dict)]
        for r in (s.get("roles") or {}).values():
            for st in r if isinstance(r, list) else []:
                if isinstance(st, dict) and st.get("kind") == "info" and "info_hint" not in out:
                    out["info_hint"] = st.get("hint")
        return out
    return {}


class Expander:
    def __init__(self, plan: dict, world: World, episode: str, sounds: set | None = None):
        self.plan, self.w, self.episode = plan, world, str(episode)
        self.langs = world.langs()
        self.series = {**series_of(world, episode), **(plan.get("series") or {})}
        self.notes: list[Note] = []
        cast = plan.get("cast") or self.series.get("cast") or {}
        self.cast: dict = {k: v for k, v in cast.items() if isinstance(k, str) and isinstance(v, str)}
        if not self.cast:
            self.note("error", "cast", 'no cast: give "cast": {"<key>": "<hero folder>"} (no other episode to take it from)')
        for k, ch in self.cast.items():
            if not world.hero_json(ch):
                self.note("error", "cast", f'"{k}": no hero "{ch}" in heroes/')
        self.lines: dict = plan.get("lines") if isinstance(plan.get("lines"), dict) else {}
        self.used: dict = {}
        self.steps: dict = {k: [] for k in self.cast}
        self.flip = False
        film = self.series.get("film") or {}
        self.set_slug = (plan.get("film") or {}).get("set") or film.get("set") or next(iter(world.sets()), None)
        self.set: dict = {}
        if self.set_slug:
            st, _ = read_json(world.root / "sets" / self.set_slug / "set.json")
            self.set = st if isinstance(st, dict) else {}
        self.pieces = {p["id"]: p for p in self.set.get("pieces") or [] if isinstance(p, dict) and p.get("id")}
        self.sounds = sounds if sounds is not None else _engine_sounds()

    def note(self, level, where, msg):
        self.notes.append(Note(level, where, msg))

    # ------------------------------------------------------------------ places of the set
    def props(self) -> dict:
        """The props heroes can hold (`"prop"` of a shot): every picture of media/, with its words from world.json
        `props` (a picture without words is listed by its name)."""
        defs = self.w.world_json().get("props") or {}
        media = self.w.root / "media"
        out = {}
        for f in sorted(media.rglob("*")) if media.is_dir() else []:
            if f.suffix.lower() in (".png", ".webp") and f.is_file():
                name = f.relative_to(media).as_posix()
                about = (defs.get(name) or {}).get("about") if isinstance(defs.get(name), dict) else None
                out[name] = (about or {}).get("ru", "") if isinstance(about, dict) else ""
        return out

    def spots(self) -> dict:
        out = {"room": {"from": [0.42, 0.45, 1.6], "to": [0.56, 0.44, 1.85], "parallax": True}}
        for pid, p in self.pieces.items():
            r = p.get("rect")
            if not (isinstance(r, list) and len(r) == 4):
                continue
            x, y, w, h = (float(v) for v in r)
            z = max(1.3, min(1 / (1.3 * max(w, h, 0.05)), 4.2))
            half = 0.5 / z
            cx = min(max(x + w / 2, half - 0.05), 1 - half + 0.05)
            cy = min(max(y + h / 2, half - 0.05), 1 - half + 0.05)
            out[pid] = {"from": [round(cx, 3), round(cy, 3), round(z, 2)], "to": [round(cx, 3), round(cy, 3), round(z * 1.14, 2)]}
        for sid, sp in (self.set.get("spots") or {}).items():
            if not isinstance(sp, dict):
                continue
            if isinstance(sp.get("from"), list) and len(sp["from"]) == 3:
                out[sid] = sp
            elif sid in out:                     # (only words about a set piece: its framing stays the piece's)
                out[sid] = {**out[sid], **sp}
        return out

    def spot(self, name, where) -> dict:
        sp = self.spots()
        if name not in sp:
            self.note("error", where, f'no spot "{name}" (spots: {", ".join(sp)})')
            return sp["room"]
        return sp[name]

    def front_piece(self, pid, side, where) -> dict | None:
        p = self.pieces.get(pid)
        if p is None:
            self.note("error", where, f'through: no set piece "{pid}" (pieces: {", ".join(self.pieces) or "none"})')
            return None
        try:
            from PIL import Image
            with Image.open(self.w.root / "sets" / self.set_slug / p["image"]) as im:
                iw, ih = im.size
        except Exception:
            iw, ih = 1, 3
        ph = 1.2
        pw = round(ph * (iw / ih) * (16 / 9), 3)
        x = round(1.2 - pw, 3) if side == "right" else -0.22
        return {"id": f"front_{pid}", "image": p["image"], "rect": [x, -0.06, pw, ph], "front": True}

    # ------------------------------------------------------------------ the lines and the roles
    def line(self, sid, where, look, tech, phone="eye", shot=None) -> tuple[str, int, float]:
        """Registers the recorded step of a line: (the speaker, its phrases, the seconds of its piece)."""
        ln = self.lines.get(sid)
        if not isinstance(ln, dict) or ln.get("who") not in self.cast:
            self.note("error", where, f'say "{sid}": no such line in "lines", or its "who" is not a cast key ({", ".join(self.cast)})')
            return next(iter(self.cast), "?"), 1, 2.0
        if sid in self.used:
            self.note("error", where, f'line "{sid}" is said already in {self.used[sid]}: a line is said in one shot')
        self.used[sid] = where
        who = ln["who"]
        text = _loc(ln.get("text"), self.langs)
        if not text.get("ru", next(iter(text.values()), "")):
            self.note("error", where, f'line "{sid}" has no text')
        n = max(1, min(_sentences(text[self.langs[0]]), 4))
        words = timing.words(text[self.langs[0]])
        if words > 14:
            self.note("warning", where, f'line "{sid}" has {words} words: a line is one breath (3-9 words, 12 at most); split it')
        secs = max(timing.speech_seconds(text[lg]) for lg in self.langs)
        hint = _loc(ln.get("hint"), self.langs)
        if not hint[self.langs[0]]:
            self.note("error", where, f'line "{sid}" needs a "hint": how to say it, for a stranger with a phone')
        step = {"key": sid, "kind": "read", "text": text, "hint": _join(hint, TECH[tech], self.langs), "look": look,
                "phone": phone, "maxSeconds": max(5, int(secs + 4.5)), "phrases": n}
        self.steps[who].append(step)
        piece = timing.piece_seconds(text[self.langs[0]], (shot or {}).get("lead", timing.LEAD),
                                     (shot or {}).get("trail", timing.TRAIL), step["maxSeconds"])
        return who, n, piece

    def roles(self) -> dict:
        info = self.series.get("info_hint") or INFO
        out = {}
        for k in self.cast:
            r = [{"key": f"{k}-0", "kind": "info", "hint": _loc(info, self.langs)}]
            r += self.steps[k]
            r.append({"key": f"{k}-listen", "kind": "pause", "hint": _loc(LISTEN, self.langs), "look": [{"target": "lens"}],
                      "phone": "eye", "maxSeconds": 8})
            out[k] = r
        return out

    # ------------------------------------------------------------------ small helpers
    @staticmethod
    def mark(speaker_x, partner_x):
        """The mark the PERSON looks at so that the hero looks at the partner (the recording is not mirrored)."""
        return "mark_left" if partner_x > speaker_x else "mark_right"

    def mx(self, x):
        return round(1 - x, 3) if self.flip else x

    def who_ok(self, k, where):
        if k not in self.cast:
            self.note("error", where, f'"{k}" is not a cast key ({", ".join(self.cast)})')
            return False
        return True

    def row(self, n):
        return {1: [0.5], 2: [0.34, 0.68], 3: [0.22, 0.5, 0.78]}[n]

    def everyone(self) -> list:
        order = self.series.get("row") or []
        return sorted(list(self.cast)[:3], key=lambda k: order.index(k) if k in order else 9)

    def listen(self, out, keys):
        out["listen"] = {k: f"{k}-listen" for k in keys}

    def say(self, out, p, where, look, tech, phone="eye"):
        sid = str(p.get("say"))
        out["say"] = sid
        return self.line(sid, where, look, tech, phone, out)

    def partner(self, p, where, key):
        k = p.get(key)
        return k if self.who_ok(k, where) else None

    # ------------------------------------------------------------------ the recipes with a line
    def r_portrait(self, out, p, where):
        out.update(lead=0.34, trail=0.64, tail=0.3)
        S, n, piece = self.say(out, p, where, [{"target": "lens"}], "lens")
        out["actors"] = [{"id": S, "x": 0.5, "depth": 0.15}]
        out["focus"] = {"on": S, "aperture": 0.9, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "full", "on": S, "time": 0},
                         {"at": 0.05, "camera": "knees", "on": S, "time": round(piece + 0.3, 2)}]
        if p.get("do"):
            out["camera"].append({"phrase": 1, "who": S, "do": str(p["do"]), "delay": 0.1})

    def r_looks_down(self, out, p, where):
        out.update(lead=0.36, trail=1.4, tail=0.2)
        S, n, piece = self.say(out, p, where, [{"target": "lens"}], "low", "low")
        out["actors"] = [{"id": S, "x": 0.5, "depth": 0.0}]
        out["focus"] = {"on": S, "aperture": 1.3, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "knees", "on": S, "time": 0, "roll": -6},
                         {"at": 0.05, "camera": "medium", "on": S, "time": round(piece, 2), "roll": -3}]

    def r_looks_up(self, out, p, where):
        out.update(lead=0.52, trail=0.6, tail=0.2)
        S, n, piece = self.say(out, p, where, [{"target": "lens"}], "high", "high")
        out["actors"] = [{"id": S, "x": 0.5, "depth": 0.25}]
        out["focus"] = {"on": S, "aperture": 1.1, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "knees", "on": S, "time": 0, "roll": 7},
                         {"at": 0.05, "camera": "knees", "on": S, "time": round(piece + 0.2, 2), "roll": 3}]

    def r_over_shoulder(self, out, p, where):
        Lk = self.partner(p, where, "listener")
        if Lk is None:
            return False
        out.update(lead=0.68, trail=0.42, tail=0.3)
        # (the listener's shoulder at the edge of the picture, the speaker clear of it: at 0.6 a broad listener hid
        # the speaker whole)
        sx, lx = self.mx(0.36), self.mx(0.8)
        ln = self.lines.get(str(p.get("say"))) or {}
        two = _sentences(_loc(ln.get("text"), self.langs)[self.langs[0]]) >= 2
        look = [{"target": self.mark(sx, lx)}]
        S, n, piece = self.say(out, p, where, look, "mark_lens" if two else "mark")
        if S == Lk:
            self.note("error", where, "the listener is the one who speaks")
            return False
        if n >= 2:
            ph = timing.line_phrases(_loc(ln.get("text"), self.langs)[self.langs[0]], n, out)
            look.append({"target": "lens", "atSec": round(ph[-1][0], 1)})
        out["actors"] = [{"id": Lk, "x": lx, "near": 2.0}, {"id": S, "x": sx, "depth": 0.5}]
        self.listen(out, [Lk])
        out["focus"] = {"on": Lk, "aperture": 1, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "close", "on": Lk, "time": 0},
                         {"at": 0.08, "camera": "knees", "on": S, "time": 0.55, "focus": S}]
        out["camera"].append({"phrase": n, "camera": "medium", "on": S, "time": 0.35, "who": S, "delay": -0.15} if n >= 2
                             else {"at": 1.0, "camera": "medium", "on": S, "time": round(max(piece - 0.8, 1.0), 2)})

    def r_two(self, out, p, where):
        Lk = self.partner(p, where, "listener")
        if Lk is None:
            return False
        out.update(lead=0.4, trail=0.6, tail=0.3)
        sx, lx = self.mx(0.34), self.mx(0.68)
        S, n, piece = self.say(out, p, where, [{"target": self.mark(sx, lx)}], "mark")
        if S == Lk:
            self.note("error", where, "the listener is the one who speaks")
            return False
        out["actors"] = [{"id": S, "x": sx, "depth": 0.2}, {"id": Lk, "x": lx, "depth": 0.2}]
        self.listen(out, [Lk])
        out["focus"] = {"on": S, "aperture": 0.4, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "knees", "on": [S, Lk], "time": 0}]
        if p.get("do"):
            out["camera"].append({"phrase": 1, "who": S, "do": str(p["do"]), "delay": 0.1})
        if p.get("react"):
            out["camera"].append({"phrase": n, "end": True, "voice": S, "who": Lk, "delay": 0.1, "do": str(p["react"])})

    def r_past_to_listener(self, out, p, where):
        Lk = self.partner(p, where, "listener")
        if Lk is None:
            return False
        out.update(lead=0.62, trail=1.68, tail=0)
        sx, lx = self.mx(0.3), self.mx(0.74)
        S, n, piece = self.say(out, p, where, [{"target": self.mark(sx, lx)}], "mark")
        if S == Lk:
            self.note("error", where, "the listener is the one who speaks")
            return False
        out["actors"] = [{"id": S, "x": sx, "near": 1.15}, {"id": Lk, "x": lx, "depth": 0.6 if self.flip else 0.7}]
        self.listen(out, [Lk])
        out["focus"] = {"on": S, "aperture": 1, "back": 0.5}
        # (the camera leaves first: the focus lands on the listener when it is in the picture)
        out["camera"] = [{"at": 0, "camera": "knees", "on": S, "time": 0},
                         {"phrase": n, "end": True, "who": S, "delay": 0.95, "focus": Lk, "time": 0.6},
                         {"phrase": n, "end": True, "who": S, "delay": 0.3, "camera": "knees", "on": Lk, "time": 1.3}]
        if p.get("react"):
            out["camera"].append({"phrase": n, "end": True, "voice": S, "who": Lk, "delay": 1.2, "do": str(p["react"])})

    def r_whip(self, out, p, where):
        Lk = self.partner(p, where, "to")
        if Lk is None:
            return False
        out.update(lead=0.6, trail=2.1, tail=0)
        sx, lx = self.mx(0.66), self.mx(0.26)
        S, n, piece = self.say(out, p, where, [{"target": self.mark(sx, lx)}], "mark")
        if S == Lk:
            self.note("error", where, '"to" is the one who speaks')
            return False
        out["actors"] = [{"id": S, "x": sx, "depth": 0.1}, {"id": Lk, "x": lx, "depth": 0.4}]
        self.listen(out, [Lk])
        out["focus"] = {"on": S, "aperture": 0.9, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "medium", "on": S, "time": 0},
                         {"phrase": n, "end": True, "who": S, "delay": 0.45, "camera": "knees", "on": Lk, "time": 0.16,
                          "focus": Lk, "sound": "whoosh", "aperture": 2.5},
                         {"phrase": n, "end": True, "who": S, "delay": 0.62, "time": 0.25, "aperture": 0.9}]
        if p.get("react"):
            out["camera"].append({"phrase": n, "end": True, "voice": S, "who": Lk, "delay": 0.9, "do": str(p["react"])})

    def r_enter(self, out, p, where):
        out.update(lead=0.5, trail=1.36, tail=0.5)
        S, n, piece = self.say(out, p, where, [{"target": "lens"}], "lens")
        out["stage"] = {"sfx": True}
        # (where they come in from, «Как снято»: «Входит слева / справа / из глубины» — the owner 12.12; always to the
        # middle, and really from the side: from the edge of the frame they end in — «из бока в центр, а не с центра в бок»)
        x0, x1 = (0.9, 0.5) if p.get("enters") == "right" else (0.5, 0.5) if p.get("enters") == "deep" else (0.1, 0.5)
        out["actors"] = [{"id": S, "x": self.mx(x0), "depth": 1}]
        out["focus"] = {"on": S, "aperture": 1, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "wide", "time": 0},
                         {"at": 0.05, "go": self.mx(x1), "who": S, "depth": 0, "speed": 1.2, "style": "walk"},
                         {"at": 0.1, "camera": "full", "on": S, "time": 1.2},
                         {"at": 1.4, "camera": "knees", "on": S, "time": 1.6}]

    def r_pause_hit(self, out, p, where):
        out.update(lead=2.54, trail=0.88, tail=0.3, gain=6, quiet=True)
        S, n, piece = self.say(out, p, where, [{"target": "lens"}], "hit")
        out["actors"] = [{"id": S, "x": 0.5, "depth": 0.3}]
        out["focus"] = {"on": S, "aperture": 0.8, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "knees", "on": S, "time": 0},
                         {"phrase": 1, "camera": "close", "on": S, "time": 0.12, "who": S, "delay": -0.08},
                         {"phrase": 1, "camera": "shake", "time": 0.3, "who": S, "delay": 0.04, "power": 0.6}]

    # ------------------------------------------------------------------ the recipes without words
    def narration(self, out, p, at) -> float | None:
        if p.get("narration"):
            out["narration"] = {"text": _loc(p["narration"], self.langs), "at": at, "db": 0}
            return timing.speech_seconds(out["narration"]["text"][self.langs[0]]) + at + timing.NARRATION_TAIL
        return None

    def r_insert(self, out, p, where):
        sp = self.spot(str(p.get("spot") or "room"), where)
        n = self.narration(out, p, 0.4)
        secs = round(n, 2) if n else min(max(float(p.get("seconds") or 1.9), 1.2), 4.0)
        if not n:
            out["seconds"] = secs
        (x0, y0, z0), (x1, y1, z1) = sp["from"], sp.get("to") or sp["from"]
        out["actors"] = []
        out["focus"] = {"on": "back", "aperture": 0, "back": 0.5}
        out["stage"] = {"sfx": False, "parallax": bool(sp.get("parallax", False))}
        out["camera"] = [{"at": 0, "camera": "wide", "time": 0, "x": x0, "y": y0, "zoom": z0},
                         {"at": 0.05, "camera": "wide", "time": round(secs - 0.1, 2), "x": x1, "y": y1, "zoom": z1}]
        snd = p.get("sound", sp.get("sound"))
        if snd:
            if snd not in self.sounds:
                self.note("error", where, f'no sound "{snd}" (sounds: {", ".join(sorted(self.sounds))})')
            else:
                out["camera"].append({"at": 0.05, "sound": snd})

    def r_silence(self, out, p, where):
        who = [k for k in (p.get("who") or self.everyone()) if self.who_ok(k, where)][:3]
        if not who:
            return False
        out["seconds"] = min(max(float(p.get("seconds") or 2.4), 1.5), 4.0)
        self.listen(out, who)
        if p.get("through"):
            side = "left" if (len(who) == 3 or p.get("side") == "left") else "right"
            fp = self.front_piece(str(p["through"]), side, where)
            if fp is None:
                return False
            out["pieces"] = [fp]
            if side == "right":
                pos = [(0.5, 0.55), (0.68, 0.85)]
                cam = [(0.52, 0.56, 1.2), (0.44, 0.56, 1.3)]
            else:
                pos = [(0.36, 0.5), (0.56, 0.85), (0.74, 0.95)]
                cam = [(0.47, 0.57, 1.25), (0.56, 0.57, 1.3)]
            out["actors"] = [{"id": k, "x": pos[j][0], "depth": pos[j][1]} for j, k in enumerate(who)]
            out["focus"] = {"on": who[0] if side == "right" else who[-1], "aperture": 1, "back": 0.5}
            out["camera"] = [{"at": 0, "camera": "wide", "time": 0, "x": cam[0][0], "y": cam[0][1], "zoom": cam[0][2]},
                             {"at": 0.05, "camera": "wide", "time": round(out["seconds"] - 0.1, 2), "x": cam[1][0],
                              "y": cam[1][1], "zoom": cam[1][2]}]
        else:
            xs = self.row(len(who))
            out["actors"] = [{"id": k, "x": xs[j], "depth": 0.15} for j, k in enumerate(who)]
            out["focus"] = {"on": who[len(who) // 2], "aperture": 0.4, "back": 0.5}
            out["camera"] = [{"at": 0, "camera": "wide", "time": 0}]
        if self.narration(out, p, 0.5):
            out.pop("seconds", None)

    def r_reaction(self, out, p, where):
        W = p.get("who")
        if not self.who_ok(W, where):
            return False
        out["seconds"] = min(max(float(p.get("seconds") or 2.9), 1.5), 4.5)
        self.listen(out, [W])
        out["actors"] = [{"id": W, "x": 0.5, "depth": 0.3}]
        out["focus"] = {"on": W, "aperture": 0.9, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "full", "on": W, "time": 0},
                         {"at": 0.05, "camera": "knees", "on": W, "time": round(out["seconds"] - 0.1, 2)}]
        if p.get("do"):
            out["camera"].append({"at": 0.3, "do": str(p["do"]), "who": W, "duration": round(out["seconds"] - 0.4, 2)})
        if p.get("desk") and "desk" in self.pieces:
            out["pieces"] = [{"id": "front_desk", "image": self.pieces["desk"]["image"], "rect": [0.04, 0.6, 0.92, 0.42], "front": True}]

    def r_narrated(self, out, p, where):
        W = p.get("who")
        if not self.who_ok(W, where):
            return False
        n = self.narration(out, p, 0.8)
        if n is None:
            self.note("error", where, 'narrated needs "narration"')
            return False
        self.listen(out, [W])
        out["actors"] = [{"id": W, "x": 0.5, "depth": 0.45}]
        out["focus"] = {"on": W, "aperture": 0.8, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "wide", "time": 0},
                         {"at": 0.3, "camera": "knees", "on": W, "time": round(n + 1.0, 2)}]
        if p.get("do"):
            out["camera"].append({"at": 1.2, "do": str(p["do"]), "who": W})

    # ------------------------------------------------------------------ the frame of the series
    def r_opening(self, out, p, where):
        q = dict(p)
        q.setdefault("spot", "window" if "window" in self.spots() else "room")
        self.r_insert(out, q, where)
        if not p.get("narration"):
            out["seconds"] = float(p.get("seconds") or 4)

    def _all_row(self, out, depth=0.35):
        who = self.everyone()
        xs = self.row(len(who))
        out["actors"] = [{"id": k, "x": xs[j], "depth": depth} for j, k in enumerate(who)]
        self.listen(out, who)
        return who

    def r_title(self, out, p, where):
        who = self._all_row(out)
        out["seconds"] = 6.2
        n = int(self.episode) if self.episode.isdigit() else 1
        title = self.series.get("card_title") or self.w.world_json().get("title") or {"ru": ""}
        out["card"] = {"title": _loc(title, self.langs), "sub": _loc(self.plan.get("title"), self.langs),
                       "kicker": {lg: (f"Серия {n}" if lg == "ru" else f"Episode {n}") for lg in self.langs},
                       "from": 0.6, "to": 5.8, "top": 0.1}
        out["focus"] = {"on": who[len(who) // 2], "aperture": 0.5, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "wide", "time": 0},
                         {"at": 0.2, "camera": "two", "on": [who[0], who[-1]], "time": 5.8}]
        if self.series.get("title_song"):
            out["song"] = copy.deepcopy(self.series["title_song"])

    def r_end(self, out, p, where):
        who = self._all_row(out)
        out["seconds"] = 6.5
        kicker = p.get("kicker") or self.series.get("end_kicker")
        out["card"] = {"title": _loc(END_CARD, self.langs), "from": 1.6, "to": 6.4, "top": 0.12}
        if kicker:
            out["card"]["kicker"] = _loc(kicker, self.langs)
        out["focus"] = {"on": who[len(who) // 2], "aperture": 0.6, "back": 0.5}
        out["camera"] = [{"at": 0, "camera": "wide", "time": 0},
                         {"at": 0.3, "camera": "two", "on": [who[0], who[-1]], "time": 6.0}]
        if self.series.get("end_song"):
            out["song"] = copy.deepcopy(self.series["end_song"])
        self.narration(out, p, 0.4)

    # ------------------------------------------------------------------ one shot, the whole plan
    def shot(self, i, p) -> dict | None:
        sid = str(p.get("id") or f"s{i + 1}")
        where = f"shot {sid}"
        if isinstance(p.get("raw"), dict):            # a shot written by hand (what no recipe does)
            return {"id": sid, **p["raw"]}
        r = p.get("recipe")
        fn = getattr(self, f"r_{r}", None) if r in RECIPES else None
        if fn is None:
            self.note("error", where, f'unknown recipe "{r}" (recipes: {", ".join(RECIPES)})')
            return None
        out: dict = {"id": sid, "remark": _loc(p.get("remark") or {"ru": r, "en": r}, self.langs), "stage": {"sfx": False}}
        self.flip = bool(p.get("mirror"))
        if fn(out, p, where) is False:
            return None
        if p.get("prop") and out.get("actors"):
            # in the hand of the one who speaks (or `who`, or `holder`): a picture of media/, held as world.json says
            if not (self.w.root / "media" / str(p["prop"])).is_file():
                self.note("error", where, f'no prop "{p["prop"]}" in media/ (`tadam plan --recipes` lists them)')
            line = (self.plan.get("lines") or {}).get(p.get("say")) or {}
            who = p.get("holder") or line.get("who") or (p.get("who") if isinstance(p.get("who"), str) else None)
            holder = next((a for a in out["actors"] if a.get("id") == who), out["actors"][0])
            holder["prop"] = p["prop"]
        if p.get("about"):
            out["about"] = str(p["about"])
        return out

    def direction(self, shots: list):
        rs = [(str(s.get("id") or f"s{i + 1}"), s.get("recipe") or "raw") for i, s in enumerate(shots)]
        inner = [r for _, r in rs if r not in FRAME_RECIPES]
        lines = [r for r in inner if r in LINE_RECIPES]
        silent = [r for r in inner if r in SILENT_RECIPES]
        d = lambda where, msg: self.note("direction", where, msg)
        if not rs or rs[0][1] not in ("opening", "title"):
            d("shots", "start with `opening` (the place, the narrator opens the case) and/or `title`")
        if not any(r == "title" for _, r in rs[:3]):
            d("shots", "the `title` shot (the series card) belongs in the first three shots")
        if not rs or rs[-1][1] != "end":
            d("shots", "the last shot is `end`")
        want = max(3, round(0.4 * len(lines)))
        if lines and len(silent) < want:
            d("shots", f"{len(silent)} wordless shots for {len(lines)} lines: the rhythm needs silence; cut in `insert`, "
                       f"`silence`, `reaction`, `narrated` shots: at least {want}")
        run = 0
        for i, (sid, r) in enumerate(rs):
            run = run + 1 if r in LINE_RECIPES else 0
            if run == 4:
                d(f"shot {sid}", "four lines in a row with no breath: cut a wordless shot in between")
            if i and r in LINE_RECIPES and rs[i - 1][1] == r:
                d(f"shot {sid}", f"two `{r}` in a row look the same: film this line another way")
        if not any(r == "insert" for r in inner):
            d("shots", "no `insert`: show a thing of the room the story touches (with its sound)")
        if not any(r == "silence" for r in inner):
            d("shots", "no `silence`: let them stand and say nothing once (deadpan is the joke)")
        hits = [sid for sid, r in rs if r in HITS]
        if lines and not hits:
            d("shots", "no hit: film the punchline as `pause_hit` (or a sharp question as `whip`)")
        if len(hits) > 2:
            d("shots", f"{len(hits)} hits ({', '.join(hits)}): a hit works once or twice")
        if len(lines) >= 5 and len(set(lines)) < 4:
            d("shots", f"the lines are filmed only as {', '.join(sorted(set(lines)))}: use at least 4 different line recipes")
        if not 8 <= len(rs) <= 20:
            d("shots", f"{len(rs)} shots: an episode is 9 to 18 short shots")

    def expand(self) -> dict:
        shots_in = [p for p in (self.plan.get("shots") or []) if isinstance(p, dict)]
        shots, seen = [], set()
        for i, p in enumerate(shots_in):
            sid = str(p.get("id") or f"s{i + 1}")
            if sid in seen:
                self.note("error", f"shot {sid}", "two shots with one id")
            seen.add(sid)
            s = self.shot(i, p)
            if s is not None:
                shots.append(s)
        for sid in self.lines:
            if sid not in self.used:
                self.note("warning", "lines", f'line "{sid}" is never said (no shot has "say": "{sid}")')
        self.direction(shots_in)
        film = copy.deepcopy(self.series.get("film") or {"stage": {"faces": "board"}})
        if self.set_slug:
            film["set"] = self.set_slug
        film.update(self.plan.get("film") or {})
        script = {"version": 2, "cast": {k: {"character": ch} for k, ch in self.cast.items()}, "roles": self.roles(),
                  "shots": shots, "film": film}
        if self.series.get("narrator"):
            script["narrator"] = copy.deepcopy(self.series["narrator"])
        return script


def _engine_sounds() -> set:
    try:
        from tadam.engine import engine_dir
        return {f.stem for f in (engine_dir() / "sounds").glob("*.wav")}
    except Exception:
        return set()


def expand(plan: dict, world: World, episode: str, sounds: set | None = None) -> tuple[dict, list[Note]]:
    e = Expander(plan, world, episode, sounds)
    return e.expand(), e.notes


def episode_json(plan: dict, world: World) -> dict:
    langs = world.langs()
    out = {"version": 1, "title": _loc(plan.get("title"), langs)}
    if plan.get("logline"):
        out["logline"] = _loc(plan["logline"], langs)
    return out


def write(world: World, episode: str) -> tuple[bool, list[Note]]:
    """episodes/<n>/plan.json -> script.json (and episode.json's title and logline). Nothing is written on an error."""
    d = world.episode_dir(episode)
    plan, err = read_json(d / "plan.json")
    if not isinstance(plan, dict):
        return False, [Note("error", f"episodes/{episode}/plan.json", err or "not a JSON object")]
    script, notes = expand(plan, world, episode)
    if any(n.level == "error" for n in notes):
        return False, notes
    d.mkdir(parents=True, exist_ok=True)
    write_json(d / "script.json", script)
    ep, _ = read_json(d / "episode.json")
    ep = ep if isinstance(ep, dict) else {"version": 1}
    ep.update(episode_json(plan, world))
    write_json(d / "episode.json", ep)
    return True, notes
