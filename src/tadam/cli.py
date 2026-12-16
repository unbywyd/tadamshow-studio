"""The `tadam` command line."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Sequence

from tadam import __version__, doctor


def _out(text: str) -> None:
    """Print in UTF-8 whatever the console's code page is (Russian texts on a Windows console)."""
    try:
        sys.stdout.write(text + "\n")
    except UnicodeEncodeError:
        sys.stdout.buffer.write((text + "\n").encode("utf-8", "replace"))
    sys.stdout.flush()


def _world(a) -> "World":  # noqa: F821
    from tadam.world import World, find_world
    return World(find_world(a.world))


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(prog="tadam", description="TadamShow Studio")
    ap.add_argument("--version", action="version", version=f"tadam {__version__}")
    ap.add_argument("--world", default=None, help="the world folder (default: this folder or the nearest one above "
                                                  "it with a world.json)")
    sub = ap.add_subparsers(dest="command", metavar="<command>")
    sub.add_parser("doctor", help="check that everything the studio needs is installed")

    new = sub.add_parser("new", help="a new world, hero, set or episode from the template")
    ns = new.add_subparsers(dest="what", metavar="<what>")
    nw = ns.add_parser("world", help="a new world folder: tadam new world <slug>")
    nw.add_argument("slug")
    nw.add_argument("--title", help="the world's title (Russian)")
    nw.add_argument("--en", action="store_true", help="the world is in Russian and English")
    nw.add_argument("--dir", default=".", help="where to make the folder (default: here)")
    nh = ns.add_parser("hero", help="heroes/<slug>/hero.json")
    nh.add_argument("slug")
    nh.add_argument("--name", help="the hero's name (Russian)")
    nh.add_argument("--height", type=float, default=0.42, help="neck to sole, share of the picture (0.42)")
    nst = ns.add_parser("set", help="sets/<slug>/kit.json and set.json")
    nst.add_argument("slug")
    nst.add_argument("--name")
    ne = ns.add_parser("episode", help="episodes/<n>/script.json (version 2)")
    ne.add_argument("n")
    ne.add_argument("--set", dest="set_slug", help="the set of the film (default: the world's only set, or 'main')")
    ne.add_argument("--cast", action="append", default=[], metavar="KEY=HERO",
                    help="a hero of the episode: det=detective (repeat for each)")

    hero = sub.add_parser("hero", help="heroes: make a puppet")
    hs = hero.add_subparsers(dest="what", metavar="<what>")
    hm = hs.add_parser("make", help='paint, cut and check a puppet: tadam hero make <slug> "<description>"',
                       description="PAID: paints 2 pictures with YOUR OpenAI key (portrait + pattern sheet; one more "
                                   "per repainted sheet, at most 2) at medium quality unless --quality says otherwise: "
                                   "about $0.05 a hero at medium (Nov 2026), several times more at high. Prints the "
                                   "pictures painted and their cost from the API's usage.",
                       formatter_class=argparse.ArgumentDefaultsHelpFormatter)
    hm.add_argument("slug")
    hm.add_argument("description")
    hm.add_argument("--style", help="the look (default: the world's bible style)")
    hm.add_argument("--rig", default="humanoid-a", help="the pattern: humanoid-a, humanoid-a-skirt-knee, ...")
    hm.add_argument("--quality", default="medium", choices=["low", "medium", "high"],
                    help="the image model's quality: high costs several times more")
    hm.add_argument("--model", default=None, help="the image model (default: the kit's, gpt-image-2.5-flare)")
    hm.add_argument("--attempts", type=int, default=3, help="sheets painted at most (the first + repaints)")
    hm.add_argument("--mannequin", action="store_true",
                    help="no painting: the wooden mannequin drawn by code (free), to block out scenes")
    hm.add_argument("--no-actions", action="store_true", help="do not run `tadam hero check` after making it")
    hc = hs.add_parser("check", help="play every action on the hero in the engine (free; ~30 s, a hero in a skirt "
                                     "longer): tadam hero check <slug>")
    hc.add_argument("slug")
    hc.add_argument("--json", action="store_true", help="print actions.json")
    hst = hs.add_parser("seated", help="the hero seated, drawn by the engine (free, a few seconds): puppet/seated.png, "
                                       "the studio's picture of a seated hero (`tadam hero check` makes it too)")
    hst.add_argument("slug", nargs="?", default=None, help="a hero (none: --all)")
    hst.add_argument("--all", action="store_true", help="every hero of the world with a puppet")
    hst.add_argument("--force", action="store_true", help="draw it again even when it is up to date")

    ac = sub.add_parser("action", help="actions of the core library and of this world: list, show, new, check, "
                                       "sheet (free: the engine plays them)")
    acs = ac.add_subparsers(dest="what", metavar="<what>")
    al = acs.add_parser("list", help="the actions by group (the core's and this world's)")
    al.add_argument("--json", action="store_true")
    ash = acs.add_parser("show", help="one action in words, phase by phase: tadam action show <id>")
    ash.add_argument("id")
    ash.add_argument("--json", action="store_true", help="the file itself")
    an = acs.add_parser("new", help="a world's own action from a template: tadam action new <id> [--title ..]")
    an.add_argument("id")
    an.add_argument("--title", default=None)
    an.add_argument("--group", default="gesture")
    ack = acs.add_parser("check", help="play the action on the world's heroes (--proof: on the proof bodies too) and "
                                       "measure it; exit 1 on a fault")
    ack.add_argument("id")
    ack.add_argument("--heroes", default=None, help="only these heroes: a,b")
    ack.add_argument("--proof", action="store_true", help="the proof bodies: tall, short, heavy, big head, 4 skirts")
    ack.add_argument("--json", action="store_true")
    afp = acs.add_parser("from-poses", help="a draft action of this world from the poses fixed in the workshop: "
                                            "tadam action from-poses <id>")
    afp.add_argument("id")
    afp.add_argument("--title", default=None)
    afp.add_argument("--group", default="gesture")
    afp.add_argument("--retime", action="store_true", help="times by the length of the way, not the window's")
    afp.add_argument("--force", action="store_true", help="write over actions/<id>.json")
    ms = sub.add_parser("master", help="the master mode in your browser on this world folder (as the studio's «Режим "
                                       "мастера»): poses into actions, the locations; what it saves goes into the folder")
    ms.add_argument("hero", nargs="?", default=None, help="a hero to open on")
    ms.add_argument("--port", type=int, default=0, help="the local port (default: any free one)")
    ms.add_argument("--no-open", action="store_true", help="do not open the browser, only print the address")
    ms.add_argument("--pack", default=None, help="an engine pack of your own (.pck) instead of the site's current one")
    ms.add_argument("--core", action="store_true", help="the owner's mode in the kit's own clone: actions go into the "
                                                       "core library (engine/actions), not the world")
    wk = sub.add_parser("workshop", help="the workshop window: the heroes and their mechanics, poses into actions "
                                         "(tadam workshop [hero]; tadam workshop pose [--fix])")
    wk.add_argument("what", nargs="?", default=None, help="a hero to open on, `pose`, or `run`")
    wk.add_argument("cmds", nargs="*", help="with `run`: commands of the workshop's language to the open window, in "
                                             "order (\"loc:barn_ring\" \"layer:arm_r:partner\" \"shot:<file>\"); "
                                             "prints its state and its events after them as JSON")
    wk.add_argument("--wait", type=float, default=20.0, help="with `run`: seconds to wait for the window")
    wk.add_argument("--fix", action="store_true", help="with `pose`: keep the pose of the moment in the list")
    wk.add_argument("--core", action="store_true", help="the owner's mode in the kit's own clone: save into the core "
                                                       "library (engine/actions)")
    wk.add_argument("--json", action="store_true")
    asx = acs.add_parser("sheet", help="a storyboard PNG of the action: a row per hero, frames through it")
    asx.add_argument("id")
    asx.add_argument("--heroes", default=None)
    asx.add_argument("--proof", action="store_true")
    asx.add_argument("--frames", type=int, default=6)
    asx.add_argument("--out", default=None, help="the PNG (default: .tadam/actions/<id>.png)")

    st = sub.add_parser("set", help="sets: paint a set from its kit.json")
    ss = st.add_subparsers(dest="what", metavar="<what>")
    sm = ss.add_parser("make", help="paint the room and the pieces, write set.json: tadam set make <slug>",
                       description="PAID (unless --placeholder or --layout-only): paints 1 picture for the room and 1 "
                                   "per piece with YOUR OpenAI key at medium quality unless --quality says otherwise: "
                                   "about $0.04-0.1 a set at medium (Nov 2026), several times more at high. Prints the "
                                   "pictures painted and their cost from the API's usage; sets/<slug>/meta.json keeps "
                                   "them.",
                       formatter_class=argparse.ArgumentDefaultsHelpFormatter)
    sm.add_argument("slug")
    sm.add_argument("--only", default="", help="only these parts: room,desk (default: all)")
    sm.add_argument("--layout-only", action="store_true", help="no painting: only lay out set.json again")
    sm.add_argument("--quality", default="medium", choices=["low", "medium", "high"],
                    help="the image model's quality: high costs several times more")
    sm.add_argument("--placeholder", action="store_true",
                    help="no painting: a plain room and flat shapes drawn by code (free), to block out scenes")

    pl_ = sub.add_parser("plan", help="film an episode's plan: episodes/<n>/plan.json (shots as recipes) -> script.json "
                                     "(exit 1 on errors; direction notes say what the film lacks)")
    pl_.add_argument("episode")
    pl_.add_argument("--json", action="store_true", help="print the notes as JSON")
    pl_.add_argument("--recipes", action="store_true", help="list the recipes and this world's spots and props, write nothing")

    ck = sub.add_parser("check", help="check the world and its scripts (exit 1 on errors)")
    ck.add_argument("episode", nargs="?", help="one episode (default: all)")
    ck.add_argument("--json", action="store_true", help="print the check-result JSON")
    ck.add_argument("--engine", action="store_true", help="also play every shot through in the engine, unseen")
    ck.add_argument("--verbose", "-v", action="store_true", help="also the info-level notes (a shot with no hero, ...)")

    cv = sub.add_parser("cover", help="the world's cover from a frame: tadam cover [episode] [--shot sh2 --at 1.5]")
    cv.add_argument("episode", nargs="?", default=None, help="the episode (default: the first)")
    cv.add_argument("--shot", help="the shot (default: the first, usually the title card)")
    cv.add_argument("--at", type=float, help="seconds into the shot (default: its middle)")
    cv.add_argument("--lang", help="the language of the texts (default: the world's first)")
    cv.add_argument("--board-preview", action="store_true", help="the site's look of the faces (see frames)")

    def show_args(x, shot_help=None):
        x.add_argument("episode")
        if shot_help:
            x.add_argument("--shot", help=shot_help)
        x.add_argument("--lang", help="the language of the texts (default: the world's first)")
        x.add_argument("--board-preview", action="store_true",
                       help="the site's look: a placeholder where the recorded face will be, the head as the site "
                            "enlarges it")
        x.add_argument("--no-voice", action="store_true", help="narration as subtitles, without asking the server")

    pl = sub.add_parser("play", help="play the episode in a window: tadam play <episode> [--shot sh3 --at 1.5 "
                                     "--paused]; Space pauses it; `tadam play where` says where it stands")
    show_args(pl, "begin at this shot")
    pl.add_argument("--size", default="450x800", help="the window, WxH (450x800)")
    pl.add_argument("--at", type=float, default=0.0, help="seconds into the shot to begin at")
    pl.add_argument("--paused", action="store_true", help="open paused there")
    pl.add_argument("--json", action="store_true", help="(tadam play where) the state as JSON")
    fr = sub.add_parser("frames", help="PNG frames: --shot sh3 --at 1.5, or --sheet (a frame from every shot)")
    show_args(fr, "the shot of the frame")
    fr.add_argument("--at", type=float, help="seconds into the shot (default: its middle)")
    fr.add_argument("--sheet", action="store_true", help="one contact sheet: the middle of every shot, labelled")
    fr.add_argument("--around", type=float, help="seconds into the shot: several frames round that moment, and a "
                                                  "strip of them (the motion, not one pose)")
    fr.add_argument("--frames", type=int, default=6, help="(--around) how many frames (6)")
    fr.add_argument("--span", type=float, default=1.0, help="(--around) over how many seconds (1.0)")
    fr.add_argument("--out", help="the PNG to write (default: .tadam/frames/<episode>/...)")
    fr.add_argument("--json", action="store_true", help="print the paths as JSON")
    sp = sub.add_parser("strip", help="a drawing that is FRAMES shown in turn (a flame, a wing, cloth that stirs): "
                                      "tadam strip <drawing.png> --template 4, then tadam strip <drawing.png> "
                                      "<strip.png> --count 4 --fps 8",
                        description="A puppet's part (heroes/<hero>/puppet/parts/<part>.png) or a set piece "
                                    "(sets/<set>/<piece>.png) may be several drawings shown in turn, round and "
                                    "round. A strip is `count` equal cells in a row, each the whole canvas of the "
                                    "drawing; --template writes one to start from. Free: nothing is painted here.")
    sp.add_argument("drawing", help="the first drawing: a part of a puppet or the image of a set piece")
    sp.add_argument("strip", nargs="?", help="the strip to cut into frames")
    sp.add_argument("--template", type=int, metavar="N", help="write a strip of N cells, the drawing in each "
                                                              "(redraw cells 2..N in it)")
    sp.add_argument("--count", type=int, help="how many cells the strip has (2..16)")
    sp.add_argument("--fps", type=float, default=8.0, help="frames a second, 0.5..30 (8)")
    sp.add_argument("--mode", choices=["loop", "pingpong", "once"], default="loop",
                    help="loop 1 2 3 4 1 2.. (default), pingpong 1 2 3 4 3 2 1.., once: up to the last and stays")
    sp.add_argument("--offset", type=float, default=0.0, help="the share of the round it starts at, 0..1 (so that "
                                                              "two drawings do not tick together)")
    sp.add_argument("--order", help="its own order with holds instead of --mode: 1,1,1,1,2,3,2 (a blink)")
    sp.add_argument("--replace-first", action="store_true",
                    help="write the strip's first cell over the drawing (default: the drawing stays as it is)")
    sp.add_argument("--off", action="store_true", help="one picture again: remove the frames and the record")
    sp.add_argument("--out", help="(--template) the strip to write (default: .tadam/strip/...)")
    sp.add_argument("--json", action="store_true", help="print the result as JSON")
    fm = sub.add_parser("film", help="a draft MP4 of the episode (picture, narration, music, subtitles)")
    show_args(fm)
    fm.add_argument("--out", help="the MP4 (default: .tadam/films/<episode>.mp4)")

    jn = sub.add_parser("join", help="become an editor: your email, the code from the letter, the studio's rules, "
                                     "the agreement YOU type, a key (run it yourself in your own terminal)")
    jn.add_argument("email", nargs="?", help="your email (asked when left out)")
    jn.add_argument("--lang", choices=["ru", "en"], default="ru", help="the language of the rules (ru)")
    jn.add_argument("--terms", action="store_true", help="also show the full Editor Terms before the question")
    lg = sub.add_parser("login", help="this computer gets a studio key: by email and code (like join; the rules are "
                                      "accepted already), or --key (typed hidden, or TADAM_STUDIO_KEY)")
    lg.add_argument("email", nargs="?", help="your email (asked when left out)")
    lg.add_argument("--key", action="store_true", help="type an existing studio key (hidden) instead of the email")
    lg.add_argument("--staff", action="store_true", help="the project's owner: store the staff key (tdm_..., typed "
                                                          "hidden, or TADAM_STAFF_KEY) for `tadam review`")
    lg.add_argument("--lang", choices=["ru", "en"], default="ru", help="the language of the rules, if asked (ru)")
    lg.add_argument("--terms", action="store_true", help="also show the full Editor Terms, if the rules are asked")
    lg.add_argument("--json", action="store_true")
    lo = sub.add_parser("logout", help="forget the stored keys of this server")
    lo.add_argument("--staff", action="store_true", help="only the staff key")
    ru = sub.add_parser("rules", help="read the studio's rules (no sign-in needed)")
    ru.add_argument("--lang", choices=["ru", "en"], default="ru")
    ru.add_argument("--terms", action="store_true", help="also the full Editor Terms")
    ps = sub.add_parser("push", help="send the world folder to the server (only what changed)")
    ps.add_argument("--confirm", action="store_true",
                    help="accept a breaking change that makes other people's sent roles stale (the project's owner "
                         "only, after the person said yes to exactly that)")
    ps.add_argument("--json", action="store_true", help="print the server's answer as JSON")
    pu = sub.add_parser("pull", help="get the server's last revision: merge it into this folder, or fetch a world "
                                     "into a new folder")
    pu.add_argument("slug", nargs="?", help="the world (default: this folder's)")
    pu.add_argument("--dir", help="where the new folder goes (a first pull; default: here)")
    pu.add_argument("--json", action="store_true")
    df = sub.add_parser("diff", help="what changed: server -> this folder; <rev> -> this folder; <rev> <rev>")
    df.add_argument("revs", nargs="*", help="0, 1 or 2 revisions (revisions this folder pushed or pulled)")
    df.add_argument("--json", action="store_true")
    stt = sub.add_parser("status", help="your worlds and episodes on the server, submissions, remarks, what is "
                                        "missing before a submission")
    stt.add_argument("--json", action="store_true")

    sb = sub.add_parser("submit", help='send an episode to the owner: tadam submit <episode> "<note>" (only after '
                                       'the person said to send it)')
    sb.add_argument("episode", type=int)
    sb.add_argument("note", nargs="?", default="", help="a word to the owner")
    sb.add_argument("--kind", choices=["publish", "revision"], help="default: publish, or revision for a published "
                                                                     "episode")
    sb.add_argument("--json", action="store_true")
    wd = sub.add_parser("withdraw", help="take back the open submission of this world")
    rp = sub.add_parser("reply", help='answer in the thread of the open submission: tadam reply "<text>"')
    rp.add_argument("text")
    rp.add_argument("--shot", help="about this shot (sh3)")
    for x in (wd, rp):
        x.add_argument("--episode", type=int, help="the submission of this episode")
        x.add_argument("--id", help="the submission's id (`tadam status` lists them)")
        x.add_argument("--json", action="store_true")
    up = sub.add_parser("unpublish", help='ask the owner to take the world (or --episode N) off the site: '
                                          'tadam unpublish "<reason>"')
    up.add_argument("reason")
    up.add_argument("--episode", type=int)
    up.add_argument("--json", action="store_true")
    sv = sub.add_parser("studio-version", help="mark a film of your own scene as the episode's studio version: "
                                               "tadam studio-version <episode> <videoId> (none: unmark)")
    sv.add_argument("episode", type=int)
    sv.add_argument("version", help="the video's id from its page on the site, or none")
    sv.add_argument("--json", action="store_true")

    rv = sub.add_parser("review", help="the project's owner only (staff key): the queue of submissions and the "
                                       "decisions")
    rs = rv.add_subparsers(dest="what", metavar="<what>")
    rl = rs.add_parser("list", help="the queue (pending, oldest first)")
    rl.add_argument("--status", choices=["pending", "approved", "changes", "rejected", "withdrawn"], default="pending")
    rl.add_argument("--all", action="store_true", help="every status")
    rl.add_argument("--kind", choices=["publish", "revision", "unpublish"])
    rl.add_argument("--of", dest="of_world", metavar="SLUG", help="only this world")
    rl.add_argument("--json", action="store_true")
    rsh = rs.add_parser("show", help="one submission: video, world, heroes, script by shots, check, impact, thread")
    rsh.add_argument("id")
    rsh.add_argument("--lang", choices=["ru", "en"], default="ru")
    rsh.add_argument("--json", action="store_true")
    ra = rs.add_parser("approve", help="approve (you type the id to confirm)")
    ra.add_argument("id")
    ra.add_argument("--note", help="a word to the author")
    ra.add_argument("--stale-version", action="store_true", help="approve although the studio video is older than "
                                                                 "the current film (you watched it)")
    ra.add_argument("--confirm-breaking", action="store_true", help="accept a breaking revision that makes other "
                                                                    "people's sent roles stale")
    ra.add_argument("--slug", help="a new address for the world (its first publication only)")
    rr = rs.add_parser("return", help='return with remarks: tadam review return <id> "<remarks>" '
                                      '[--shot sh3 "<remark>"]...')
    rr.add_argument("id")
    rr.add_argument("text")
    rr.add_argument("--shot", nargs=2, action="append", default=[], metavar=("SHOT", "REMARK"),
                    help="a remark about one shot (repeat)")
    rj = rs.add_parser("reject", help="reject with a reason (you type the id to confirm)")
    rj.add_argument("id")
    rj.add_argument("reason")
    ry = rs.add_parser("reply", help="write in the thread as the owner")
    ry.add_argument("id")
    ry.add_argument("text")
    ry.add_argument("--shot")
    for x in (ra, rr, rj, ry):
        x.add_argument("--json", action="store_true")
    return ap


def _cast(pairs: list[str]) -> dict:
    from tadam.world import WorldError
    out = {}
    for p in pairs:
        if "=" not in p:
            raise WorldError(f"--cast {p}: write KEY=HERO, like det=detective")
        k, v = p.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def cmd_new(a) -> int:
    from tadam import new
    if a.what == "world":
        root = new.world(Path(a.dir), a.slug, a.title, ("ru", "en") if a.en else ("ru",))
        _out(f"world: {root}\nnext: write world.json (title, bible), then `tadam new hero <slug>`")
        return 0
    w = _world(a)
    if a.what == "hero":
        d = new.hero(w, a.slug, a.name, a.height)
        _out(f"hero: {d / 'hero.json'}\nnext: `tadam hero make {a.slug} \"<what the hero looks like>\"`")
    elif a.what == "set":
        d = new.set_(w, a.slug, a.name)
        _out(f"set: {d}\nnext: describe the room and the pieces in kit.json, then `tadam set make {a.slug}`")
    elif a.what == "episode":
        d = new.episode(w, a.n, a.set_slug, _cast(a.cast))
        _out(f"episode: {d / 'script.json'}\nnext: write the script, then `tadam check {a.n}`")
    else:
        _out("tadam new world | hero | set | episode")
        return 2
    return 0


def cmd_hero(a) -> int:
    from tadam import hero
    if a.what == "check":
        return _hero_check(_world(a), a.slug, a.json)
    if a.what == "seated":
        return _hero_seated(_world(a), a.slug, a.all, a.force)
    if a.what != "make":
        _out('tadam hero make <slug> "<description>"  |  tadam hero check <slug>  |  tadam hero seated <slug>|--all')
        return 2
    w = _world(a)
    if not a.mannequin:
        _out(f"Paints 2 pictures with YOUR OpenAI key at {a.quality} quality (portrait + pattern sheet; one more per "
             f"repainted sheet, at most {max(a.attempts - 1, 0)}): about $0.05 a hero at medium, several times more "
             f"at high.")
    r = hero.make(w, a.slug, a.description, style=a.style, rig=a.rig, quality=a.quality, model=a.model,
                  attempts=a.attempts, mannequin=a.mannequin, log=_out)
    _out(f"{a.slug}: {hero.describe(r)}")
    if not r["passed"]:
        return 1
    if a.no_actions:
        return 0
    from tadam.engine import EngineError
    _out(f"checking every action on {a.slug} in the engine ...")
    try:
        return _hero_check(w, a.slug, False)
    except EngineError as e:
        _out(f"the action check did not run ({e}); run `tadam hero check {a.slug}` when the engine works")
        return 0


def _hero_check(w, slug: str, as_json: bool) -> int:
    from tadam import actions, seated
    from tadam.engine import EngineError
    res = actions.run(w, slug)
    _out(json.dumps(res, ensure_ascii=False, indent=1) if as_json else (slug + ":" + chr(10) + actions.table(res)))
    # (the studio's picture of the hero seated: made with the check, once per cut of the puppet)
    if seated.state(w.puppet_dir(slug)) != "ok":
        try:
            seated.make(w.puppet_dir(slug), log=(lambda *_: None) if as_json else _out)
        except EngineError as e:
            if not as_json:
                _out(f"the seated picture was not drawn ({e}); run `tadam hero seated {slug}`")
    return 0 if res["passed"] else 1


def _hero_seated(w, slug: str | None, every: bool, force: bool) -> int:
    from tadam import seated
    from tadam.engine import EngineError
    if not slug and not every:
        _out("tadam hero seated <slug>  |  tadam hero seated --all")
        return 2
    heroes = [slug] if slug else sorted(p.parent.parent.name for p in (w.root / "heroes").glob("*/puppet/rig.json"))
    bad = 0
    for h in heroes:
        st = seated.state(w.puppet_dir(h))
        if st == "ok" and not force:
            _out(f"{h}: {seated.FILE} is up to date")
            continue
        try:
            seated.make(w.puppet_dir(h), log=_out)
        except EngineError as e:
            bad += 1
            _out(f"{h}: not drawn ({e})")
    return 1 if bad else 0


def cmd_set(a) -> int:
    from tadam import setmake
    if a.what != "make":
        _out("tadam set make <slug>")
        return 2
    w = _world(a)
    if not (a.layout_only or a.placeholder):
        _out(f"Paints the room and every piece with YOUR OpenAI key at {a.quality} quality (one picture each): "
             f"about $0.04-0.1 a set at medium, several times more at high.")
    setmake.make(w, a.slug, set(filter(None, a.only.split(","))), a.layout_only, log=_out, quality=a.quality,
                 plain=a.placeholder)
    return 0


def cmd_plan(a) -> int:
    from tadam import recipes
    w = _world(a)
    if a.recipes:
        e = recipes.Expander({}, w, a.episode)
        out = {"recipes": {"with a line": list(recipes.LINE_RECIPES), "without words": list(recipes.SILENT_RECIPES),
                           "the frame": list(recipes.FRAME_RECIPES)},
               "spots": {k: (v.get("about") or {}).get("ru", "") if isinstance(v.get("about"), dict) else str(v.get("about") or "")
                         for k, v in e.spots().items()},
               "props": e.props(), "set": e.set_slug, "cast": e.cast, "sounds": sorted(e.sounds)}
        _out(json.dumps(out, ensure_ascii=False, indent=1))
        return 0
    ok, notes = recipes.write(w, a.episode)
    if a.json:
        _out(json.dumps({"ok": ok, "notes": [{"level": n.level, "where": n.where, "message": n.message} for n in notes]},
                        ensure_ascii=False, indent=1))
    else:
        for n in notes:
            _out(f"{ {'error': 'ERROR', 'warning': 'warn ', 'direction': 'film '}[n.level]} {n.where}: {n.message}")
        _out(f"episodes/{a.episode}/script.json written from the plan" if ok else "nothing written: fix the errors")
        if ok:
            _out(f"next: tadam check {a.episode} --engine, then tadam frames {a.episode} --sheet")
    return 0 if ok else 1


def cmd_check(a) -> int:
    from tadam import check, issues
    w = _world(a)
    found = check.check_world(w.root, a.episode)
    if a.engine and not any(i.level == "error" for i in found):
        found += _engine_checks(w, a.episode)
    if a.json:
        _out(json.dumps(issues.result(found), ensure_ascii=False, indent=1))
    else:
        shown = found if a.verbose else [i for i in found if i.level != "info"]
        _out(issues.format_text(shown))
        hidden = len(found) - len(shown)
        if hidden:
            _out(f"({hidden} info note(s) not shown: --verbose shows them)")
        for line in check.lengths(w.root, a.episode):
            _out(line)
    return 1 if any(i.level == "error" for i in found) else 0


def _engine_checks(w, episode) -> list:
    from tadam import engine, resolve
    from tadam.issues import Issue
    from tadam.world import read_json
    out = []
    for n in ([episode] if episode else w.episodes()):
        script, _ = read_json(w.episode_dir(n) / "script.json")
        if not isinstance(script, dict):
            continue
        for d in resolve.write_scenes(w, n, script, w.langs()[0]):
            spec, _ = read_json(d / "scene.json")
            res = engine.run_check(d, float(spec.get("seconds", 4)))
            where = f"episodes/{n} shot {d.name}"
            if res is None:
                out.append(Issue("error", where, "engine_failed", "the scene did not play to its end in the engine"))
                continue
            for key, spans in res.get("problems", {}).items():
                kind, who = (key.split("|", 1) + [""])[:2]
                spans = [sp for sp in spans if isinstance(sp, list) and sp[1] - sp[0] >= 0.4] if kind != "never" else spans
                if spans or kind == "never":
                    out.append(Issue(engine.LEVELS.get(kind, "error"), f"{where} {who}", f"engine_{kind}", engine.WORDS.get(kind, kind)))
    return out


def _episode(a):
    from tadam import episode, tts
    w = _world(a)
    ep = episode.build(w, a.episode, lang=a.lang, link=None if a.no_voice else tts.link_from_env(),
                       voice=not a.no_voice)
    for note in ep.notes:
        _out(note)
    return ep


def cmd_play(a) -> int:
    from tadam import render
    if a.episode == "where":
        return cmd_play_where(a)
    try:
        win = tuple(int(x) for x in a.size.lower().split("x"))
        assert len(win) == 2 and min(win) > 0
    except (ValueError, AssertionError):
        _out(f"--size {a.size}: write WxH, like 450x800")
        return 2
    ep = _episode(a)
    start = ep.index(a.shot) if a.shot else 0
    if a.at < 0 or a.at > ep.shots[start].seconds:
        _out(f"--at {a.at:g}: shot {ep.shots[start].id} lasts {ep.shots[start].seconds:g} s")
        return 2
    _out(f"playing episode {ep.n} from {ep.shots[start].id} ({ep.seconds - ep.shots[start].start:.1f} s). "
         f"Space pauses, arrows step, M marks, B opens the action library, Esc closes; `tadam play where` tells "
         f"Claude where it stands. Changes in the world are played at once.")

    def again():
        from tadam import episode, tts
        e = episode.build(ep.world, a.episode, lang=a.lang, link=None if a.no_voice else tts.link_from_env(),
                          voice=not a.no_voice)
        for note in e.notes:
            _out(note)
        return e

    render.play(ep, start, a.board_preview, win, log=_out, start_at=a.at, paused=a.paused, rebuild=again)
    return 0


def cmd_play_where(a) -> int:
    from tadam import where
    w = _world(a)
    rep = where.report(w, where.read_state(w))
    if a.json:
        _out(json.dumps(rep, ensure_ascii=False, indent=1))
    else:
        _out(where.text(rep))
    return 0 if rep.get("found") else 1


def cmd_strip(a) -> int:
    import json
    from pathlib import Path
    from tadam import strip
    from tadam.world import WorldError
    w = _world(a)
    image = Path(a.drawing)
    if not image.is_absolute():
        image = (w.root / image) if (w.root / image).exists() or not image.exists() else image.resolve()
    if a.off:
        res = strip.clear(w, image)
        text = (f"{res['drawing']} is one picture again" + (f" (removed {', '.join(res['removed'])})"
                                                           if res["removed"] else ""))
    elif a.template:
        res = strip.template(w, image, a.template, Path(a.out) if a.out else None)
        text = (f"the strip to start from: {res['strip']}\n{res['cells']} cells of {res['cell'][0]}x{res['cell'][1]}, "
                f"the drawing in each. Redraw cells 2..{res['cells']} (keep every cell's size and the place of the "
                f"joint), then: tadam strip {res['drawing']} <strip.png> --count {res['cells']} --fps 8")
    else:
        if not a.strip or not a.count:
            _out("tadam strip <drawing.png> --template 4      a strip to start from\n"
                 "tadam strip <drawing.png> <strip.png> --count 4 [--fps 8 --mode loop --offset 0.25]\n"
                 "tadam strip <drawing.png> --off              one picture again")
            return 2
        order = None
        if a.order:
            try:
                order = [int(v) for v in a.order.split(",") if v.strip()]
            except ValueError:
                raise WorldError("--order: frame numbers with commas, like 1,1,1,2,3,2") from None
        res = strip.cut(w, image, Path(a.strip), a.count, a.fps, a.mode, a.offset, order, a.replace_first)
        text = (f"{res['drawing']} is {a.count} frames at {a.fps:g} a second ({res['where']})\n"
                + "\n".join("  " + f for f in res["frames"]))
        if res["first"] == "kept_differs":
            text += ("\nthe strip's first cell differs from the drawing: the drawing was left as it is, it is frame 1 "
                     "(--replace-first writes the cell over it)")
        elif res["first"] == "replaced":
            text += f"\nthe drawing was replaced by the strip's first cell; the old one is kept in {res['before']}"
        if res.get("hero"):
            text += (f"\nthe puppet's rig.json changed: play its actions again, `tadam hero check {res['hero']}` "
                     f"(free, about half a minute)")
        text += "\nsee it: tadam play <episode>   ·   check: tadam check"
    _out(json.dumps(res, ensure_ascii=False, indent=2) if a.json else text)
    return 0


def cmd_frames(a) -> int:
    from tadam import render
    clock = render.Clock()
    ep = _episode(a)
    if a.around is not None:
        if not a.shot:
            _out("tadam frames <episode> --shot <id> --around <seconds> [--frames 6] [--span 1.0]")
            return 2
        i = ep.index(a.shot)
        s = ep.shots[i]
        if a.around < 0 or a.around > s.seconds:
            _out(f"--around {a.around:g}: shot {s.id} lasts {s.seconds:g} s")
            return 2
        if a.frames < 1 or a.frames > 24 or a.span <= 0:
            _out("--frames: 1 to 24; --span: more than 0 seconds")
            return 2
        times = render.around_times(a.around, s.seconds, a.frames, a.span)
        d = render.frames_dir(ep)
        pngs = render.snaps(ep, [(i, t, d / f"{s.id}@{t:.2f}.png") for t in times], a.board_preview)
        out = Path(a.out).resolve() if a.out else d / f"{s.id}~{a.around:.2f}.png"
        strip = render.make_strip(ep, s.id, pngs, times, out, at=a.around)
        res = {"strip": strip.as_posix(), "frames": [{"shot": s.id, "at": t, "png": p.as_posix()}
                                                     for t, p in zip(times, pngs)]}
        res["seconds"] = clock()
        if a.json:
            _out(json.dumps(res, ensure_ascii=False, indent=1))
        else:
            _out(res["strip"])
        return 0
    if a.sheet:
        out = Path(a.out).resolve() if a.out else None
        path, _ = render.sheet(ep, out, a.board_preview)
        res = {"sheet": path.as_posix(), "shots": [{"shot": s.id, "at": round(s.seconds / 2, 2),
                                                   "seconds": s.seconds, "remark": s.remark} for s in ep.shots]}
    else:
        if not a.shot:
            _out("tadam frames <episode> --shot <id> [--at seconds], or --sheet")
            return 2
        i = ep.index(a.shot)
        s = ep.shots[i]
        at = s.seconds / 2 if a.at is None else a.at
        if at < 0 or at > s.seconds:
            _out(f"--at {at:g}: shot {s.id} lasts {s.seconds:g} s")
            return 2
        out = Path(a.out).resolve() if a.out else render.frames_dir(ep) / f"{s.id}@{at:.2f}.png"
        render.snaps(ep, [(i, at, out)], a.board_preview)
        res = {"frames": [{"shot": s.id, "at": round(at, 2), "png": out.as_posix()}]}
    res["seconds"] = clock()
    if a.json:
        _out(json.dumps(res, ensure_ascii=False, indent=1))
    else:
        for f in res.get("frames", []):
            _out(f["png"])
        if "sheet" in res:
            _out(res["sheet"])
    return 0


def cmd_film(a) -> int:
    from tadam import render
    clock = render.Clock()
    ep = _episode(a)
    out = Path(a.out).resolve() if a.out else ep.world.work_dir() / "films" / f"{ep.n}.mp4"
    _out(f"filming episode {ep.n}: {len(ep.shots)} shots, {ep.seconds:.1f} s ...")
    render.film(ep, out, a.board_preview, log=_out)
    _out(f"{out.as_posix()}\nfilm {ep.seconds:.1f} s, rendered in {clock():.0f} s")
    return 0


def cmd_cover(a) -> int:
    from tadam import cover
    ep = _episode_of(a, a.episode)
    res = cover.make(ep, a.shot, a.at, a.board_preview)
    _out(f"cover: {res['path']} ({res['size'][0]}x{res['size'][1]}, a frame of shot {res['shot']} at {res['at']:g} s)")
    if res.get("moved"):
        _out(f"the old cover is kept in {res['moved']}")
    if res.get("declared"):
        _out(f"sources.json: {res['rel']} = generated by tadam cover (a frame of the world's own pictures)")
    return 0


def _episode_of(a, n):
    """The episode `n` (default: the world's first) for a command that needs one built, with no narration voice."""
    from tadam import episode
    from tadam.world import WorldError
    w = _world(a)
    eps = w.episodes()
    n = n or (eps[0] if eps else None)
    if not n:
        raise WorldError("the world has no episode yet: a cover is a frame of one (`tadam new episode 1`)")
    ep = episode.build(w, n, lang=a.lang, link=None, voice=False)
    return ep


# ------------------------------------------------------------------------------------------------ the server

def _api(required: bool = True):
    from tadam import api, link
    lk = link.current()
    if lk is None:
        if required:
            raise api.no_key()
        return None
    return api.Api(lk)


def _read_key(env_name: str | None = None, prompt: str = "studio key (tds_..., hidden): ") -> str | None:
    """The key: from the env, else typed (hidden) at a real keyboard. Never echoed, never printed."""
    import getpass
    import os
    from tadam import link
    env_name = env_name or link.KEY_ENV
    env = (os.environ.get(env_name) or "").strip()
    if env:
        return env
    if not (sys.stdin.isatty() and sys.stdout.isatty()):
        flag = "--staff" if env_name == link.STAFF_ENV else "--key"
        _out(f"tadam login {flag} reads the key from a real keyboard (hidden), or from {env_name}:\n"
             f"  run it yourself in a terminal, or: skey run --only {env_name} -- tadam login {flag}\n"
             "Never paste the key into a chat.")
        return None
    try:
        return getpass.getpass(prompt).strip()
    except (EOFError, KeyboardInterrupt):
        return None


def cmd_join(a) -> int:
    from tadam import join, keyboard, link
    keyboard.require("`tadam join` (your email, the code from the letter and your agreement to the studio's rules)")
    url = link.server_url()
    _out(f"joining the studio of {url}: a code goes to your email; then the studio's rules, in full; you accept them "
         f"by typing the word yourself")
    _joined(join.email_flow(url, keyboard.ask, _out, a.email, a.lang, a.terms, mode="join"))
    return 0


def _joined(j) -> None:
    if j.version:
        _out(f"accepted the studio's rules, version {j.version} (a copy comes by email)")
    if j.stored:
        _out(f"signed in as {j.email}; the studio key is stored in {j.stored} (only for you; never shown; "
             f"`tadam logout` removes it)")
        _out("next: `tadam new world <slug>`, or `tadam status`")
    else:
        _out(f"{j.email}: the rules are accepted, but no key came" + ("" if j.access else " (studio access is off)"))


def cmd_login(a) -> int:
    import os
    from tadam import api, join, keyboard, link
    if a.staff:
        return _login_staff(a)
    if not (a.key or (os.environ.get(link.KEY_ENV) or "").strip()):
        keyboard.require("`tadam login` (your email and the code from the letter)")
        _joined(join.email_flow(link.server_url(), keyboard.ask, _out, a.email, a.lang, a.terms, mode="login"))
        return 0
    key = _read_key()
    if not key:
        return 2
    if not link.looks_like_key(key):
        _out("that is not a studio key (tds_<8 letters>_<secret>): make one in the cabinet (studio.tadamshow.com)")
        return 2
    url = link.server_url()
    lk = link.Link(url, key)
    try:
        me = api.Api(lk).get("/api/studio/me")
    except api.ApiError as e:
        _out(f"not stored: {join.banned(e) or e}")
        return 1
    user = me.get("user") or {}
    who = {"id": user.get("id"), "handle": user.get("handle")}
    path = link.store(url, key, who)
    rules = me.get("rules") or {}
    info = {"server": url, "user": link.mask_email(user.get("email")), "access": bool(me.get("access")),
            "staff": bool(me.get("staff")), "rulesOutdated": bool(rules.get("outdated")), "stored": str(path)}
    if a.json:
        _out(json.dumps(info, ensure_ascii=False, indent=1))
        return 0
    _out(f"signed in to {url} as {info['user']}" + (" (the project's owner side)" if info["staff"] else ""))
    _out(f"the key is stored in {path} (only for you; `tadam logout` removes it)")
    if not info["access"] and not rules.get("accepted"):
        _out("studio access is not on yet: accept the studio's rules first (`tadam join`, yourself, in a terminal)")
    if info["rulesOutdated"] and info["staff"]:
        # the server does not ask the project's owner side (staff admin+) to accept the editors' rules
        _out("the studio's rules have a new version (the project's owner side is not asked to accept it)")
    elif info["rulesOutdated"]:
        if keyboard.real():
            v = join.accept_new_rules(api.Api(lk), keyboard.ask, _out, me, a.lang, a.terms)
            _out(f"accepted the studio's rules, version {v}")
        else:
            _out("the studio's rules have a new version: pushing and voicing wait until you accept it. Run "
                 "`tadam login --key` yourself in a terminal: it shows the rules and you type the agreement.")
    return 0


def _login_staff(a) -> int:
    from tadam import api, link
    key = _read_key(link.STAFF_ENV, "staff key (tdm_..., hidden): ")
    if not key:
        return 2
    if not link.looks_like_staff_key(key):
        _out("that is not a staff key (tdm_<8 letters>_<secret>): make one in the admin (API keys)")
        return 2
    url = link.server_url()
    try:
        api.Api(link.Link(url, key)).get("/api/admin/studio/submissions?limit=1")
    except api.ApiError as e:
        _out(f"not stored: {e}" + (" (the review needs an admin's key)" if e.status == 403 else ""))
        return 1
    path = link.store_staff(url, key)
    _out(f"the staff key for `tadam review` is stored in {path} (only for you; `tadam logout --staff` removes it)")
    return 0


def cmd_logout(a) -> int:
    import os
    from tadam import link
    url = link.server_url()
    if a.staff:
        _out(f"the staff key of {url} is removed" if link.forget(url, staff_only=True)
             else f"no stored staff key for {url}")
        return 0
    _out(f"the keys of {url} are removed" if link.forget(url) else f"no stored key for {url}")
    for env in (link.KEY_ENV, link.STAFF_ENV):
        if os.environ.get(env):
            _out(f"({env} is still set in this shell: it is used while it is set)")
    return 0


def cmd_rules(a) -> int:
    from tadam import api, join, link
    r = join.get_rules(api.Api(link.Link(link.server_url(), "")), a.lang)
    join.show_rules(r, _out, a.terms)
    _out("to accept them: `tadam join` (yourself, in your own terminal)")
    return 0


def cmd_push(a) -> int:
    from tadam import sync
    w = _world(a)
    res = sync.push(w.root, _api(), confirm=a.confirm, log=_out)
    _out(json.dumps(res.response, ensure_ascii=False, indent=1) if a.json else sync.describe_push(res))
    return 0 if (res.response.get("check") or {}).get("ok", True) else 1


def cmd_pull(a) -> int:
    from tadam import sync
    root = None if a.dir else sync.find_root(a.world)
    if root is not None and a.slug and sync.world_slug(root) != a.slug:
        raise sync.SyncError(f"you are inside the folder of another world: run `tadam pull {a.slug}` outside it, "
                             f"or add --dir <folder>")
    res = sync.pull(_api(), a.slug, root, Path(a.dir).resolve() if a.dir else None, log=_out)
    if a.json:
        _out(json.dumps({"root": str(res.root), "rev": res.rev, "first": res.first, "taken": res.taken,
                         "kept": res.kept, "conflicts": [p + ".server" for p in res.conflicts],
                         "removed": res.removed, "keptRemoved": res.kept_removed,
                         "movedTo": str(res.moved_to) if res.moved_to else None}, ensure_ascii=False, indent=1))
    else:
        _out(sync.describe_pull(res))
    return 0


def cmd_diff(a) -> int:
    from tadam import sync
    w = _world(a)
    if len(a.revs) > 2 or not all(r.isdigit() for r in a.revs):
        _out("tadam diff [rev [rev]]: revision numbers")
        return 2
    sides = ("server", "local") if not a.revs else (a.revs[0], "local") if len(a.revs) == 1 else tuple(a.revs)
    d = sync.diff(w.root, sides[0], sides[1], _api(required=sides[0] == "server"))
    _out(json.dumps(d, ensure_ascii=False, indent=1) if a.json else sync.describe_diff(d))
    return 0


def cmd_status(a) -> int:
    from tadam import sync
    s = _api().get("/api/studio/status")
    if a.json:
        _out(json.dumps(s, ensure_ascii=False, indent=1))
        return 0
    root = sync.find_root(a.world)
    _out(sync.describe_status(s, sync.read_link(root) if root else None))
    from tadam import submissions
    lines = submissions.threads(_api(), s)
    if lines:
        _out("the open submissions and their threads:")
        _out("\n".join(lines))
    return 0


# ------------------------------------------------------------------------------------------------ submissions

def _slug(a) -> str:
    from tadam import sync
    from tadam.world import WorldError
    root = sync.find_root(a.world)
    if root is None:
        raise WorldError("run it inside the world's folder (or name it with --world <folder>)")
    return sync.world_slug(root)


def _decided(a, d: dict) -> int:
    from tadam import submissions
    _out(json.dumps(d, ensure_ascii=False, indent=1) if a.json else submissions.describe_decided(d))
    return 0


def cmd_submit(a) -> int:
    from tadam import submissions
    slug = _slug(a)
    d = submissions.submit(_api(), slug, a.episode, a.note, a.kind)
    if not a.json:
        _out(f"episode {a.episode} of {slug} is ready and went to the owner: they watch the studio version and "
             f"approve it or return it with remarks (`tadam status` shows the answer and the thread)")
    return _decided(a, d)


def cmd_withdraw(a) -> int:
    from tadam import submissions
    api = _api()
    x = submissions.pick_open(api, _slug(a), a.episode, a.id)
    return _decided(a, submissions.withdraw(api, x["id"]))


def cmd_reply(a) -> int:
    from tadam import submissions
    api = _api()
    x = submissions.pick_open(api, _slug(a), a.episode, a.id)
    return _decided(a, submissions.reply(api, x["id"], a.text, a.shot))


def cmd_unpublish(a) -> int:
    from tadam import submissions
    return _decided(a, submissions.unpublish(_api(), _slug(a), a.reason, a.episode))


def cmd_studio_version(a) -> int:
    from tadam import submissions
    vid = None if a.version.strip().lower() in ("none", "null", "-") else a.version.strip()
    d = submissions.studio_version(_api(), _slug(a), a.episode, vid)
    _out(json.dumps(d, ensure_ascii=False, indent=1) if a.json else submissions.describe_marked(d))
    return 0


# ------------------------------------------------------------------------------------------------ the owner's review

def _staff_api():
    from tadam import api, link
    lk = link.staff()
    if lk is None:
        raise api.ApiError(0, "no_key", f"`tadam review` is for the project's owner: it needs a staff key "
                                        f"(`tadam login --staff`, or set {link.STAFF_ENV})")
    return api.Api(lk)


def _confirm_id(sid: str, verb: str, api) -> bool:
    """The person types the submission's id at their own keyboard; anything else stops, nothing is sent."""
    from tadam import keyboard, submissions
    keyboard.require(f"the confirmation to {verb} a submission")
    r = submissions.review(api, sid)
    s, w, e = r.get("submission") or {}, r.get("world") or {}, r.get("episode")
    _out(f"to {verb}: {s.get('kind')} of {w.get('slug')}" + (f" episode {e.get('number')}" if e else " (the world)")
         + f", now {s.get('status')}")
    try:
        typed = keyboard.ask(f"type the submission id to {verb} it ({sid}): ", f"the confirmation to {verb}")
    except (EOFError, KeyboardInterrupt):
        typed = ""
    if typed.strip() != sid:
        _out(f"not {verb}d: the id was not typed (nothing was sent)".replace("rejectd", "rejected"))
        return False
    return True


def cmd_review(a) -> int:
    from tadam import submissions
    if a.what is None:
        _out('tadam review list | show <id> | approve <id> | return <id> "<remarks>" [--shot sh3 "<remark>"] | '
             'reject <id> "<reason>" | reply <id> "<text>"')
        return 2
    api = _staff_api()
    if a.what == "list":
        rows = submissions.queue(api, None if a.all else a.status, a.kind, a.of_world)
        _out(json.dumps(rows, ensure_ascii=False, indent=1) if a.json else submissions.describe_queue(rows))
        return 0
    if a.what == "show":
        r = submissions.review(api, a.id, a.lang)
        _out(json.dumps(r, ensure_ascii=False, indent=1) if a.json else submissions.describe_review(r))
        return 0
    if a.what == "approve":
        if not _confirm_id(a.id, "approve", api):
            return 2
        return _decided(a, submissions.approve(api, a.id, a.note, a.confirm_breaking, a.stale_version, a.slug))
    if a.what == "reject":
        if not _confirm_id(a.id, "reject", api):
            return 2
        return _decided(a, submissions.reject(api, a.id, a.reason))
    if a.what == "return":
        return _decided(a, submissions.return_(api, a.id, a.text, [(sh, t) for sh, t in a.shot]))
    if a.what == "reply":
        return _decided(a, submissions.reply(api, a.id, a.text, a.shot, owner=True))
    return 2


# ------------------------------------------------------------------------------------------------ actions

def _maybe_world(a):
    """The world folder when there is one here (an action works without one: the core library, the proof bodies)."""
    from tadam.world import WorldError, find_world
    try:
        return find_world(a.world)
    except WorldError:
        return None


def cmd_action(a) -> int:
    from tadam import actionkit as ak
    root = _maybe_world(a)
    if a.what == "list" or a.what is None:
        if getattr(a, "json", False):
            _out(json.dumps({k: {"title": e.title, "group": e.data.get("group"), "where": e.where}
                             for k, e in ak.library(root).items()}, ensure_ascii=False, indent=1))
        else:
            _out(ak.listing(root))
        return 0
    if a.what == "show":
        e = ak.find(a.id, root)
        _out(json.dumps(e.data, ensure_ascii=False, indent=1) if a.json else ak.describe(e))
        return 0
    if a.what == "new":
        if root is None:
            _out("tadam: a world's own action lives in a world folder: run it inside one")
            return 2
        f = ak.new(root, a.id, a.title, a.group)
        _out(f"made {f}: write its phases (skill/reference/mechanics.md), then `tadam action sheet {a.id}` and "
             f"`tadam action check {a.id} --proof`")
        return 0
    heroes = [h.strip() for h in a.heroes.split(",") if h.strip()] if getattr(a, "heroes", None) else None
    if a.what == "check":
        res = ak.check(a.id, root, heroes, a.proof, log=_out)
        _out(json.dumps(res, ensure_ascii=False, indent=1) if a.json else ak.table(res))
        return 0 if res["passed"] else 1
    if a.what == "sheet":
        out, run = ak.sheet(a.id, root, Path(a.out).resolve() if a.out else None, heroes, a.proof, a.frames, log=_out)
        bad = [s for s, runs in run["heroes"].items() if any(not r["pass"] for r in runs)]
        _out(f"the storyboard: {out}" + (f"\nfaults on: {', '.join(bad)}" if bad else ""))
        return 0
    if a.what == "from-poses":
        from tadam import workshop
        if root is None:
            _out("tadam: run it inside the world folder the workshop is open on")
            return 2
        poses, rest = workshop.read_poses(root)
        if (ak.core_dir() / f"{a.id}.json").exists():
            _out(f"tadam: {a.id!r} is a name of the core library: choose another")
            return 2
        f = ak.world_dir(root) / f"{a.id}.json"
        if f.exists() and not a.force:
            _out(f"tadam: actions/{a.id}.json is there already (--force writes over it)")
            return 2
        act = workshop.from_poses(poses, a.id, a.title, a.group, keep_times=not a.retime, base=rest)
        from tadam.jsonfile import write_json
        write_json(f, act, indent=1)
        _out(f"made {f} from {len(poses)} pose(s): now the ways in (ease, holds, swings), then "
             f"`tadam action sheet {a.id}` and `tadam action check {a.id} --proof`")
        return 0
    _out("tadam action list | show <id> | new <id> | check <id> | sheet <id> | from-poses <id>")
    return 2


def cmd_master(a) -> int:
    from tadam import master
    root = _maybe_world(a)
    if root is None:
        _out("tadam: run it inside a world folder (world.json)")
        return 2
    if a.core:
        from tadam.paths import kit_root
        if not (kit_root() / ".git").exists():
            _out("tadam: --core works only in a clone of the kit's repository (the core library is the owner's)")
            return 2
    master.serve(root, a.hero, port=a.port, open_browser=not a.no_open, pack=a.pack, core=a.core, log=_out)
    return 0


def cmd_workshop(a) -> int:
    from tadam import workshop
    root = _maybe_world(a)
    if a.what == "run":
        if root is None:
            _out("tadam: run it inside the world folder the workshop is open on")
            return 2
        _out(json.dumps(workshop.run(root, a.cmds, wait=a.wait), ensure_ascii=False, indent=1))
        return 0
    if a.what == "pose":
        if root is None:
            _out("tadam: run it inside the world folder the workshop is open on")
            return 2
        st = workshop.ask(root, "fix") if a.fix else workshop.read_state(root)
        if a.json:
            _out(json.dumps(st, ensure_ascii=False, indent=1))
        else:
            _out(f"hero {st.get('hero')}, {st.get('poses', 0)} pose(s) fixed" + (" (this one kept)" if a.fix else ""))
            _out("pose: " + json.dumps(st.get("pose") or {}, ensure_ascii=False))
        return 0
    if a.core:
        from tadam.paths import kit_root
        if not (kit_root() / ".git").exists():
            _out("tadam: --core works only in a clone of the kit's repository (the core library is the owner's)")
            return 2
    workshop.open_window(root, a.what, a.core)
    _out("the workshop is open" + (f" on {root}" if root else " on the proof bodies (no world here)")
         + ": `tadam workshop run <commands>` drives it, `tadam workshop pose` reads the pose"
         + "; the buttons for people are in the browser: `tadam master`")
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    # (piped, as Claude reads it: UTF-8 whatever the console's code page is, so Russian texts come out right)
    if hasattr(sys.stdout, "reconfigure") and not sys.stdout.isatty():
        try:
            sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        except (OSError, ValueError):
            pass
    ap = build_parser()
    a = ap.parse_args(argv)
    if a.command == "doctor":
        return doctor.main()
    if a.command is None:
        ap.print_help()
        return 0
    from tadam.api import ApiError
    from tadam.engine import EngineError
    from tadam.mix import MixError
    from tadam.openai_images import GenerationError
    from tadam.sync import SyncError
    from tadam.world import WorldError
    from tadam.actionkit import ActionError
    from tadam.workshop import WorkshopError
    from tadam.master import MasterError
    from tadam.join import Stop, banned
    from tadam.keyboard import NoKeyboard
    from tadam.submissions import Refused, missing_lines
    try:
        return {"new": cmd_new, "hero": cmd_hero, "set": cmd_set, "check": cmd_check, "plan": cmd_plan, "play": cmd_play,
                "frames": cmd_frames, "strip": cmd_strip, "film": cmd_film, "cover": cmd_cover, "login": cmd_login, "logout": cmd_logout, "join": cmd_join,
                "rules": cmd_rules, "push": cmd_push, "pull": cmd_pull, "diff": cmd_diff, "status": cmd_status,
                "submit": cmd_submit, "withdraw": cmd_withdraw, "reply": cmd_reply, "unpublish": cmd_unpublish,
                "studio-version": cmd_studio_version, "review": cmd_review, "action": cmd_action,
                "workshop": cmd_workshop, "master": cmd_master}[a.command](a)
    except Refused as e:
        _out(f"tadam: {e}" + ("\n" + "\n".join(missing_lines(e.missing)) if e.missing else ""))
        return 1
    except Stop as e:
        _out(f"tadam: {e}")
        return e.code
    except NoKeyboard as e:
        _out(f"tadam: {e}")
        return 2
    except ApiError as e:
        _out(f"tadam: {banned(e) or e}")
        return 1
    except (WorldError, GenerationError, EngineError, MixError, SyncError, ActionError, WorkshopError, MasterError) as e:
        _out(f"tadam: {e}")
        return 1
