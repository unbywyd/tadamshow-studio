# The plan of an episode: shots as recipes

Write an episode as a **plan**, `episodes/<n>/plan.json`, and let `tadam plan <n>` film it into `script.json`. In the
plan you are the director: the story, the lines, how each line is said, the rhythm. You do not place heroes or move
the camera: each shot names a **recipe**, a shot that already worked with live recordings, and the kit computes where
the heroes stand, the camera and its moves, the focus, the gaze marks and the technical half of each recording hint.
The result is an ordinary script: the server and the site know nothing of plans (`plan.json` stays on this computer).

```
tadam plan <n> --recipes      the recipes, this world's spots (places to show), props, cast and sounds
tadam plan <n>                plan.json -> script.json and the title of episode.json; exit 1 on an error
tadam check <n> --engine      then the usual check, and tadam frames <n> --sheet to look
```

Edit the PLAN, never the script it wrote: the next `tadam plan` overwrites the script. A shot no recipe does is a
`"raw"` shot: `{"id": "s7", "raw": { ...a shot of the script, see script.md... }}`.

## The plan

```json
{
  "title": {"ru": "Пропавший колокольчик", "en": "The Missing Bell"},
  "logline": {"ru": "У коровы пропал колокольчик.", "en": "The cow's bell is gone."},
  "lines": {
    "cow-1": {"who": "cow", "text": {"ru": "У меня пропал колокольчик.", "en": "My bell is gone."},
              "hint": {"ru": "Спокойно, будто это обычное дело", "en": "Calmly, as if it happens every day"}}
  },
  "shots": [
    {"id": "n0", "recipe": "opening", "narration": {"ru": "Этой ночью...", "en": "Tonight..."}},
    {"id": "t", "recipe": "title"},
    {"id": "s1", "recipe": "over_shoulder", "say": "cow-1", "listener": "det", "remark": {"ru": "Корова пришла с бедой"}}
  ]
}
```

- `lines`: every spoken line by its id; `who` a cast key; `hint` is only HOW to say it (the feeling, the face), one
  short sentence for a stranger with a phone. Where to look and how to hold the phone the recipe adds by itself.
  A line is one breath: 3–9 words. A line with two sentences gets two phrases (the camera can move on the second).
- `remark`: one short line for the viewer about the shot (optional). `about`: a note for the makers.
- `cast` (cast key → hero folder), the music, the title card, the narrator's voice and the songs of the title and
  the end come from the world's newest other episode: every episode of a series shares its frame. A world's first
  episode gives `"cast"` and, if needed, `"series": {"film": {...}, "narrator": {...}, "card_title": {...}}`.

## The recipes

With a line (`say`: a line id; every line is said in exactly one shot):

| recipe | what the viewer sees | for |
|---|---|---|
| `portrait` | one hero to the lens, from head to feet, a slow push to the knees | a statement; the plain way, sparingly |
| `looks_down` | the hero looms over us, tilted (the phone held low) | pressure, suspicion, an order |
| `looks_up` | the hero small, looking up at us (the phone held high) | innocence, an excuse, a plea |
| `over_shoulder` + `listener` | past the listener's blurred head onto the speaker; closer on the 2nd sentence | an answer to someone: the best way |
| `two` + `listener` | both side by side, from the head to the knees | a line said TO someone, plainly |
| `past_to_listener` + `listener` | the speaker at the edge; when the line ends, focus and camera go to the listener | news that lands on the other |
| `whip` + `to` | on the speaker; after the line a whip-pan to `to` with a whoosh | a short sharp question (1–3 words). A HIT |
| `enter` | the hero walks in from the depth of the room, talking | an entrance (the chief storms in) |
| `pause_hit` | two seconds of silence, the music stops, a snap close-up and a jolt on the first word | the punchline, the confession, once. A HIT |

Options: `"do"`: an action of the speaker (`portrait`, `two`); `"react"`: an action of the listener after the line
(`two`, `whip`, `past_to_listener`); `"mirror": true` flips a two-hero recipe left to right; `"prop"`: a picture of
`media/` in the speaker's hand (or `who`'s; `"holder"` names another); `tadam plan --recipes` lists the world's props
with their words. A thing the story names and a hero has: put it in the hand.

Without words (they make the rhythm: deadpan lives in silence):

| recipe | what | fields |
|---|---|---|
| `insert` | a thing or a place of the set, a slow push, its own sound | `spot` (see `--recipes`), `seconds` 1.5–2.5, `sound`, or `narration` |
| `silence` | 2–3 heroes standing, saying nothing | `who`, `seconds`; `through`: a set piece blurred in front (depth) |
| `reaction` | one hero silent, a slow push | `who`, `do` (think, shrug, facepalm…), `desk`: true |
| `narrated` | one hero alone while the narrator speaks | `who`, `narration` |

The frame of every episode: `opening` (the place, the narrator opens the case: `narration`), `title` (the series card
with this episode's title), `end` (the end card; `kicker`: one dry line).

**Spots** are the places of a set worth showing: `set.json` `"spots"` with `about` (what is there, in words: read
them, never show an empty coat rack with a coat on it) and the camera window `from` → `to` (`[x, y, zoom]`) and a
`sound`; a set piece without one is framed by its picture.

## What makes it a film (`tadam plan` prints these as `film` notes: fix every one)

- 9–18 short shots, about a third without words; never four lines in a row without a breath.
- Never two lines in a row filmed the same way; at least four different line recipes in an episode.
- One or two hits, on the turn and on the punchline: the last line before `end` is usually the `pause_hit`.
- Show the things the story names: cut to their `insert`. Let them stand silent once (`silence`).
- Deadpan: nobody jokes, the camera does. The narrator is dry and brief.

## The camera's grammar (what the recipes keep)

A hero who speaks is filmed from the head to the knees (`knees`): the hands and a gesture are seen. `medium` (to the
thighs) only to come closer while a line grows; `close` (the face) only for a hit and the blurred head of an
over-the-shoulder. A wide gesture (arms spread) does not fit a vertical picture whole: give it `full`.
