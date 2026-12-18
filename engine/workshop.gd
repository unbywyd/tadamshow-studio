extends "res://stage.gd"
## THE WORKSHOP (docs: mechanics-tz.md, skill/reference/mechanics.md): look at the heroes and their mechanics, and
## make an action out of poses set by hand.
##
##   tadam workshop [hero]          (it writes the config and opens this scene: --config=<file.json>)
##
## «Локация» (docs/environment-tz.md О2): the heroes stand on the bare floor or in one of the world's sets, with its
## base, far layers, pieces, living background and light, as a shot on it has them.
## The stage on the left with its clock under the hero (pause, a frame, 0.25x / 0.5x / 1x, round and round, the
## trail of the hands and feet, breathing); the panel on the right: who is on the stage, and two modes:
##   ДЕЙСТВИЯ   every action of the library and of this world as tiles by group, with a search; how to play it
##              (side, elbow, strength, speed); a CLEAN switch by default (everything lets go and goes to rest
##              first: motion.gd play_clean), or laid over what plays; what plays now; the faults the hero check
##              found in this action, in words.
##   ИЗ ПОЗ     dots on the hero: the hands, the feet, the pelvis (down / aside), the neck (the lean), the head;
##              right click on a hand: palm / fist / back / edge / point; the wheel turns the wrist; Shift + right
##              click: where the elbow points. «Запомнить позу» (F) keeps it; every pose is a card with its way in
##              (time, ease, hold); «Показать движение» plays them; «Сохранить» writes an action of this world
##              (actions/<id>.json), or of the core library with --core.
## Design (the owner's taste): flat and matte, no borders, no shadows, no grey; one ink, deep blue for what is
## chosen, red only for the main button and for faults; every state of every control is set.
## The files are the only truth: an action file changed on disk (by Claude) is read again at once; what is chosen
## and the pose list are written to <world>/.tadam/workshop/state.json for Claude, and `tadam workshop pose --fix`
## asks through cmd.json.

const MotionScript := preload("res://motion.gd")
const LocEdit := preload("res://locedit.gd")
## A version an action keeps for the scenes that used it («Только для новых», docs/master-mode-tz.md 7): <id>__v<N>.
static var _VERSION := RegEx.create_from_string("__v[0-9]+$")
const GROUP_TITLES := {"pose": "Позы", "gesture": "Жесты", "body": "Тело", "move": "Перемещение", "feeling": "Чувства",
	"dance": "Танцы", "item": "С предметами", "fight": "Драка", "silly": "Дурачества", "music": "Музыка", "two": "Вдвоём"}
const LOOKS := ["auto", "palm", "back", "edge", "fist", "fist_knuckles", "fist_side", "fist_palm", "point", "thumb", "shake", "pinch", "ok", "peace", "fist_front", "offer", "edge_back", "relaxed", "palm_out", "shake_palm", "shake_alt", "hang", "level"]
const LOOK_NAMES := {"auto": "авто", "palm": "ладонь", "fist": "кулак", "back": "тыльная", "edge": "ребро", "point": "палец",
	"fist_knuckles": "кулак костяшками (боксёр)", "fist_side": "кулак сбоку", "fist_palm": "кулак ладонью", "thumb": "класс (палец вверх)", "shake": "для пожатия", "pinch": "щепоть", "ok": "окей", "peace": "пис (два пальца)", "fist_front": "кулак торцом (рука к зрителю)", "offer": "ладошка вперёд", "edge_back": "ребро с мизинца (вид сзади)", "relaxed": "кисть свободно", "palm_out": "ладошка протянута", "shake_palm": "для пожатия ладонью", "shake_alt": "для пожатия (свой рисунок)", "hang": "рука висит", "level": "рука в сторону"}
const ELBOWS := ["", "down", "up", "out", "in"]
const ELBOW_NAMES := {"down": "локоть вниз", "up": "локоть вверх", "out": "локоть наружу", "in": "локоть внутрь"}
const EASES := ["inout", "out", "in", "linear"]
const EASE_NAMES := ["Плавно", "Резкий старт", "Резкий конец", "Ровно"]
## The hero check's measures in words (engine/tools/action_check.gd LIMITS)
const FAULT_WORDS := {"wrong": "локоть или колено выгнулись не в ту сторону", "slide": "стоящая стопа скользит",
	"inside": "кисть уходит в корпус", "floor": "что-то проваливается под пол", "miss": "кисть не дошла до места",
	"path": "кисть идёт в обход, а не прямо", "accel": "рывок кисти", "out": "уходит из кадра",
	"face": "рука закрывает лицо", "back": "не вернулся в покой", "balance": "теряет равновесие",
	"grab": "промахнулся мимо предмета", "nograb": "не взял предмет, который должен был взять",
	"item_floor": "предмет уходит под пол", "cross": "локоть неудачно переходит на другую сторону",
	"skirt": "юбка проходит сквозь ноги", "torn": "юбка рвётся", "jerk": "дёргается"}
const DOT_NAMES := {"hand_l": "левая кисть", "hand_r": "правая кисть", "foot_l": "левая стопа", "foot_r": "правая стопа",
	"body": "таз: вниз — присесть, вверх — в воздух, вбок — сдвинуться", "neck": "середина плеч: наклон корпуса", "head": "макушка: вбок — наклон, вниз — втянуть голову",
	"shoulder_l": "левое плечо: вверх — поднять", "shoulder_r": "правое плечо: вверх — поднять",
	"elbow_l": "левый локоть: тяните — согнуть в любую сторону", "elbow_r": "правый локоть: тяните — согнуть в любую сторону",
	"turn_l": "левая кисть: тяните — повернуть в запястье", "turn_r": "правая кисть: тяните — повернуть в запястье",
	"knee_l": "левое колено: тяните — нога в бедре, сгиб тот же", "knee_r": "правое колено: тяните — нога в бедре, сгиб тот же"}
const PANEL_W := 760.0
const DOT := 6.5               # (the owner, 05.12: 10 was too big, the dots hid the hands; picking keeps REACH)
const REACH := 40.0
const TRAIL := 120                  # steps of the trail
const HAND_PACE := 1.6              # arm lengths a second: the time a pose's way in gets by default

## the palette (one system: see the header)
const C_PAPER := Color("f2efe9")    # the panel
const C_CARD := Color("fbfaf7")     # a card on it
const C_CONTROL := Color("e4ded3")  # a button at rest
const C_HOVER := Color("d8d0c2")
const C_INK := Color("1e2330")
const C_SOFT := Color("596070")     # notes
const C_CHOSEN := Color("22506a")   # chosen (deep blue), white text
const C_CHOSEN_HOVER := Color("1b4257")
const C_MAIN := Color("b3362c")     # the main button, faults
const C_MAIN_HOVER := Color("9c2e25")
const C_FAULT_BG := Color("f5e1dc")
const C_DOT_LIMB := Color("22506a")
const C_DOT_BODY := Color("b3362c")

## kept across a reload of the scene (changing the hero or the row)
static var cfg: Dictionary = {}
static var row := "one"             # "one" | "all" | "proof" | "pair"
static var hero_id := ""            # (in a pair: the one on the left, who leads)
static var partner_id := ""         # a pair: the one on the right
static var some: Array = []         # row "all": the heroes ticked on the page (none: every hero of the world)
static var held: Dictionary = {}    # THINGS given on the page (the owner, 05.12): hero -> slot ("right" / "left" /
                                    # "both" / "wear") -> a thing ("lib:mug": engine/items; "world:props/x.png": a prop)
static var pair_x: Array = [0.37, 0.63]   # a pair: where each stands, a share of the stage's width (dragged by
                                    # the handle under its feet, or the «Расстояние» slider)
static var _cfg_read := false         # the window's config was read (a stage made again keeps it)
static var _queued: Array = []        # commands still to run once the stage made again by one of them is up
static var no_panel := false         # the window is the stage alone (a page draws the controls: cfg "panel": false / --no-panel)
static var pair_depth: Array = [0.0, 0.0]   # a pair: how far back each stands (a share of the ground's depth)
static var pair_front := 0          # a pair: who is drawn in front where they overlap (0 the left one, 1 the right one)
static var pair_edit := 0           # a pair: whose pose the dots change (0 the left one, 1 the right one)
static var pair_pose: Array = [{}, {}]   # a pair: the pose of each (pose_now is the edited one's)
static var tab := 0                 # 0 actions, 1 poses, 2 the location
static var location := ""           # the LOCATION the heroes stand in (a set of the world: cfg.locations), "" = the bare floor
## the master's «Кисть»: the hand being made, by arm ({arm: pose}), and the camera on it (0 = as it was)
static var hand_custom: Dictionary = {}     # hero -> arm -> a 3D hand's pose (static: kept when the stage is made again)
static var hand_arm := "arm_r"
static var hand_hero := ""                   # whose hand the camera is on ("" the main hero)
static var hand_cam := 0.0
static var hand_layer: Dictionary = {}       # hero -> arm -> "over" / "under" (none: as the action says)
var _hand_done := false
static var loc_view := {"x": 0.5, "y": 0.55, "zoom": 1.0}   # «Локация» mode: where the camera looks (shares, times the widest)
static var loc_sel := ""            # «Локация» mode: the chosen piece
static var loc_solo := false        # «Локация» mode: the chosen piece is of a group and is taken ALONE (not with its mates)
static var loc_more: Array = []     # «Локация» mode: more pieces chosen with it (Shift): moved, sized, grouped together
static var loc_scale := {}          # «Локация» mode: location id -> its size against the heroes (set.json "scale"), as set here
static var loc_edits := {}          # «Локация» mode: location id -> {piece id -> its set.json piece, moved}, until saved
static var loc_extra := {}          # «Локация» mode: location id -> [piece id] put in here (their pieces are in loc_edits), in order
static var loc_gone := {}           # «Локация» mode: location id -> [piece id] of the set's own taken away
var _locedit = null                   # the «Локация» mode (engine/locedit.gd)
var _wide := false                    # the location is wider than the stage (a ring): the camera is on in every mode
var _loc_box: Control = null           # the locations' chooser, when it is open
static var poses: Array = []        # [{pose, time, ease, hold}]
var _step_seen := -1                # the step of the run the page was last told of
static var pose_loops: Array = []   # sets of the poses played several times over: [{ from, to, times }], from 0
static var pose_now: Dictionary = {}
static var chosen := ""             # the action chosen last
static var _cmd_seen := 0
static var still := false           # the idle life (breath, sway) off: a pose stands exactly still
static var _sized := false
static var proof_pick: Array = ["proof:plain", "proof:tall", "proof:heavy", "proof:skirt_floor"]   # at most PROOF_MAX side by side
const PROOF_MAX := 4

# (static: a hero switched, a pair made, a place changed make the stage again; how the action plays, and the pause at
# its moment, stay: the owner, 05.12 «всё сбрасывается»)
static var _side := "left"     # (by default the hero's own RIGHT hand: on the screen the left one - the owner, 13.12: «че у нас левша герой»)
static var _elbow_say := ""
static var _seat_pick := ""     # what «сесть» sits on: a thing of the place (its id); "": the workshop's own crate
static var _energy := 1.0
static var _speed := 1.0
var speed := 1.0                    # the clock: 0.25 / 0.5 / 1
static var paused := false
static var _stopped := false         # «Стоп» pressed: a stage made again does not start the chosen action
static var _walk_way := 1.0         # the way the last walk tried here went (the next one goes back)
static var _play_steps := 0         # physics steps since the chosen action started (to come back to its moment)
var _resume_at := -1                # a stage made again on a pause: run the action fast up to that step, then hold
var _steps_wanted := 0
var _walk_home: Dictionary = {}     # hero id -> the place its walks tried here go to and fro about (x in its frame)
# «ПРАВИТЬ КАДР» (the owner, 05.12, stage 2): on a pause the action is held where it is (its runs frozen), the arms and
# the head go into a pose the dots change, «Зафиксировать» writes what was changed into the step (phase) the pause is
# in, and the action plays again up to that moment. {id, step, heroes: {hero: {run, phase, side, cap}}}
var _frame: Dictionary = {}
var _seek: Dictionary = {}           # «к шагу N»: the action played fast up to the end of its phase N, then held
static var drafts: Dictionary = {}       # action id -> the action as edited here (played; not saved yet)
static var _draft_orig: Dictionary = {}  # action id -> as it was before the first edit
static var _draft_n: Dictionary = {}     # action id -> edits made
static var _draft_saved: Dictionary = {} # action id -> the edits counted when it was saved last
static var _draft_copy: Dictionary = {}  # a copy made here («Копия»), not saved yet -> the action it was copied from
static var _draft_steps: Dictionary = {} # action id -> the steps (from 0) its edits changed
var _zoom_settle := 0                     # (steps the camera still takes on a paused stage after the zoom changed)
static var view_zoom := 1.0              # the master's own look at the stage: further (< 1) or closer (> 1); not the film's
var _acc := 0.0
var _over_mode := false             # laid over what plays, instead of a clean switch
var _loop := false
var _trails := false
var _pending: Dictionary = {}       # a line waiting for the clean switch to reach rest
var _due_lines: Array = []
var _idle := 0
var _trail: Dictionary = {}         # handle -> [points]
var _drag := ""
var _drag_off := Vector2.ZERO
var _drag_pivot := Vector2.ZERO      # the body's place when a dot was pressed: the lean is counted round it all the drag long
var _hover := ""
var _sel := -1                      # the pose card being edited
var _stamp := ""
var _poll := 0.0
var _quit_after_shots := false
var _cam_sig := Vector3.ZERO              # «Локация»: where the camera was when the state was written
var _shots: Array = []                # [file, the frame to take it at]: shots asked for, waiting for the stage to play
var _reloading := false               # this stage is being made again (_reload): commands wait for the new one
var _dirty_state := true

var _status: Label
var _faults: PanelContainer
var _faults_text: Label
var _playing_box: HFlowContainer
var _tiles: VBoxContainer
var _tile_of: Dictionary = {}       # action id -> its button
var _search: LineEdit
var _how_card: Control
var _layer_segs := {}                # «Кто перед кем»: row key -> [its buttons, their values]
var _layers_title: Label
var _poses_scroll: ScrollContainer  # the «Из поз» page, scrolled as a whole
var _look_rows: Dictionary = {}        # "arm_r" -> the list of hand drawings to pick from
var _look_btns: Dictionary = {}        # "arm_r" -> the picker's middle button (the look's picture and name)
var _look_last := "arm_r"              # the picker the arrow keys turn (the last one used or under the mouse)
static var _look_icons: Dictionary = {} # look -> a picture of the 3D hand in it (made once, when the window opens)
const HAND3D_GD := preload("res://hand3d.gd")
var _panel_bg: Control
var _panel_want := Vector2.ZERO
var _below: ColorRect               # under the stage when the window is taller than it
var _elbow_seg: HBoxContainer
var _tiles_scroll: ScrollContainer
var _how_hint: Label
static var _dots_on := true           # the dots on the hero in the poses mode (off: to look at the pose clean)
static var _help_on := false           # the «?» in the header: the long explanations shown (hidden by default: room)
var _helps: Array = []
var _how_title: Label                # «Как сыграть «…»»: what the card's buttons change
var _how_note: Label
var _side_row: Control
var _elbow_row: Control
var _modes: Array = []              # the two mode buttons
var _pages: Array = []              # the two pages
var _pose_cards: VBoxContainer
var _save_id: LineEdit
var _save_title: LineEdit
var _pause_btn: Button
var _dots: Node2D
var _head_font: Font


class Dots extends Node2D:
	var ws: Node
	func _draw() -> void:
		ws._draw_dots(self)


func _ready() -> void:
	if not _cfg_read:                            # (once a window: its config from --config, or handed by web_boot)
		_cfg_read = true
		if cfg.is_empty():
			var path := ""
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--config="):
					path = a.trim_prefix("--config=")
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if path != "" else null
			cfg = parsed if parsed is Dictionary else {}
		hero_id = str(cfg.get("hero", ""))
		location = str(cfg.get("location", ""))
		no_panel = not bool(cfg.get("panel", true)) or "--no-panel" in OS.get_cmdline_user_args() or OS.has_feature("web")
		var ev_dir: String = str(cfg.get("state_dir", ""))
		if ev_dir != "" and FileAccess.file_exists(ev_dir.path_join("events.jsonl")):
			DirAccess.remove_absolute(ev_dir.path_join("events.jsonl"))     # (the events of this window only)
		if cfg.get("actions_dir", "") != "":
			world_actions_dir = str(cfg["actions_dir"])
			_actions.clear()
		if OS.has_feature("web") and str(cfg.get("live", "")) != "":   # (the master's live actions: _live_tick)
			live_actions_dir = LIVE_DIR
			live_is_world = not bool(cfg.get("core", false))
			DirAccess.make_dir_recursive_absolute(LIVE_DIR)
			_actions.clear()
		_load_poses()
	var heroes := _row_heroes()
	var acts: Array = []
	# each hero as big as it is (its "height", and as wide as it is drawn): a short fat one stays short and fat beside
	# a tall thin one. The whole row is made smaller together when it does not fit: never each to one height.
	var tall := 0.0
	var span := 0.0                              # the row's width at full size, share of the stage width
	var wides: Array = []
	for h: Dictionary in heroes:
		var hh := float(h.get("height", 0.36))
		var wd: float = hh * SIZE.y * _stand_width(str(h["dir"])) / SIZE.x
		wides.append(wd)
		tall = maxf(tall, hh)
		span += wd
	var gap_k := 0.35                            # between two heroes: this much of the narrower one's width
	var gaps := 0.0
	for i in range(1, wides.size()):
		gaps += gap_k * minf(float(wides[i - 1]), float(wides[i]))
	var k := minf(minf(1.0, 0.62 / maxf(tall, 0.01)), 0.92 / maxf(span + gaps, 0.01))
	var x0 := 0.5 - (span + gaps) * k * 0.5
	for i in heroes.size():
		var h: Dictionary = heroes[i]
		if i > 0:
			x0 += gap_k * minf(float(wides[i - 1]), float(wides[i])) * k
		var x: float = x0 + float(wides[i]) * k * 0.5
		x0 += float(wides[i]) * k
		if row == "pair":                        # (a pair: side by side, as far apart as the slider says)
			x = float(pair_x[i])
		acts.append({"id": h["id"], "puppet": h["dir"], "x": x, "height": float(h.get("height", 0.36)) * k})
		if row == "pair" and float(pair_depth[i]) > 0.0:
			acts[-1]["depth"] = float(pair_depth[i])
	preset = {"floor": 0.84, "seconds": 99999, "actors": acts, "items": [], "script": []}
	# in a location (docs/environment-tz.md О2): its base, far layers, pieces, living background and light, as a shot
	# on it has them; the heroes stand on its floor
	var loc := _location_def(location)
	_wide = false
	if loc.is_empty():
		location = ""
	else:
		var part: Dictionary = loc.get("scene", {})
		if loc_scale.has(location):
			part = part.duplicate()
			part["scale"] = loc_scale[location]
		# a WIDE location (a ring, a long street): its world is as wide as its picture. The heroes stand where the
		# camera of the «Локация» mode looks, as close together as on the bare floor (their x was laid out for 720)
		if str(part.get("world", "")) == "picture" and part.has("background"):
			var psz := _picture_size(_scene_file(str(part["background"])))
			if psz.x > 0.0:
				var sc: float = clampf(float(part.get("scale", 1.0)), 0.3, 4.0)
				var ww: float = SIZE.y * sc * psz.x / psz.y
				if ww > SIZE.x * 1.05:
					_wide = true
					# (spread over what the camera sees: a place sized `sc` shows sc of the stage's width)
					for a: Dictionary in acts:
						a["x"] = float(loc_view["x"]) + (float(a["x"]) - 0.5) * SIZE.x * minf(sc, 1.0) / ww
		for key: String in part:
			preset[key] = part[key]
		# (the pieces moved in the «Локация» mode and not saved yet stay where they were put)
		if not (loc_edits.get(location, {}) as Dictionary).is_empty() or not (loc_gone.get(location, []) as Array).is_empty():
			preset["pieces"] = pieces_now(location, part.get("pieces", []))
	# the window's base is the stage AND the panel: a narrower window shrinks both, a wider one widens the panel
	get_tree().root.content_scale_size = Vector2i(int(SIZE.x + (0.0 if no_panel else PANEL_W)), int(SIZE.y))
	# (the «Локация» mode looks through the camera; so does every mode in a wide location: the heroes kept in view)
	camera_on = (tab == 2 and location != "") or _wide or hand_cam > 0.0 or not is_equal_approx(view_zoom, 1.0)
	super._ready()
	set_physics_process(true)
	_pair_order()
	_emit("ready", {"row": row, "location": location, "tab": ["mechanics", "poses", "location"][tab]})
	# (the page's canvas made wider or narrower: the «Локация» mode sees the place that wide, the page is told)
	if not get_viewport().size_changed.is_connected(_resized):
		get_viewport().size_changed.connect(_resized)
	_publish_catalog()
	if not _queued.is_empty():                  # (the rest of a batch whose command made the stage again)
		# (after the new stage has stood a moment: drawn, its poses taken, before a shot or a measure of it)
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			var rest := _queued.duplicate()
			_queued.clear()
			run_all(rest))
	var where := "%s|%s|%s|%s" % [str(cfg.get("world", "")), hero_id, row, partner_id if row == "pair" else ""]
	if where != _logged_where:
		_log("open" if _logged_where == "" else "hero", "рубрика «%s» · %s" % [str(cfg.get("world_title", "")),
			"все герои" if row == "all" else ("пробные тела" if row == "proof" else (_pair_words() if row == "pair" else "герой «%s»" % str(_hero_def(hero_id).get("title", hero_id))))])
		_logged_where = where
	_fit_window()
	_dots = Dots.new()
	_dots.ws = self
	_dots.z_index = 4000
	add_child(_dots)
	_head_font = _load_head_font()
	_build_panel()
	_build_clock()
	_make_look_icons()
	if pose_now.is_empty():
		pose_now = rest_pose()
	if row == "pair":
		if (pair_pose[0] as Dictionary).is_empty() and (pair_pose[1] as Dictionary).is_empty():
			pair_pose[pair_edit] = pose_now      # (into a pair from one hero: its pose stays with it)
		pose_now = _pose_for(pair_edit)
		_show_front()
	var replay := chosen                  # (_show_mode puts everyone at rest, and that forgets the chosen action)
	_show_mode(tab)
	_put_held()
	if _stopped and replay != "" and actions().has(replay):
		chosen = replay                       # (stopped: still the chosen one, ▶ plays it; the stage stays still)
		_mark_tile(replay)
		_update_how()
	if tab == 0 and replay != "" and actions().has(replay) and not _stopped:
		# the action again on the new stage, and when it was paused: paused at the same moment of it
		var back := _play_steps
		(func() -> void:
			_play(replay)
			if paused:
				_resume_at = back).call_deferred()
	_stamp = _actions_stamp()
	_set_life()
	_write_state()


## The window takes most of the screen's height (the stage 720 and the panel side by side, 1280 high).
func _fit_window() -> void:
	if _sized or DisplayServer.get_name() == "headless" or OS.has_environment("WORKSHOP_SEQ"):
		return
	_sized = true
	var usable := DisplayServer.screen_get_usable_rect()
	var h := mini(int(usable.size.y * 0.94), 1280)
	var w := int(h * (SIZE.x + (0.0 if no_panel else PANEL_W)) / SIZE.y)
	DisplayServer.window_set_size(Vector2i(w, h))
	DisplayServer.window_set_position(usable.position + (usable.size - Vector2i(w, h)) / 2)


static func _load_head_font() -> Font:
	var f := ProjectSettings.globalize_path("res://").path_join("../src/tadam/data/fonts/PT_Serif-Web-Bold.ttf").simplify_path()
	if FileAccess.file_exists(f):
		var ff := FontFile.new()
		if ff.load_dynamic_font(f) == OK:
			return ff
	return null


func _set_life() -> void:
	for a: Actor in actors.values():
		if a.motion != null:
			a.motion.life = 0.0 if still else 1.0


# ----------------------------------------------------------------------------- the heroes

func _row_heroes() -> Array:
	var world: Array = cfg.get("heroes", [])
	var proof: Array = cfg.get("proof", [])
	if row == "all" and not world.is_empty():
		var ticked := world.filter(func(h: Dictionary) -> bool: return some.has(h["id"]))
		return ticked if ticked.size() >= 2 else world
	if row == "proof" and not proof.is_empty():
		var some := proof.filter(func(h: Dictionary) -> bool: return proof_pick.has(h["id"]))
		return some if not some.is_empty() else proof.slice(0, PROOF_MAX)
	if row == "pair":
		var pool: Array = _pair_pool()
		if pool.size() >= 2:
			var ids: Array = pool.map(func(h: Dictionary) -> String: return h["id"])
			if not ids.has(hero_id):
				hero_id = ids[0]
			if not ids.has(partner_id) or partner_id == hero_id:
				partner_id = ids[1] if ids[0] == hero_id else ids[0]
			return [pool[ids.find(hero_id)], pool[ids.find(partner_id)]]
		row = "one"
	for h: Dictionary in world + proof:
		if h["id"] == hero_id:
			return [h]
	if not world.is_empty():
		hero_id = world[0]["id"]
		return [world[0]]
	if not proof.is_empty():
		hero_id = proof[0]["id"]
		return [proof[0]]
	return []


## How wide a hero stands, in its own heights: from shoulder to shoulder and both arms hanging at the sides (never
## narrower than its head). The sheet lays the parts apart, so their joints say it, not where they lie.
static func _stand_width(dir: String) -> float:
	var rig: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("rig.json")))
	if not (rig is Dictionary) or float(rig.get("body_height", 0.0)) <= 0.0:
		return 0.6
	var parts: Dictionary = rig.get("parts", {})
	var w := 0.0
	if parts.has("upper_arm_l") and parts.has("upper_arm_r"):
		var l: Dictionary = parts["upper_arm_l"]
		var r: Dictionary = parts["upper_arm_r"]
		w = absf(float(r["joint"]["parent_at"][0]) - float(l["joint"]["parent_at"][0])) + float(l["box"][2]) + float(r["box"][2])
	if parts.has("head"):
		w = maxf(w, float(parts["head"]["box"][2]))
	return w / float(rig["body_height"]) if w > 0.0 else 0.6


## Who can stand in a pair: the rubric's heroes (and the proof bodies, when the rubric has fewer than two).
func _pair_pool() -> Array:
	var world: Array = cfg.get("heroes", [])
	return world if world.size() >= 2 else world + cfg.get("proof", [])


## The hero whose pose the dots change: in a pair the one picked («Правлю позу»), else the main one.
func _edited() -> Actor:
	if row == "pair":
		var id: String = hero_id if pair_edit == 0 else partner_id
		if actors.has(id):
			return actors[id]
	return _main()


## A pair: this far apart, about the middle between them.
func _set_pair_dx(d: float) -> void:
	var mid: float = (float(pair_x[0]) + float(pair_x[1])) * 0.5
	mid = clampf(mid, 0.05 + d * 0.5, 0.95 - d * 0.5)
	pair_x = [snappedf(mid - d * 0.5, 0.005), snappedf(mid + d * 0.5, 0.005)]


## THE ⇆ UNDER A HERO'S FEET (a pair): dragged along the floor, the hero stands there (the scene is laid out
## again on release; the two never swap sides: the left one leads).
var _stand_drag := -1
var _stand_at := 0.0


func _stand_point(k: int) -> Vector2:
	var a := _pair_actor(k)
	if a == null:
		return Vector2(-INF, -INF)
	return Vector2(a.motion._rest_body.x, floor_y + 22.0)


func _stand_to(k: int, x: float) -> void:
	# the two heroes are the ruler: where they stand now and their shares give the share of x (a wide location lays
	# the shares over its camera's frame, not over the stage or the world)
	var p0 := _stand_point(0)
	var p1 := _stand_point(1)
	var per: float = (float(pair_x[1]) - float(pair_x[0])) / maxf(p1.x - p0.x, 1.0)
	var share: float = float(pair_x[k]) + (x - (p0.x if k == 0 else p1.x)) * per
	var other: float = float(pair_x[1 - k])
	share = clampf(share, 0.05, other - 0.04) if k == 0 else clampf(share, other + 0.04, 0.95)
	pair_x[k] = snappedf(share, 0.005)
	_pair_store()
	_log("hero", "пара: %s встал на %.2f (расстояние %.2f)" % ["левый" if k == 0 else "правый", share, float(pair_x[1]) - float(pair_x[0])])
	_reload()


## The ⇆ handles take the mouse first (in both modes): true when they did.
func _stand_mouse(event: InputEvent, m: Vector2) -> bool:
	if row != "pair":
		return false
	if event is InputEventMouseMotion and _stand_drag >= 0:
		_stand_at = m.x
		return true
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		if (event as InputEventMouseButton).pressed:
			for k in 2:
				if _stand_point(k).distance_to(m) < REACH:
					_stand_drag = k
					_stand_at = m.x
					return true
		elif _stand_drag >= 0:
			var k2 := _stand_drag
			_stand_drag = -1
			_stand_to(k2, _stand_at)
			return true
	return false


func _draw_stands(canvas: Node2D) -> void:
	if row != "pair":
		return
	for k in 2:
		var at := _stand_point(k)
		if not is_finite(at.x):
			continue
		if _stand_drag == k:                     # (where it will stand: a line from the floor up)
			canvas.draw_line(Vector2(_stand_at, floor_y - 40.0), Vector2(_stand_at, floor_y + 22.0), C_CHOSEN, 3.0, true)
			at.x = _stand_at
		canvas.draw_rect(Rect2(at - Vector2(30, 15), Vector2(60, 30)), C_CHOSEN if _stand_drag == k else C_INK, true)
		# ⇆ drawn, not written: a browser's font may have no such sign
		for dir: float in [-1.0, 1.0]:
			var tip := at + Vector2(dir * 18.0, 0.0)
			canvas.draw_line(at - Vector2(dir * 2.0, 0.0), tip, Color.WHITE, 2.5, true)
			canvas.draw_colored_polygon(PackedVector2Array([tip + Vector2(dir * 5.0, 0.0), tip + Vector2(-dir * 4.0, -6.0), tip + Vector2(-dir * 4.0, 6.0)]), Color.WHITE)


## A pair: the left (0) or the right (1) hero.
func _pair_actor(k: int) -> Actor:
	return actors.get(hero_id if k == 0 else partner_id, null)


## A pair: that one's pose (at rest, if it has none yet).
func _pose_for(k: int) -> Dictionary:
	if (pair_pose[k] as Dictionary).is_empty():
		pair_pose[k] = rest_pose(_pair_actor(k))
	return pair_pose[k]


## A pair: what the dots changed goes back to the edited hero's pose.
func _pair_store() -> void:
	if row == "pair":
		pair_pose[pair_edit] = pose_now


## A pair: the other hero's pose is the one the dots change now.
func _pick_edit(k: int) -> void:
	if row != "pair" or k == pair_edit:
		return
	_pair_store()
	pair_edit = k
	pose_now = _pose_for(k)
	_drag = ""
	_hover = ""
	_show_front()
	_show_edit()
	_dirty_state = true
	_say("Правите позу: %s. Точки — на нём." % str(_hero_def(hero_id if k == 0 else partner_id).get("title", "")))


var _edit_seg: HBoxContainer


func _show_edit() -> void:
	if _edit_seg == null:
		return
	for b: Button in _edit_seg.get_children():
		b.set_pressed_no_signal(b.get_index() == pair_edit)


## The hero the dots and the faults are about: the chosen one, or the first of the row.
func _main() -> Actor:
	if actors.has(hero_id):
		return actors[hero_id]
	return actors.values()[0] if not actors.is_empty() else null


## How complete the hero is: a bar with the percent, and a list of what it has and what it lacks.
func _ready_box(ready: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = "Готовность"
	l.custom_minimum_size = Vector2(120, 0)
	line.add_child(l)
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 100
	bar.value = float(ready.get("percent", 0))
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", _box(C_CONTROL, 7, 0, 0))
	bar.add_theme_stylebox_override("fill", _box(C_CHOSEN, 7, 0, 0))
	line.add_child(bar)
	var pc := Label.new()
	pc.text = "%d%%" % int(bar.value)
	pc.custom_minimum_size = Vector2(56, 0)
	pc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(pc)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 2)
	list.visible = false
	var more := _toggle("Что есть и чего нет", false, func(on: bool) -> void: list.visible = on)
	more.theme_type_variation = "Tile"
	line.add_child(more)
	box.add_child(line)
	for it: Dictionary in ready.get("items", []):
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 10)
		var mark := Label.new()
		mark.text = "✓" if it["ok"] else "✕"
		mark.custom_minimum_size = Vector2(24, 0)
		mark.add_theme_color_override("font_color", C_CHOSEN if it["ok"] else C_MAIN)
		r.add_child(mark)
		var t := Label.new()
		t.text = "%s — %s" % [it["title"], it["say"]]
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.add_theme_font_size_override("font_size", 17)
		r.add_child(t)
		list.add_child(r)
	box.add_child(list)
	return box


## Why an action will not play right in this window for this hero ("" when it will): it needs a partner, a thing
## to hold (the workshop puts no things on the stage yet), or the hero's own check found it faulty.
func _why_not(id: String) -> String:
	var a: Dictionary = actions().get(id, {})
	if (a.get("group", "") == "two" or a.has("pair") or a.get("partner_only", false)) and (cfg.get("heroes", []) as Array).size() < 2:
		return "Для двоих: в рубрике один герой, играть не с кем."
	if (id in ["give", "receive"]) and (cfg.get("heroes", []) as Array).size() < 2:
		return "Из рук в руки: в рубрике один герой, передавать некому."
	if (_hero_def(hero_id).get("ready", {}).get("bad", []) as Array).has(id):
		return "У этого героя с браком: проверка нашла ошибки (нажмите — покажу какие)."
	return ""


func _hero_count() -> int:
	if row == "one":
		return 1
	return (cfg.get("proof", []) if row == "proof" else cfg.get("heroes", [])).size()


## The views a hero has drawn: front always; side (left and right) and back when puppet/side, puppet/back exist.
static func _views_of(h: Dictionary) -> Array:
	var d: String = str(h.get("dir", ""))
	var out: Array = ["front"]
	if d != "" and FileAccess.file_exists(d.path_join("side/rig.json")):
		out.append_array(["left", "right"])
	if d != "" and FileAccess.file_exists(d.path_join("back/rig.json")):
		out.append("back")
	return out


## A pair in words: «пара: «А» слева, «Б» справа».
func _pair_words() -> String:
	return "пара: «%s» слева, «%s» справа" % [str(_hero_def(hero_id).get("title", hero_id)), str(_hero_def(partner_id).get("title", partner_id))]


func _hero_def(id: String) -> Dictionary:
	for h: Dictionary in cfg.get("heroes", []) + cfg.get("proof", []):
		if h["id"] == id:
			return h
	return {}


# ----------------------------------------------------------------------------- the clock

func _physics_process(delta: float) -> void:
	if _resume_at >= 0:                   # (fast, as it played: its lines issued as they come due)
		_catch_up(delta, 240)
		return
	if paused and _frame.is_empty():
		while _steps_wanted > 0:
			_steps_wanted -= 1
			_one_step(delta)
		if camera != null and camera.on and (hand_cam > 0.0 or not is_equal_approx(view_zoom, 1.0) or _zoom_settle > 0):
			_zoom_settle = maxi(_zoom_settle - 1, 0)
			_camera_step()                     # («Кисть», the master's zoom: the camera goes there on a paused stage too)
			_place_layers()
		return
	_acc += speed
	while _acc >= 1.0:
		_acc -= 1.0
		_one_step(delta)


## The action run fast up to the moment asked for (`_resume_at`, or the step in `_seek`): `most` steps of it now.
func _catch_up(delta: float, most: int) -> void:
	var n := 0
	while _resume_at >= 0 and n < most:
		_issue_due()
		_one_step(delta)
		n += 1
		if _play_steps >= _resume_at or (not _seek.is_empty() and _seek_reached()):
			_resume_at = -1
			_seek = {}
			_dirty_state = true


func _one_step(delta: float) -> void:
	_play_steps += 1
	if still:
		_set_life()                      # (a turn makes the hero's motion anew)
	super._physics_process(delta)
	if not _pending.is_empty():
		var calm := true
		for a: Actor in actors.values():
			calm = calm and not a.motion.busy() and a.motion._gait.is_empty()
		if calm:
			var line: Dictionary = _pending
			_pending = {}
			_command(line)
	var a := _main()
	if a != null and _trails:
		for h: String in ["hand_l", "hand_r", "foot_l", "foot_r"]:
			var tr: Array = _trail.get_or_add(h, [])
			tr.append(a.puppet.handle_position(h))
			if tr.size() > TRAIL:
				tr.pop_front()
	if _loop and tab == 0 and chosen != "" and _pending.is_empty():
		var busy := false
		for b: Actor in actors.values():
			busy = busy or b.motion.busy()
		_idle = 0 if busy else _idle + 1
		if _idle == 40:
			_play(chosen)


func _process(delta: float) -> void:
	super._process(delta)
	_live_tick(delta)
	_rec_tick()
	# (a control never shrinks by itself: once its content was laid out narrow it stayed too tall, cut at the
	# bottom; it is held at the window's size, the action list scrolls inside)
	if _panel_bg != null and _panel_bg.size != _panel_want:
		_panel_bg.size = _panel_want
	if _dots != null:
		_dots.transform = camera.transform() if camera != null and camera.on else Transform2D.IDENTITY
		_dots.queue_redraw()
	if (_wide or not is_equal_approx(view_zoom, 1.0)) and tab != 2:
		_cam_line = {"camera": "wide"}             # (the heroes in view)
		if not is_equal_approx(view_zoom, 1.0) and not actors.is_empty():
			# the master's zoom: about the heroes (closer: their middle; further: the whole place, bars above and below)
			var mx := 0.0
			var my := 0.0
			for va: Actor in actors.values():
				var bp: Vector2 = va.puppet.body_position()
				mx += bp.x / actors.size()
				my += bp.y / actors.size()
			_cam_line = {"camera": "wide", "x": mx / world.x, "y": (my - 0.04 * world.y) / world.y if view_zoom > 1.0 else 0.5, "zoom": view_zoom}
	if camera != null:
		camera.loose = minf(view_zoom, 1.0) if tab != 2 else 1.0
	if not _hand_done and not (hand_custom.is_empty() and hand_layer.is_empty()) and not actors.is_empty():
		_hand_done = true
		_hand_apply()
	var cam_on: Actor = actors.get(hand_hero, _main()) if hand_hero != "" else _main()
	if hand_cam > 0.0 and tab != 2 and cam_on != null:
		var hp: Object = cam_on.puppet.parts.get("hand_r" if hand_arm == "arm_r" else "hand_l")
		if hp != null:
			var at: Vector2 = hp.node.global_position
			_cam_line = {"camera": "wide", "x": at.x / world.x, "y": at.y / world.y, "zoom": hand_cam}
	if tab == 2 and _locedit != null:
		_locedit.step(delta)
		if camera != null and camera.on:
			var sig := Vector3(camera.center.x, camera.center.y, camera.zoom)
			if sig.distance_to(_cam_sig) > 0.5:
				_cam_sig = sig
				_dirty_state = true
	if not _shots.is_empty() and Engine.get_process_frames() >= int(_shots[0][1]):
		get_viewport().get_texture().get_image().save_png(str(_shots[0][0]))
		_shots.pop_front()
		_dirty_state = true
	if _quit_after_shots and _shots.is_empty():
		get_tree().quit()
	if OS.has_feature("web"):                    # the page's commands (docs/master-mode-tz.md 4)
		var got: Variant = JSON.parse_string(str(JavaScriptBridge.eval("JSON.stringify((window.tadamCmds || []).splice(0))", true)))
		if got is Array and not (got as Array).is_empty():
			run_all(got)
			_dirty_state = true
			if _resume_at >= 0 and not _reloading:   # (no frame drawn half way: see _catch_up)
				_catch_up(1.0 / float(Engine.physics_ticks_per_second), 1500)
	_poll += delta
	if _poll >= 0.4:
		_poll = 0.0
		_watch_files()
		_refresh_playing()
		var run_now: Variant = _run_of(_main()) if tab == 0 else null   # (the step it is in: the strip shows it)
		var step_now: int = run_now.step() if run_now != null else -1
		if step_now != _step_seen:
			_step_seen = step_now
			_dirty_state = true
		if _dirty_state:
			_write_state()
	_scripted()


func _set_paused(on: bool) -> void:
	paused = on
	if _pause_btn != null:
		_pause_btn.text = "▶  Пуск" if paused else "❚❚  Пауза"


# ----------------------------------------------------------------------------- the look

static func _box(colour: Color, radius := 10, h := 14, v := 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = colour
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = h
	sb.content_margin_right = h
	sb.content_margin_top = v
	sb.content_margin_bottom = v
	return sb


## One theme for every control: every state set (a chosen tile under the mouse stays readable).
func _theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 21
	var clear := _box(Color(0, 0, 0, 0))
	# a plain button / a tile / a segment: stone at rest, deep blue when chosen (toggle), white text on blue
	for kind: String in ["Button", "OptionButton"]:
		t.set_stylebox("normal", kind, _box(C_CONTROL))
		t.set_stylebox("hover", kind, _box(C_HOVER))
		t.set_stylebox("pressed", kind, _box(C_CHOSEN))
		t.set_stylebox("hover_pressed", kind, _box(C_CHOSEN_HOVER))
		t.set_stylebox("disabled", kind, _box(C_CONTROL))
		t.set_stylebox("focus", kind, clear)
		t.set_color("font_color", kind, C_INK)
		t.set_color("font_hover_color", kind, C_INK)
		t.set_color("font_focus_color", kind, C_INK)
		t.set_color("font_pressed_color", kind, Color.WHITE)
		t.set_color("font_hover_pressed_color", kind, Color.WHITE)
		t.set_color("font_disabled_color", kind, C_SOFT)
	# the main button: red, white text
	t.set_type_variation("Main", "Button")
	t.set_stylebox("normal", "Main", _box(C_MAIN, 10, 18, 10))
	t.set_stylebox("hover", "Main", _box(C_MAIN_HOVER, 10, 18, 10))
	t.set_stylebox("pressed", "Main", _box(C_MAIN_HOVER, 10, 18, 10))
	t.set_stylebox("hover_pressed", "Main", _box(C_MAIN_HOVER, 10, 18, 10))
	for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, "Main", Color.WHITE)
	# a tile of an action: smaller, a little round
	t.set_type_variation("Tile", "Button")
	t.set_stylebox("normal", "Tile", _box(C_CONTROL, 8, 12, 7))
	t.set_stylebox("hover", "Tile", _box(C_HOVER, 8, 12, 7))
	t.set_stylebox("pressed", "Tile", _box(C_CHOSEN, 8, 12, 7))
	t.set_stylebox("hover_pressed", "Tile", _box(C_CHOSEN_HOVER, 8, 12, 7))
	t.set_font_size("font_size", "Tile", 19)
	# an action that will not play right here: a quieter tile (light card, soft text), still pressable
	t.set_type_variation("Off", "Button")
	t.set_stylebox("normal", "Off", _box(C_CARD, 8, 12, 7))
	t.set_stylebox("hover", "Off", _box(C_HOVER, 8, 12, 7))
	t.set_stylebox("pressed", "Off", _box(C_CHOSEN, 8, 12, 7))
	t.set_stylebox("hover_pressed", "Off", _box(C_CHOSEN_HOVER, 8, 12, 7))
	t.set_color("font_color", "Off", C_SOFT)
	t.set_color("font_hover_color", "Off", C_INK)
	t.set_font_size("font_size", "Off", 19)
	# the two modes on top: big, the chosen one blue
	t.set_type_variation("Mode", "Button")
	for st: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var col: Color = {"normal": C_CONTROL, "hover": C_HOVER, "pressed": C_CHOSEN, "hover_pressed": C_CHOSEN_HOVER}[st]
		t.set_stylebox(st, "Mode", _box(col, 12, 16, 14))
	t.set_font_size("font_size", "Mode", 22)
	# fields: filled, no border; focus keeps the colour, a red line inside (the site's rule)
	var field := _box(C_CONTROL, 10, 14, 9)
	var focus := _box(C_CONTROL, 10, 14, 9)
	focus.border_color = C_MAIN
	focus.set_border_width_all(2)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", focus)
	t.set_color("font_color", "LineEdit", C_INK)
	t.set_color("font_placeholder_color", "LineEdit", C_SOFT)
	t.set_color("caret_color", "LineEdit", C_MAIN)
	t.set_color("selection_color", "LineEdit", Color(C_CHOSEN, 0.25))
	t.set_color("font_color", "Label", C_INK)
	# sliders: a stone track, a blue grabber area
	t.set_stylebox("slider", "HSlider", _box(C_CONTROL, 4, 0, 3))
	t.set_stylebox("grabber_area", "HSlider", _box(C_CHOSEN, 4, 0, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", _box(C_CHOSEN_HOVER, 4, 0, 3))
	# a drop-down list: a card under the field, the row under the mouse in stone, the chosen one in ink
	t.set_stylebox("panel", "PopupMenu", _box(C_CARD, 10, 10, 8))
	t.set_stylebox("hover", "PopupMenu", _box(C_HOVER, 6, 8, 4))
	t.set_color("font_color", "PopupMenu", C_INK)
	t.set_color("font_hover_color", "PopupMenu", C_INK)
	t.set_color("font_disabled_color", "PopupMenu", C_SOFT)
	t.set_font_size("font_size", "PopupMenu", 19)
	t.set_stylebox("panel", "PanelContainer", _box(C_CARD, 14, 18, 14))
	t.set_type_variation("Fault", "PanelContainer")
	t.set_stylebox("panel", "Fault", _box(C_FAULT_BG, 12, 16, 12))
	t.set_type_variation("Picked", "PanelContainer")
	var picked := _box(C_CARD, 14, 18, 14)
	picked.border_color = C_CHOSEN
	picked.set_border_width_all(3)
	t.set_stylebox("panel", "Picked", picked)
	t.set_stylebox("panel", "ScrollContainer", clear)
	for part: String in ["scroll", "scroll_focus"]:
		t.set_stylebox(part, "VScrollBar", _box(Color(0, 0, 0, 0), 4, 0, 0))
	t.set_stylebox("grabber", "VScrollBar", _box(C_HOVER, 4, 4, 4))
	t.set_stylebox("grabber_highlight", "VScrollBar", _box(C_SOFT, 4, 4, 4))
	t.set_stylebox("grabber_pressed", "VScrollBar", _box(C_SOFT, 4, 4, 4))
	return t


func _title(text: String, size := 30) -> Label:
	var l := Label.new()
	l.text = text
	if _head_font != null:
		l.add_theme_font_override("font", _head_font)
	l.add_theme_font_size_override("font_size", size)
	return l


## An explanation: hidden until the «?» in the header is pressed (the panel keeps its room for the work).
func _help(text: String, size := 16) -> Label:
	var l := _note(text, size)
	l.visible = _help_on
	_helps = _helps.filter(func(x: Variant) -> bool: return is_instance_valid(x))
	_helps.append(l)
	return l


func _note(text: String, size := 18) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", C_SOFT)
	l.add_theme_font_size_override("font_size", size)
	return l


func _btn(text: String, on_press: Callable, variation := "") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_press)
	return b


func _toggle(text: String, on: bool, on_toggle: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_pressed = on
	b.focus_mode = Control.FOCUS_NONE
	b.toggled.connect(on_toggle)
	return b


## A segmented choice: one of `options` ([label, value]) is chosen.
func _seg(options: Array, current: Variant, on_pick: Callable, variation := "") -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var group := ButtonGroup.new()
	for o: Array in options:
		var b := Button.new()
		b.text = o[0]
		b.toggle_mode = true
		b.button_group = group
		b.theme_type_variation = variation
		b.focus_mode = Control.FOCUS_NONE
		b.button_pressed = o[1] == current
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: on_pick.call(o[1]))
		box.add_child(b)
	return box


func _line(title: String, control: Control) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(120, 0)
	r.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(control)
	return r


func _slider(lo: float, hi: float, value: float, fmt: String, on_change: Callable, on_done := Callable()) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 12)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(0, 32)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var v := Label.new()
	v.text = fmt % value
	v.custom_minimum_size = Vector2(64, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(x: float) -> void:
		v.text = fmt % x
		on_change.call(x))
	if on_done.is_valid():
		s.drag_ended.connect(func(changed: bool) -> void:
			if changed:
				on_done.call())
	r.add_child(s)
	r.add_child(v)
	return r


func _gap(h := 6) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


# ----------------------------------------------------------------------------- the panel

## The panel takes everything right of the stage, the whole height (the window is resizable).
func _fit_panel() -> void:
	if _panel_bg == null or not is_instance_valid(_panel_bg):
		return
	var vs := get_viewport().get_visible_rect().size
	_panel_want = Vector2(maxf(PANEL_W, vs.x - SIZE.x), maxf(SIZE.y, vs.y))
	_panel_bg.size = _panel_want
	if _below != null and is_instance_valid(_below):
		_below.position = Vector2(0, SIZE.y)
		_below.size = Vector2(SIZE.x, maxf(0.0, vs.y - SIZE.y))


func _build_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120                  # (over the scene's colour grade and vignette, 50 and 60: the panel stays clear)
	layer.visible = not no_panel       # (a page draws the controls: the panel is made, unseen, its state kept)
	add_child(layer)
	var bg := PanelContainer.new()
	bg.position = Vector2(SIZE.x, 0)
	bg.size = Vector2(PANEL_W, SIZE.y)
	_panel_bg = bg
	_fit_panel()
	if not get_viewport().size_changed.is_connected(_fit_panel):
		get_viewport().size_changed.connect(_fit_panel)
	bg.theme = _theme()
	bg.add_theme_stylebox_override("panel", _box(C_PAPER, 0, 28, 24))
	layer.add_child(bg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	bg.add_child(col)

	# the rubric: whose heroes, actions and poses these are (never mixed: one rubric at a time)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	var head := VBoxContainer.new()
	head.add_theme_constant_override("separation", 0)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_note("Мастерская" + (" · общая библиотека" if cfg.get("core", false) else "") + " · рубрика", 18))
	var wt := str(cfg.get("world_title", ""))
	var name := _title("«%s»" % wt if wt != "" else "Рубрика не выбрана", 32)
	name.clip_text = true
	head.add_child(name)
	top.add_child(head)
	var worlds: Array = cfg.get("worlds", [])
	var box := HFlowContainer.new()
	box.add_theme_constant_override("h_separation", 6)
	box.add_theme_constant_override("v_separation", 6)
	box.visible = false
	var q := _toggle("?", _help_on, func(on: bool) -> void:
		_help_on = on
		for l: Variant in _helps:
			if is_instance_valid(l):
				(l as Label).visible = on
		_update_how())
	q.tooltip_text = "Подсказки: показать или спрятать"
	q.custom_minimum_size = Vector2(48, 0)
	q.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(q)
	if worlds.size() > 1 or (worlds.size() == 1 and str(worlds[0]["root"]) != str(cfg.get("world", ""))):
		var change := _toggle("Сменить рубрику", false, func(on: bool) -> void: box.visible = on)
		change.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(change)
		var group := ButtonGroup.new()
		for w: Dictionary in worlds:
			var b := Button.new()
			b.text = "%s  · %d" % [str(w["title"]), (w.get("heroes", []) as Array).size()]
			b.tooltip_text = "%s\nгероев: %d" % [str(w["root"]), (w.get("heroes", []) as Array).size()]
			b.theme_type_variation = "Tile"
			b.toggle_mode = true
			b.button_group = group
			b.focus_mode = Control.FOCUS_NONE
			b.button_pressed = str(w["root"]) == str(cfg.get("world", ""))
			b.pressed.connect(func() -> void: _switch_world(w))
			box.add_child(b)
	col.add_child(top)
	col.add_child(box)
	var rows: Array = [["Один герой", "one"], ["Все герои", "all"], ["Пробные тела", "proof"]]
	if _pair_pool().size() >= 2:
		rows.append(["Пара", "pair"])
	col.add_child(_seg(rows, row, func(v: String) -> void:
		row = v
		_reload()))
	if row == "one":
		var heroes := HFlowContainer.new()
		heroes.add_theme_constant_override("h_separation", 6)
		heroes.add_theme_constant_override("v_separation", 6)
		var group := ButtonGroup.new()
		var list: Array = cfg.get("heroes", [])
		if list.is_empty() or str(hero_id).begins_with("proof:"):
			list = list + cfg.get("proof", [])
		for h: Dictionary in list:
			var b := Button.new()
			b.text = str(h.get("title", h["id"])).replace("проба: ", "")
			b.theme_type_variation = "Tile"
			b.toggle_mode = true
			b.button_group = group
			b.focus_mode = Control.FOCUS_NONE
			b.button_pressed = h["id"] == hero_id
			if str(h["id"]).begins_with("proof:"):
				b.tooltip_text = "пробное тело: " + str(h["id"]).trim_prefix("proof:")
			b.pressed.connect(func() -> void:
				hero_id = h["id"]
				_reload())
			heroes.add_child(b)
		col.add_child(heroes)
		var ready: Dictionary = _hero_def(hero_id).get("ready", {})
		if not ready.is_empty():
			col.add_child(_ready_box(ready))
	elif row == "pair":
		# two heroes side by side: who stands on the left (and leads), who on the right, how far apart
		for k in 2:
			var flow := HFlowContainer.new()
			flow.add_theme_constant_override("h_separation", 6)
			flow.add_theme_constant_override("v_separation", 6)
			var group2 := ButtonGroup.new()
			for h: Dictionary in _pair_pool():
				var hid: String = h["id"]
				var b := Button.new()
				b.text = str(h.get("title", hid)).replace("проба: ", "")
				b.theme_type_variation = "Tile"
				b.toggle_mode = true
				b.button_group = group2
				b.focus_mode = Control.FOCUS_NONE
				b.button_pressed = hid == (hero_id if k == 0 else partner_id)
				b.pressed.connect(func() -> void:
					_pair_store()
					if k == 0:
						if hid == partner_id:
							partner_id = hero_id
							pair_pose.reverse()
						hero_id = hid
					else:
						if hid == hero_id:
							hero_id = partner_id
							pair_pose.reverse()
						partner_id = hid
					_reload())
				flow.add_child(b)
			col.add_child(_line("Слева" if k == 0 else "Справа", flow))
		var dist := _slider(0.05, 0.7, float(pair_x[1]) - float(pair_x[0]), "%.2f", func(x: float) -> void: _set_pair_dx(x), func() -> void:
			_pair_store()
			_log("hero", "пара: расстояние %.2f" % (float(pair_x[1]) - float(pair_x[0])))
			_reload())
		(dist.get_child(0) as HSlider).step = 0.01
		dist.tooltip_text = "как далеко они стоят: доля ширины сцены (или тяните героя за ⇆ под ногами)"
		col.add_child(_line("Расстояние", dist))
		col.add_child(_help("Героя можно тащить вбок за ⇆ у его ног."))
	elif row == "proof":
		# which proof bodies stand side by side: at most four, so they do not crowd into a mess
		var picks := HFlowContainer.new()
		picks.add_theme_constant_override("h_separation", 6)
		picks.add_theme_constant_override("v_separation", 6)
		for h: Dictionary in cfg.get("proof", []):
			var id: String = h["id"]
			var b := Button.new()
			b.text = str(h.get("title", id)).replace("проба: ", "")
			b.theme_type_variation = "Tile"
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.button_pressed = proof_pick.has(id)
			b.pressed.connect(func() -> void:
				if proof_pick.has(id):
					if proof_pick.size() > 1:
						proof_pick.erase(id)
				else:
					proof_pick.append(id)
					if proof_pick.size() > PROOF_MAX:
						proof_pick.pop_front()
				_reload())
			picks.add_child(b)
		col.add_child(picks)
		col.add_child(_help("Рядом стоят до четырёх тел: отметьте, какие сравнить."))
	# the views: only the ones the hero has drawn can be pressed (ours face the audience: front only, as a rule)
	var has := _views_of(_hero_def(hero_id))
	var vseg := _seg([["Спереди", "front"], ["Влево", "left"], ["Вправо", "right"], ["Сзади", "back"]], "front",
		func(v: String) -> void:
			for id: String in actors:
				_command({"who": id, "turn": v}))
	for b: Button in vseg.get_children():
		var v: String = ["front", "left", "right", "back"][b.get_index()]
		b.disabled = not has.has(v)
		b.tooltip_text = "" if has.has(v) else "Этот вид у героя не нарисован"
	col.add_child(_line("Вид", vseg))
	if has.size() == 1:
		col.add_child(_help("Нарисован только вид спереди: наши герои смотрят на зрителя."))

	# the location: the bare floor, or one of the world's
	var locs: Array = cfg.get("locations", [])
	if not locs.is_empty():
		var lopts: Array = [["Пустая сцена", ""]]
		for l: Dictionary in locs:
			lopts.append([str(l.get("title", l["id"])), str(l["id"])])
		# the location: one button (its small picture and its name); it opens the chooser — a search and the cards
		var cur_title: String = str(_location_def(location).get("title", "")) if location != "" else "Пустая сцена"
		var pick: Button = _btn(cur_title + "   ▾", _open_locations)
		pick.icon = _location_thumb(location)
		pick.expand_icon = true
		pick.add_theme_constant_override("icon_max_width", 96)
		pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pick.custom_minimum_size = Vector2(0, 64)
		pick.tooltip_text = "Выбрать локацию: поиск по названию и картинки"
		col.add_child(_line("Локация", pick))

	# the two modes
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 8)
	for i in 3:
		var b := Button.new()
		b.text = ["Действия", "Из поз", "Локация"][i]
		b.theme_type_variation = "Mode"
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _show_mode(i))
		modes.add_child(b)
		_modes.append(b)
	var logb := _toggle("Журнал", _log_open, func(on: bool) -> void:
		_log_open = on
		if _log_card != null:
			_log_card.visible = on
			_fill_log())
	logb.theme_type_variation = "Mode"
	logb.tooltip_text = "что было в окне: действия, брак, позы, команды ИИ — любую строку или всё можно скопировать для ИИ"
	modes.add_child(logb)
	col.add_child(_gap(4))
	col.add_child(modes)
	_status = _note("", 19)
	col.add_child(_status)
	var pages := Control.new()
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(pages)
	_locedit = LocEdit.new(self, _location_def(location))
	for page: Control in [_actions_page(), _poses_page(), _locedit.page()]:
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pages.add_child(page)
		_pages.append(page)
	col.add_child(_log_panel())


## Another rubric: its heroes, its actions, its poses (each rubric keeps its own .tadam/workshop).
func _switch_world(w: Dictionary) -> void:
	_save_poses()
	for k: String in ["heroes", "state_dir", "actions_dir", "save_dir"]:
		cfg[k] = w[k]
	cfg["world"] = w["root"]
	cfg["world_title"] = w["title"]
	world_actions_dir = str(w["actions_dir"])
	_actions.clear()
	cfg["locations"] = w.get("locations", [])
	var wl: Array = cfg["locations"]
	location = str((wl[0] as Dictionary).get("id", "")) if not wl.is_empty() else ""
	var hs: Array = w.get("heroes", [])
	hero_id = str(hs[0]["id"]) if not hs.is_empty() else ""
	row = "one"
	poses = []
	pose_now = {}
	chosen = ""
	_cmd_seen = 0
	_load_poses()
	get_tree().reload_current_scene()


## The camera's picture: the stage on the left (the panel is beside it, not under the camera).
func _resized() -> void:
	_dirty_state = true
	if tab == 2 and _locedit != null and camera != null and camera.on:
		_locedit._aim(0.0)


func _picture() -> Vector2:
	# («Локация» of a wide place: the page's canvas may be wider than a frame, the place is seen that wide)
	if tab == 2 and _wide and no_panel:
		var vs: Vector2 = get_viewport().get_visible_rect().size
		if vs.x > SIZE.x + 1.0:
			return Vector2(vs.x, SIZE.y)
	return SIZE


## The pieces of a location as they are now: the set's own (a moved one as moved, a taken away one gone), then the
## ones put in here, in the order they came.
static func pieces_now(id: String, own: Array) -> Array:
	var ed: Dictionary = loc_edits.get(id, {})
	var gone: Array = loc_gone.get(id, [])
	var out: Array = []
	for p: Dictionary in own:
		var pid := str(p.get("id", ""))
		if pid != "" and gone.has(pid):
			continue
		out.append(ed.get(pid, p))
	for pid: String in loc_extra.get(id, []):
		if ed.has(pid):
			out.append(ed[pid])
	return out


## The locations' chooser, over the panel: a search by name and the cards (a small picture, the name), three in a row,
## scrolling: fit for a hundred. A card chooses (the scene is made again); Esc or ✕ closes it.
func _open_locations() -> void:
	var lay: Node = _panel_bg.get_parent()
	var box := PanelContainer.new()
	box.position = _panel_bg.position
	box.size = _panel_bg.size
	box.theme = _panel_bg.theme
	box.add_theme_stylebox_override("panel", _box(C_PAPER, 0, 28, 24))
	lay.add_child(box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	box.add_child(col)
	var top := HBoxContainer.new()
	var t := _title("Локация", 28)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(_btn("✕", func() -> void: box.queue_free()))
	col.add_child(top)
	var find := LineEdit.new()
	find.placeholder_text = "Найти: амбар, лес, кабинет…"
	find.clear_button_enabled = true
	col.add_child(find)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	var opts: Array = [["Пустая сцена", ""]]
	for l: Dictionary in cfg.get("locations", []):
		opts.append([str(l.get("title", l["id"])), str(l["id"])])
	var cards: Array = []
	for o: Array in opts:
		var lv: String = o[1]
		var b: Button = _toggle(str(o[0]), lv == location, func(_on: bool) -> void:
			box.queue_free()
			location = lv
			_log("location", "локация «%s»" % (str(_location_def(lv).get("title", lv)) if lv != "" else "пустая сцена"))
			_reload())
		b.custom_minimum_size = Vector2(0, 150)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.icon = _location_thumb(lv)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 15)
		b.tooltip_text = str(o[0])
		grid.add_child(b)
		cards.append([b, str(o[0]).to_lower() + " " + lv])
	find.text_changed.connect(func(q: String) -> void:
		var w := q.strip_edges().to_lower()
		for c: Array in cards:
			(c[0] as Button).visible = w == "" or str(c[1]).contains(w))
	box.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and (e as InputEventKey).keycode == KEY_ESCAPE:
			box.queue_free())
	find.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and (e as InputEventKey).keycode == KEY_ESCAPE:
			box.queue_free())
	find.grab_focus.call_deferred()
	_loc_box = box


## A small picture of a location for its card (the middle of a wide one), cached; none for the bare floor.
static var _thumbs: Dictionary = {}
func _location_thumb(id: String) -> Texture2D:
	if id == "":
		return null
	if _thumbs.has(id):
		return _thumbs[id]
	var card: String = str(_location_def(id).get("thumb", ""))   # (the kit made a small card: a ring is too big to open)
	if card != "" and FileAccess.file_exists(card):
		var small := Image.load_from_file(card)
		if small != null:
			_thumbs[id] = ImageTexture.create_from_image(small)
			return _thumbs[id]
	var bg: String = str(_location_def(id).get("scene", {}).get("background", ""))
	var img: Image = _picture_small(_scene_file(bg), 4096) if bg != "" else null
	if img == null:
		return null
	var w: int = img.get_width()
	var h: int = img.get_height()
	var cw: int = mini(w, int(h * 1.6))                  # (a ring: its middle, the card's shape)
	img = img.get_region(Rect2i((w - cw) / 2, 0, cw, h))
	img.resize(160, int(160.0 * h / cw), Image.INTERPOLATE_LANCZOS)
	var t := ImageTexture.create_from_image(img)
	_thumbs[id] = t
	return t


## A location of the world by its id ({} when there is none).
func _location_def(id: String) -> Dictionary:
	if id == "":
		return {}
	for l: Variant in cfg.get("locations", []):
		if l is Dictionary and str(l.get("id", "")) == id:
			return l
	return {}


func _show_mode(i: int) -> void:
	if i != 1:
		_frame = {}
	_emit("mode", {"tab": ["mechanics", "poses", "location"][clampi(i, 0, 2)]})
	if ((i == 2 and location != "") or _wide or not is_equal_approx(view_zoom, 1.0)) != camera_on:
		tab = i                                   # (the camera comes on or goes off: the scene is made again)
		_reload()
		return
	tab = i
	for k in _modes.size():
		(_modes[k] as Button).set_pressed_no_signal(k == i)
		(_pages[k] as Control).visible = k == i
	_dirty_state = true
	if i == 1:
		_say("Тяните точки на герое. Поза нравится — «Запомнить позу» или клавиша F.")
		_apply_pose()
	elif i == 2:
		_say("Полоса — вся локация: ведите по ней. Предмет на сцене тяните мышью, за уголок — размер, Q / E — глубина.")
		_rest(false)
	else:
		_say("Нажмите действие: герой сыграет его из покоя.")
		_rest(false)


func _actions_page() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_search = LineEdit.new()
	_search.placeholder_text = "Найти действие: «помахать», wave…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String) -> void: _fill_tiles())
	box.add_child(_search)
	# 1. the actions: the first thing to press
	var step := _help("Нажмите любое действие — герой сыграет его. Потом под списком можно выбрать руку, локоть, силу и темп.")
	step.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_how_hint = step
	box.add_child(step)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tiles_scroll = scroll
	_tiles = VBoxContainer.new()
	_tiles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tiles.add_theme_constant_override("separation", 6)
	scroll.add_child(_tiles)
	box.add_child(scroll)
	_fill_tiles()


	# 2. how to play the chosen one: shown only once an action is chosen, under the list
	var how := PanelContainer.new()
	_how_card = how
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 8)
	how.add_child(hv)
	_how_title = _title("", 22)
	_how_title.clip_text = true
	hv.add_child(_how_title)
	_how_note = _note("", 16)
	_how_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hv.add_child(_how_note)
	_side_row = _line("Рука", _seg([["Правая", "right"], ["Левая", "left"], ["Обе", "both"]], _side, _pick_side))
	hv.add_child(_side_row)
	_elbow_seg = _seg([["Сам", ""], ["Вниз", "down"], ["Вверх", "up"], ["Наружу", "out"], ["Внутрь", "in"]], _elbow_say, _pick_elbow)
	_elbow_row = _line("Локоть", _elbow_seg)
	hv.add_child(_elbow_row)
	var sliders := HBoxContainer.new()
	sliders.add_theme_constant_override("separation", 18)
	for s: Array in [["Сила", _energy, func(v: float) -> void: _energy = v], ["Темп", _speed, func(v: float) -> void: _speed = v]]:
		var one := HBoxContainer.new()
		one.add_theme_constant_override("separation", 10)
		var l := Label.new()
		l.text = s[0]
		one.add_child(l)
		var sl := _slider(0.5, 1.6, s[1], "%.1f×", s[2], _replay)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		one.add_child(sl)
		one.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sliders.add_child(one)
	hv.add_child(sliders)
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", 8)
	var over := _toggle("Следующее — поверх этого", _over_mode, func(on: bool) -> void: _over_mode = on)
	over.tooltip_text = "Обычно перед новым действием герой возвращается в покой. Включите, чтобы следующее действие легло поверх этого: например, махать на ходу."
	over.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orow.add_child(over)
	orow.add_child(_btn("В покой", func() -> void: _rest(true)))
	hv.add_child(orow)

	# what plays now, and the faults of the chosen action
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 12)
	var pl := Label.new()
	pl.text = "Играет:"
	prow.add_child(pl)
	_playing_box = HFlowContainer.new()
	_playing_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_playing_box.add_theme_constant_override("h_separation", 6)
	prow.add_child(_playing_box)
	box.add_child(prow)
	box.add_child(_how_card)
	_faults = PanelContainer.new()
	_faults.theme_type_variation = "Fault"
	_faults_text = Label.new()
	_faults_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_faults_text.add_theme_font_size_override("font_size", 16)
	_faults.add_child(_faults_text)
	_faults.visible = false
	box.add_child(_faults)
	_update_how()
	return box


func _fill_tiles() -> void:
	if _tiles == null:
		return
	for c in _tiles.get_children():
		c.queue_free()
	_tile_of.clear()
	var q := _search.text.strip_edges().to_lower() if _search != null else ""
	var by_group := {}
	for id: String in actions():
		var a: Dictionary = actions()[id]
		if id.begins_with("_") or id == "rest" or _VERSION.search(id) != null:   # (a kept version: the scenes' own, not offered)
			continue
		if a.get("service", false):            # (the engine's own half of something - «поймать» answers a throw - not a movement to pick)
			continue
		var title := _title_of(a, id)
		if q != "" and not (q in id.to_lower() or q in title.to_lower()):
			continue
		by_group.get_or_add(a.get("group", "other"), []).append(id)
	var own: Array = world_action_ids.filter(func(id: String) -> bool: return by_group.values().any(func(l: Array) -> bool: return l.has(id)))
	var order: Array = ["_own"] + GROUP_TITLES.keys() + by_group.keys().filter(func(k: String) -> bool: return not GROUP_TITLES.has(k))
	var any := false
	var off := {}                        # reason -> the actions that will not play right here for it
	for g: String in order:
		var ids: Array = own if g == "_own" else by_group.get(g, []).filter(func(id: String) -> bool: return not world_action_ids.has(id))
		ids = ids.filter(func(id: String) -> bool:
			var why := _why_not(id)
			if why != "":
				off.get_or_add(why, []).append(id)
			return why == "")
		if ids.is_empty():
			continue
		any = true
		ids.sort()
		var head := _title("Действия этой рубрики" if g == "_own" else GROUP_TITLES.get(g, g), 21)
		head.add_theme_color_override("font_color", C_MAIN if g == "_own" else C_INK)
		_tiles.add_child(head)
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		for id: String in ids:
			var b := Button.new()
			b.text = _title_of(actions()[id], id)
			b.tooltip_text = id
			b.theme_type_variation = "Tile"
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.button_pressed = id == chosen
			b.pressed.connect(func() -> void: _pick_action(id))
			flow.add_child(b)
			_tile_of[id] = b
		_tiles.add_child(flow)
		_tiles.add_child(_gap(4))
	if not off.is_empty():
		any = true
		_tiles.add_child(_title("Здесь не сыграет как надо", 21))
		for why: String in off:
			_tiles.add_child(_note(why, 16))
			var flow2 := HFlowContainer.new()
			flow2.add_theme_constant_override("h_separation", 6)
			flow2.add_theme_constant_override("v_separation", 6)
			var l2: Array = off[why]
			l2.sort()
			for id: String in l2:
				var b := Button.new()
				b.text = _title_of(actions()[id], id)
				b.tooltip_text = "%s: %s" % [id, why]
				b.theme_type_variation = "Off"
				b.toggle_mode = true
				b.focus_mode = Control.FOCUS_NONE
				b.button_pressed = id == chosen
				b.pressed.connect(func() -> void: _pick_action(id))
				flow2.add_child(b)
				_tile_of[id] = b
			_tiles.add_child(flow2)
			_tiles.add_child(_gap(4))
	if not any:
		_tiles.add_child(_note("Ничего не нашлось. Имя действия латиницей или его название по-русски."))


func _mark_tile(id: String) -> void:
	for k: String in _tile_of:
		(_tile_of[k] as Button).set_pressed_no_signal(k == id)
	if _tile_of.has(id) and _tiles_scroll != null:      # (the card opens under the list: keep the tile in sight)
		var t: Control = _tile_of[id]
		await get_tree().process_frame
		await get_tree().process_frame
		if is_instance_valid(t) and is_instance_valid(_tiles_scroll):
			_tiles_scroll.ensure_control_visible(t)


static func _title_of(a: Dictionary, id: String) -> String:
	var t: Variant = a.get("title", id)
	if t is Dictionary:
		return str(t.get("ru", t.get("en", id)))
	return str(t)


func _poses_page() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.add_child(_help("Синие точки — кисти, локти, стопы; маленькие на кончиках пальцев поворачивают кисть. Красные — таз, плечи и макушка. Локоть тяните, чтобы согнуть руку в нужную сторону. Рисунок кисти — в списках «Кисть» («авто» — выбирает движок, любой другой держится в позе)."))
	if row == "pair":
		_edit_seg = _seg([[str(_hero_def(hero_id).get("title", hero_id)) + " (слева)", 0], [str(_hero_def(partner_id).get("title", partner_id)) + " (справа)", 1]],
			pair_edit, func(k: int) -> void: _pick_edit(k), "Tile")
		box.add_child(_line("Правлю позу", _edit_seg))
		box.add_child(_help("«Запомнить позу» запоминает обоих сразу: в каждой карточке — поза левого и правого."))
	var actions_row := HBoxContainer.new()
	actions_row.add_theme_constant_override("separation", 8)
	var fix := _btn("Запомнить позу  (F)", _fix, "Main")
	fix.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions_row.add_child(fix)
	actions_row.add_child(_btn("Показать движение", _play_poses))
	actions_row.add_child(_btn("В покой", func() -> void:
		pose_now = rest_pose(_edited())
		if row == "pair":
			pair_pose = [rest_pose(_pair_actor(0)), rest_pose(_pair_actor(1))]
			pose_now = pair_pose[pair_edit]
		_sel = -1
		_fill_poses()
		_apply_pose()))
	var dots := _toggle("Точки", _dots_on, func(on: bool) -> void:
		_dots_on = on
		_drag = ""
		_say("Точки на герое: %s." % ("показаны" if on else "спрятаны — посмотрите позу чисто")))
	dots.tooltip_text = "Показать или спрятать точки на герое"
	actions_row.add_child(dots)
	box.add_child(actions_row)
	# WHO IS IN FRONT OF WHOM, for the hero whose pose is edited (_layers_block)
	box.add_child(_layers_block())
	# the hand's drawing, picked and held in the pose (otherwise the engine picks it by where the hand is)
	_look_rows.clear()
	_look_btns.clear()
	for ch: String in ["arm_r", "arm_l"]:           # (a line each: the picture and the whole name fit)
		_look_rows[ch] = _look_row(ch)
		_look_rows[ch].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(_line("Правая кисть" if ch == "arm_r" else "Левая кисть", _look_rows[ch]))
	_pose_cards = VBoxContainer.new()
	_pose_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pose_cards.add_theme_constant_override("separation", 8)
	box.add_child(_pose_cards)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	sv.add_child(_title("Сохранить как действие " + ("общей библиотеки" if cfg.get("core", false) else "рубрики"), 21))
	_save_id = LineEdit.new()
	_save_id.placeholder_text = "имя латиницей: salute"
	_save_title = LineEdit.new()
	_save_title.placeholder_text = "название: отдать честь"
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 8)
	_save_id.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_id.custom_minimum_size = Vector2(120, 0)
	_save_title.custom_minimum_size = Vector2(120, 0)
	srow.add_child(_save_id)
	srow.add_child(_save_title)
	srow.add_child(_btn("Сохранить", _save_action, "Main"))
	sv.add_child(srow)
	# the whole page scrolls (the rows, «Кто перед кем», the cards); saving stays at the bottom, always seen
	var outer := ScrollContainer.new()
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(box)
	_poses_scroll = outer
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	page.add_child(outer)
	page.add_child(sv)
	_fill_poses()
	return page


## What a pose changes against rest, in words (the card's title).
func _pose_words(p: Dictionary) -> String:
	var r := rest_pose()
	var w: Array = []
	for ch: String in ["arm_r", "arm_l"]:
		var arm0: Dictionary = p.get(ch, {})
		if arm0.has("raise"):                   # (in angles: a hand hanging as at rest is not news)
			if float(arm0["raise"]) < 15.0 and absf(float(arm0.get("elbow", 0.0))) < 12.0 and not arm0.has("look") and not arm0.has("wrist"):
				continue
			w.append("%s: подъём %d°, локоть %d°%s" % ["правая рука" if ch == "arm_r" else "левая рука", int(arm0["raise"]), int(arm0.get("elbow", 0.0)),
				(", кисть %d°" % int(arm0["wrist"])) if arm0.has("wrist") else ""])
			continue
		if JSON.stringify(p.get(ch, {})) != JSON.stringify(r.get(ch, {})):
			var arm: Dictionary = p.get(ch, {})
			var extra: Array = []
			if arm.has("look"):
				extra.append(LOOK_NAMES.get(arm["look"], arm["look"]))
			if arm.get("elbow", null) is String:
				extra.append(ELBOW_NAMES.get(arm["elbow"], arm["elbow"]))
			w.append(("правая рука" if ch == "arm_r" else "левая рука") + (" (" + ", ".join(extra) + ")" if not extra.is_empty() else ""))
	var lg: Dictionary = p.get("legs", {})
	if float(lg.get("drop", 0.0)) > 0.01:
		w.append("присел")
	if absf(float(lg.get("shift", 0.0))) > 0.01:
		w.append("сдвинулся")
	for f: String in ["foot_l", "foot_r"]:
		var v: Array = lg.get(f, [0, 0])
		if absf(float(v[0])) > 0.01 or absf(float(v[1])) > 0.01:
			w.append("левая нога" if f == "foot_l" else "правая нога")
	if absf(float(p.get("body", {}).get("lean", 0.0))) > 0.5:
		w.append("наклон %d°" % int(p["body"]["lean"]))
	if absf(_head_tilt(p)) > 0.5:
		w.append("голова %d°" % int(_head_tilt(p)))
	for ch4: String in ["arm_r", "arm_l"]:
		if bool(p.get(ch4, {}).get("front", false)):
			w.append("%s спереди" % ("правая" if ch4 == "arm_r" else "левая"))
	if p.get("head", 0.0) is Dictionary and float(p["head"].get("drop", 0.0)) > 0.01:
		w.append("голова втянута")
	for ch2: String in ["arm_l", "arm_r"]:
		if float(p.get(ch2, {}).get("shoulder", 0.0)) > 0.01:
			w.append("левое плечо вверх" if ch2 == "arm_l" else "правое плечо вверх")
	return ", ".join(w) if not w.is_empty() else "как в покое"


func _fill_poses() -> void:
	if _pose_cards == null:
		return
	for c in _pose_cards.get_children():
		c.queue_free()
	if poses.is_empty():
		_pose_cards.add_child(_note("Здесь появятся запомненные позы — по карточке на каждую. Из них получится движение."))
		return
	var head0 := HBoxContainer.new()
	var t0 := _title("Позы: %d" % poses.size(), 21)
	t0.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head0.add_child(t0)
	var all_btn := _btn("Всё для ИИ ⧉", func() -> void: _copy_for_ai(-1), "Tile")
	all_btn.tooltip_text = "все позы по порядку, с временем и картинкой-раскадровкой: вставьте в чат с ИИ"
	head0.add_child(all_btn)
	head0.add_child(_btn("Очистить", func() -> void:
		poses.clear()
		_sel = -1
		_fill_poses()
		_save_poses(), "Tile"))
	_pose_cards.add_child(head0)
	for i in poses.size():
		var p: Dictionary = poses[i]
		var card := PanelContainer.new()
		card.theme_type_variation = "Picked" if i == _sel else ""
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 8)
		card.add_child(v)
		# row 1: which pose, what it changes, its way in, order
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		var open := _btn(str(i + 1), func() -> void: _select_pose(i), "Tile")
		open.toggle_mode = true
		open.button_pressed = i == _sel
		open.custom_minimum_size = Vector2(44, 0)
		open.tooltip_text = "поставить героя в эту позу, чтобы поправить"
		head.add_child(open)
		var what := Label.new()
		what.text = _pose_words(p["pose"])
		if row == "pair":
			what.text = "слева: %s · справа: %s" % [_pose_words(p["pose"]), _pose_words(p.get("partner", {}))]
		what.clip_text = true
		what.tooltip_text = what.text
		what.mouse_filter = Control.MOUSE_FILTER_PASS
		what.custom_minimum_size = Vector2(120, 0)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		what.add_theme_font_size_override("font_size", 18)
		head.add_child(what)
		var t := _slider(0.1, 3.0, float(p["time"]), "%.2f с", func(x: float) -> void:
			poses[i]["time"] = snappedf(x, 0.05)
			_save_poses())
		t.custom_minimum_size = Vector2(170, 0)
		t.tooltip_text = "сколько секунд герой идёт в эту позу"
		head.add_child(t)
		head.add_child(_btn("↑", func() -> void: _move_pose(i, -1), "Tile"))
		head.add_child(_btn("↓", func() -> void: _move_pose(i, 1), "Tile"))
		head.add_child(_btn("✕", func() -> void: _delete_pose(i), "Tile"))
		var one := _btn("⧉", func() -> void: _copy_for_ai(i), "Tile")
		one.tooltip_text = "скопировать эту позу для ИИ: словами, числами и картинкой («вот так хочу»)"
		head.add_child(one)
		v.add_child(head)
		# row 2: how it goes there, and whether it stays
		var bottom := HBoxContainer.new()
		bottom.add_theme_constant_override("separation", 8)
		var ease_row := _seg([[EASE_NAMES[0], "inout"], [EASE_NAMES[1], "out"], [EASE_NAMES[2], "in"], [EASE_NAMES[3], "linear"]],
			str(p.get("ease", "inout")), func(e: String) -> void:
				poses[i]["ease"] = e
				_save_poses(), "Tile")
		ease_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bottom.add_child(ease_row)
		var hold := _toggle("Держать", bool(p.get("hold", false)), func(on: bool) -> void:
			poses[i]["hold"] = on
			_save_poses())
		hold.theme_type_variation = "Tile"
		hold.tooltip_text = "поза стоит, пока действие не отпустят (как «руки в боки»)"
		bottom.add_child(hold)

		v.add_child(bottom)
		if i == _sel:
			v.add_child(_btn("Заменить позу %d на то, как стоит герой сейчас" % (i + 1), func() -> void:
				if row == "pair":
					_pair_store()
					poses[i]["pose"] = _in_angles(_pose_for(0), _pair_actor(0))
					poses[i]["partner"] = _in_angles(_pose_for(1), _pair_actor(1))
				else:
					poses[i]["pose"] = _in_angles(pose_now)
					poses[i].erase("partner")
				_log("pose", "заменена поза %d: %s" % [i + 1, _pose_words(poses[i]["pose"])], poses[i])
				_fill_poses()
				_save_poses()
				_say("Поза %d заменена." % (i + 1)), "Main"))
		_pose_cards.add_child(card)


## The clock, under the hero on the stage's floor: pause, a frame, the speed, round and round, trail, breathing.
func _build_clock() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 121
	layer.visible = not no_panel
	add_child(layer)
	_below = ColorRect.new()              # (the floor goes on under the stage when the window is taller)
	_below.color = C_CONTROL
	_below.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_below)
	_fit_panel()
	var bar := PanelContainer.new()
	bar.theme = _theme()
	bar.add_theme_stylebox_override("panel", _box(Color(C_PAPER, 0.96), 14, 14, 12))
	bar.position = Vector2(20, SIZE.y - 150)
	bar.size = Vector2(SIZE.x - 40, 0)
	layer.add_child(bar)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	bar.add_child(v)
	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 6)
	_pause_btn = _btn("❚❚  Пауза", func() -> void: _set_paused(not paused))
	_pause_btn.custom_minimum_size = Vector2(150, 0)
	r1.add_child(_pause_btn)
	r1.add_child(_btn("Кадр ▸", func() -> void:
		_set_paused(true)
		_steps_wanted += 1))
	var sp := _seg([["0.25×", 0.25], ["0.5×", 0.5], ["1×", 1.0]], speed, func(x: float) -> void: speed = x)
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(sp)
	v.add_child(r1)
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	for t: Array in [["По кругу", _loop, func(on: bool) -> void: _loop = on],
			["След кистей и стоп", _trails, func(on: bool) -> void:
				_trails = on
				_trail.clear()],
			["Дыхание", not still, func(on: bool) -> void:
				still = not on
				_set_life()]]:
		var b := _toggle(t[0], t[1], t[2])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r2.add_child(b)
	v.add_child(r2)


func _say(text: String) -> void:
	if _status != null:
		_status.text = text


func _reload() -> void:
	if not _frame.is_empty():
		_play_steps = int(_frame["step"])
		tab = 0
		_frame = {}
	_reloading = true
	_save_poses()
	get_tree().reload_current_scene()


## A hero redrawn on the disk («Размер»: its gloves, its neck, its width, its height) comes into the browser's
## user:// again - only its own files, past the browser's cache - and the stage is made anew from them (_reload: the
## same hero, movement and poses). The whole page loaded the world's 1500 files again for that (the owner, 18.12: «это
## норм?»). The page waits for window.tadamFetched = {at, error}.
var _fetch_left: Array = []
var _fetch_url := ""


func _fetch_hero(slug: String) -> void:
	if not OS.has_feature("web") or not _fetch_left.is_empty() or not slug.is_valid_identifier():
		return
	var got: Variant = JSON.parse_string(str(JavaScriptBridge.eval(
		"JSON.stringify(((window.tadamRecipe || {}).files || []).filter((f) => f.path.indexOf('/heroes/%s/') >= 0))" % slug, true)))
	if not (got is Array) or (got as Array).is_empty():
		_fetched("нет файлов героя %s" % slug)
		return
	_fetch_left = got
	var h := HTTPRequest.new()
	h.accept_gzip = false
	h.download_chunk_size = 1 << 20
	add_child(h)
	h.request_completed.connect(_on_fetched.bind(h))
	_fetch_next(h)


func _fetch_next(h: HTTPRequest) -> void:
	if _fetch_left.is_empty():
		h.queue_free()
		_fetched("")
		_reload()
		return
	var f: Dictionary = _fetch_left[0]
	DirAccess.make_dir_recursive_absolute(str(f["path"]).get_base_dir())
	_fetch_url = str(f["url"])
	if _fetch_url.begins_with("/"):
		_fetch_url = str(JavaScriptBridge.eval("location.origin", true)) + _fetch_url
	_fetch_url += ("&" if "?" in _fetch_url else "?") + "t=%d" % Time.get_ticks_usec()     # (not the browser's old copy)
	if h.request(_fetch_url) != OK:
		_fetch_left.clear()
		h.queue_free()
		_fetched("не скачался %s" % f["url"])


func _on_fetched(result: int, code: int, _hd: PackedStringArray, body: PackedByteArray, h: HTTPRequest) -> void:
	var f: Dictionary = _fetch_left.pop_front()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fetch_left.clear()
		h.queue_free()
		_fetched("не скачался %s (HTTP %d)" % [f["url"], code])
		return
	var fa := FileAccess.open(str(f["path"]), FileAccess.WRITE)
	if fa != null:
		fa.store_buffer(body)
		fa.close()
	_fetch_next(h)


func _fetched(error: String) -> void:
	JavaScriptBridge.eval("window.tadamFetched = %s" % JSON.stringify({"at": Time.get_unix_time_from_system() * 1000.0, "error": error}), true)


# ----------------------------------------------------------------------------- mechanics

func _play(id: String) -> void:
	if not actions().has(id):
		return
	_frame = {}
	var act: Dictionary = actions()[id]
	# an action for two with one hero on the stage: the rubric's heroes come out together, and it plays again
	var for_two: bool = act.has("pair") or act.get("partner_only", false) or id in ["give", "receive"]
	if for_two and actors.size() < 2 and (cfg.get("heroes", []) as Array).size() >= 2:
		chosen = id
		row = "pair"                             # (the partner: the next hero, as «Пара» picks it)
		_reload()
		return
	chosen = id
	_stopped = false
	_play_steps = 0
	_mark_tile(id)
	_dirty_state = true
	_idle = 0
	_trail.clear()
	_clear_props()
	_put_held()
	var lines: Array = []
	var paired: bool = actors.size() >= 2 and (act.has("pair") or act.get("partner_only", false) or id in ["give", "receive"])
	if paired:                                   # for two: the main hero with the one beside it (both play)
		var me: String = _main().id
		var other: String = actors.keys().filter(func(x: String) -> bool: return x != me)[0]
		if act.get("partner_only", false):       # the answering half (pushed, hugged): the other one starts it
			var lead := ""
			for k2: String in actions():
				if str(actions()[k2].get("pair", {}).get("partner", "")) == id:
					lead = k2
			if lead != "":
				lines.append({"who": other, "do": lead, "with": me, "energy": _energy, "speed": _speed, "duration": 2.5})
		elif id == "give" or id == "receive":     # hand to hand: a mug goes over (receive: the other one gives it)
			var giver: String = me if id == "give" else other
			var pid := "item_mug_" + giver
			items.add(pid, "mug", actors[giver].puppet.body_position(), {"ground_z": actors[giver].z})
			items.watch(actors[giver].motion)
			items.watch(actors[me if giver == other else other].motion)
			items.hold_now(actors[giver].motion, "hand_r", pid)
			_props.append(pid)
			# (apart first, as an action for two: left one behind the other by a hug, the mug went over behind the
			#  giver's back - the owner, 14.12: «отдаёт герою за спину»)
			lines.append(_apart_first(actors[giver], actors[other if giver == me else me], {"who": giver, "give": other if giver == me else me}))
		else:
			lines.append({"who": me, "do": id, "with": other, "energy": _energy, "speed": _speed, "duration": 2.5})
	if not paired and act.get("group", "") == "move" and _walks(act):
		_walk_way = -_walk_way                   # (there, and the next time back)
		var wm := _main()
		if wm != null and absf(_walk_target(wm, _walk_way) - wm.puppet.body_position().x) < 0.1 * SIZE.x:
			_walk_way = -_walk_way               # (it stands at that end already: to the other one)
	for aid: String in actors:
		if paired:
			break
		var line := {"who": aid, "energy": _energy, "speed": _speed}
		if act.get("params", {}).has("side"):
			line["side"] = _side
		if act.get("group", "") == "move" and _walks(act):
			var a: Actor = actors[aid]
			line["go"] = (space.vx + (_walk_target(a, _walk_way) - space.vx) * space.scale_at(a.z)) / world.x
			line["style"] = id
		else:
			line["do"] = _with_elbow(id)
			line["duration"] = 2.5
		if act.has("test_items"):
			line = _with_props(act, id, actors[aid], line)
		lines.append(line)
	var own_lines: bool = paired or act.has("test_items")   # (each hero its own things, its own line)
	if _over_mode:
		for line: Dictionary in lines:
			_command(line)
	elif own_lines:
		_let_go()
		_pending = {}
		_due_lines.clear()
		for line: Dictionary in lines:
			_due_lines.append(line)
	else:
		_let_go()
		_pending = {"who": "all"}
		for k: String in lines[0]:
			if k != "who":
				_pending[k] = lines[0][k]
		if lines.size() > 1 and lines[0].has("go"):
			for line: Dictionary in lines:          # (a walk: each hero across its own part of the stage)
				_due_lines.append(line)
			_pending = {}
	_say("%s%s" % [_title_of(act, id), "  · действие рубрики" if world_action_ids.has(id) else ""])
	var how := {"id": id}
	if act.get("params", {}).has("side"):
		how["side"] = _side
	if _elbow_say != "":
		how["elbow"] = _elbow_say
	if absf(_energy - 1.0) > 0.01:
		how["energy"] = _energy
	if absf(_speed - 1.0) > 0.01:
		how["speed"] = _speed
	if _over_mode:
		how["over"] = true
	_log("action", "«%s» на %s" % [_title_of(act, id), "всех героях" if actors.size() > 1 else str(_hero_def(hero_id).get("title", hero_id))], how)
	_show_faults(id)
	_update_how()


## Where a walk tried in the workshop takes a hero (x in its frame; `way` -1 | 1): to and fro about the place it
## stood in when it first walked (moved away since: about where it stands now), 0.3 of the screen each way, the
## walls of the place kept clear of.
func _walk_target(a: Actor, way: float) -> float:
	var x: float = a.puppet.body_position().x
	if not _walk_home.has(a.id) or absf(x - float(_walk_home[a.id])) > 0.36 * SIZE.x:
		_walk_home[a.id] = x
	var far: float = 0.3 * SIZE.x
	var lo: float = a.phys.walls.x + 0.08 * SIZE.x
	var hi: float = a.phys.walls.y - 0.08 * SIZE.x
	far = minf(far, maxf((hi - lo) * 0.5, 0.0))
	_walk_home[a.id] = clampf(float(_walk_home[a.id]), lo + far, maxf(hi - far, lo + far))
	return float(_walk_home[a.id]) + way * far


## The card's buttons change the action that plays: a pick plays it again at once, the new way.
## A new action from the list: the elbow goes back to «Сам» (a forced elbow fits one action, it wrecks the next).
func _pick_action(id: String) -> void:
	if id != chosen and _elbow_say != "":
		_elbow_say = ""
		if _elbow_seg != null:
			(_elbow_seg.get_child(0) as Button).button_pressed = true
	_play(id)


func _pick_side(v: String) -> void:
	_side = v
	_dirty_state = true
	_replay()


func _pick_seat(v: String) -> void:
	_seat_pick = v
	_dirty_state = true
	_replay()


## What can be sat on here: the workshop's own crate (""), then the things of the place marked as seats ("seat" in
## its set.json: where one sits on it, a share of its height from its top).
func _seats() -> Array:
	var out: Array = [{"id": "", "title": "ящик"}]
	for pid: String in _piece_nodes:
		var pn: Dictionary = _piece_nodes[pid]
		if pid == "" or pn.get("seat", null) == null:
			continue
		var nm: Variant = pn.get("name", null)
		out.append({"id": pid, "title": str(nm.get("ru", nm.get("en", pid))) if nm is Dictionary else (str(nm) if nm != null else pid)})
	return out


func _pick_elbow(v: String) -> void:
	_elbow_say = v
	_dirty_state = true
	_replay()


func _replay() -> void:
	if chosen != "" and actions().has(chosen):
		_play(chosen)


## «Локоть» changes this action: its own arms play (not a walk, not an instrument the stage plays, not one half of
## a pair or a hand-over, whose lines are made without it).
func _elbow_works(act: Dictionary, id: String) -> bool:
	if not _has_arms(act) or (act.get("group", "") == "move" and _walks(act)):
		return false
	if id.begins_with("play_") and act.has("test_items"):
		return false
	return not (act.has("pair") or act.get("partner_only", false) or id in ["give", "receive"])


static func _has_arms(act: Dictionary) -> bool:
	for ph: Dictionary in act.get("phases", []):
		for k: String in ["arm_l", "arm_r", "arms"]:
			if ph.get(k, null) is Dictionary:
				return true
	return false


## The card says which action its buttons change, and shows only the buttons that change it.
func _update_how() -> void:
	if _how_title == null:
		return
	var some := chosen != "" and actions().has(chosen)
	_how_card.visible = some
	_how_hint.visible = not some and _help_on
	if not some:
		return
	var act: Dictionary = actions()[chosen]
	var sided: bool = act.get("params", {}).has("side")
	var elbowed: bool = _elbow_works(act, chosen)
	_side_row.visible = sided
	_elbow_row.visible = elbowed
	_how_title.text = "Как сыграть «%s»" % _title_of(act, chosen)
	_how_note.text = "Нажатие сразу переигрывает. Рука — справа или слева на экране." if sided else "Нажатие сразу переигрывает."


## THINGS for an action that needs one (its "test_items": what the engine's own check gives it): on the floor
## where the hero reaches (take, lift), in the hand (drink, put, throw, slash, the wheel), worn (an instrument:
## then it is simply the stage's "play"). Taken away again when another action is chosen.
var _props: Array = []


func _clear_props() -> void:
	for pid: String in _props:
		if items != null and items.items.has(pid):
			items.remove(pid)
	_props.clear()


func _with_props(act: Dictionary, id: String, a: Actor, line: Dictionary) -> Dictionary:
	var defs: Array = act.get("test_items", [])
	if id.begins_with("play_") and not defs.is_empty():          # an instrument: the stage hands it over and plays it
		_drop_held(a.id)                                         # (both hands on it: what was given waits till it ends)
		var l := {"who": a.id, "play": str(defs[0]["card"]), "for": 3.0, "energy": _energy, "speed": _speed}
		return l
	var main_id := ""
	# the thing is for the hand that ACTS: played on the left side, "right" in the action's file means the left hand
	# (as tools/action_check.gd does; without it the ball stood in one hand and the other one threw, the owner, 14.12)
	var left: bool = str(line.get("side", "right")) == "left"
	var arm_ch: String = "arm_l" if left else "arm_r"
	for d: Dictionary in defs:
		var slot := str(d.get("held", ""))
		if left and slot in ["right", "left"]:
			slot = "left" if slot == "right" else "right"
		if d.has("seat"):
			# «Сидит на»: a thing of the place, or ("") the crate the stage itself puts under a hero with nothing by
			# it - the same one a film gets. ("~", a test's: as a film says it, «сесть» and no more - what is near)
			if _seat_pick == "~":
				return line
			var l4 := line.duplicate()
			l4.erase("do")
			l4["sit"] = _seat_pick if _piece_nodes.has(_seat_pick) else ""
			l4["for"] = float(line.get("duration", 2.5))
			return l4
		var given := _held_pid(slot, a.id)
		if given != "" and items.items.has(given):               # the thing given in that hand plays the part (the
			if str(d["id"]) == "item":                           # coffee instead of the mug: drink drinks the coffee)
				main_id = given
			continue
		var pid := "%s_%s_%s" % [str(d["id"]), str(d["card"]), a.id]
		var x: float = a.puppet.body_position().x
		if d.has("at"):
			var at: Array = d["at"]
			var out: float = a.motion.floor_reach_x(arm_ch) if at[0] is String and at[0] == "reach" else float(at[0]) * a.motion.arm
			x += out * a.motion._sign(arm_ch)
		# (a thing on the floor stands a little NEARER than the hero: at the hero's own depth it is drawn behind the
		#  legs - the crate stood behind him and jumped to the front as he lifted it, the owner, 14.12)
		var gz: float = a.z - (0.04 * a.motion.leg if d.has("at") else 0.0)
		items.add(pid, str(d["card"]), Vector2(x, floor_y - 20.0), {"ground_z": gz}.merged(d.get("def", {})))
		if d.has("at") and not d.has("held"):
			items.face_to(pid, a.motion, arm_ch)          # (it stands the way round the acting hand will hold it)
		items.watch(a.motion)
		_props.append(pid)
		if d.has("held"):
			var hand: String = slot
			if hand == "wear":
				items.wear_now(a.motion, pid)
			else:
				items.hold_now(a.motion, "both" if hand == "both" else "hand_" + hand.left(1), pid)
		if str(d["id"]) == "item":
			main_id = pid
	var l2 := line.duplicate()
	match id:
		"take", "lift":
			l2.erase("do")
			l2["take"] = main_id
		"put":
			l2.erase("do")
			l2["put"] = true
		"throw":
			l2.erase("do")
			l2["throw"] = true
		_:
			l2["item"] = main_id
	return l2


## THE THINGS a page offers to give: the engine's (engine/items) and the world's props (world.json "props", the
## pictures in media/), each {key, title, hold, own}.
func _item_catalog() -> Array:
	var out: Array = []
	var d := DirAccess.open("res://items")
	if d != null:
		for f: String in d.get_files():
			if f.ends_with(".json"):
				var c: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://items/" + f))
				if c is Dictionary:
					out.append({"key": "lib:" + f.get_basename(), "title": str(c.get("title", f.get_basename())), "hold": str(c.get("hold", "keep")), "own": false})
	for name: String in _world_props():
		out.append({"key": "world:" + name, "title": _prop_title(name), "hold": str(_world_props()[name].get("hold", "keep")), "own": true})
	return out


func _prop_title(name: String) -> String:
	var about: Variant = _world_props().get(name, {}).get("about", {})
	return str(about.get(str(cfg.get("lang", "ru")), about.get("ru", name))) if about is Dictionary else name.get_file().get_basename()


var _items_lib: Array = []
static var _thumbs_given := false


## Each thing's picture small (a PNG as a data: URL, fitted into 128 px), for the page: {key: url}.
func _item_thumbs() -> Dictionary:
	var out := {}
	for it: Dictionary in _item_catalog():
		var key: String = it["key"]
		var img: Image = null
		if key.begins_with("lib:"):
			var tex := load("res://items/%s.png" % key.trim_prefix("lib:")) as Texture2D
			img = tex.get_image() if tex != null else null
		else:
			img = Image.load_from_file(str(cfg.get("world", "")).path_join("media").path_join(key.trim_prefix("world:")))
		if img == null or img.is_empty():
			continue
		if img.is_compressed():
			img.decompress()
		var k: float = 128.0 / maxf(img.get_width(), img.get_height())
		if k < 1.0:
			img.resize(maxi(1, int(img.get_width() * k)), maxi(1, int(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
		out[key] = "data:image/png;base64," + Marshalls.raw_to_base64(img.save_png_to_buffer())
	return out


var _props_of_world: Variant = null
func _world_props() -> Dictionary:
	if _props_of_world == null:
		_props_of_world = {}
		var w: String = str(cfg.get("world", ""))
		var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(w.path_join("world.json"))) if w != "" and FileAccess.file_exists(w.path_join("world.json")) else null
		if j is Dictionary and j.get("props", null) is Dictionary:
			for name: String in j["props"]:
				if FileAccess.file_exists(w.path_join("media").path_join(name)) and j["props"][name] is Dictionary:
					_props_of_world[name] = j["props"][name]
	return _props_of_world


var _held_pids: Array = []
func _held_pid(slot: String, who: String) -> String:
	return "given_%s_%s" % [slot, who] if slot != "" and held.get(who, {}).has(slot) else ""


## "<arg>@<hero>": the arg and [that hero]; no "@": the arg and every hero on the stage.
func _at_hero(s: String) -> Array:
	var at := s.rfind("@")
	if at >= 0:
		return [s.left(at), [s.substr(at + 1)]]
	return [s, actors.keys()]


## The given things into every hero's hands (again: whatever an action did with them, they come back).
func _put_held() -> void:
	for pid: String in _held_pids:
		if items != null and items.items.has(pid):
			items.remove(pid)
	_held_pids.clear()
	if items == null:
		return
	for a: Actor in actors.values():
		var mine: Dictionary = held.get(a.id, {})
		for slot: String in ["wear", "both", "right", "left"]:
			if not mine.has(slot):
				continue
			var key: String = str(mine[slot])
			var card := ""
			var extra := {"ground_z": a.z}
			if key.begins_with("lib:"):
				card = key.trim_prefix("lib:")
			elif key.begins_with("world:") and _world_props().has(key.trim_prefix("world:")):
				var name := key.trim_prefix("world:")
				var p: Dictionary = _world_props()[name]
				card = str(cfg.get("world", "")).path_join("media").path_join(name.get_basename())
				extra.merge({"title": _prop_title(name), "fit": p.get("fit", 0.5), "grip": p.get("grip", [0.5, 0.5]), "hold": p.get("hold", "keep"), "bounce": 0.1}, true)
			if card == "":
				continue
			var pid := _held_pid(slot, a.id)
			items.add(pid, card, a.puppet.body_position(), extra)
			items.watch(a.motion)
			if slot == "wear":
				items.wear_now(a.motion, pid)
			else:
				items.hold_now(a.motion, "both" if slot == "both" else "hand_" + slot.left(1), pid)
			_held_pids.append(pid)


func _any_playing() -> bool:
	for a: Actor in actors.values():
		for r in a.motion.runs:
			if not r.done and not str(r.id).begins_with("_") and r.id != "rest" and r.id != "put_away":
				return true
	return false


## A hero's given things off for a while (an instrument wants both hands); _put_held() brings them back.
func _drop_held(who: String) -> void:
	for slot: String in held.get(who, {}):
		var pid := _held_pid(slot, who)
		if items.items.has(pid):
			items.remove(pid)
			_held_pids.erase(pid)


## What a hero (none: the main one) has now, given or the action's: [{title, slot, given}].
func _held_now(a: Actor = null) -> Array:
	var out: Array = []
	if a == null:
		a = _main()
	if a == null or items == null:
		return out
	for pid: String in items.items:
		var it = items.items[pid]
		if it.holder != a.motion and it.wearer != a.motion:
			continue
		var slot := "wear" if it.wearer == a.motion else ("both" if it.hands.size() > 1 else ("right" if it.hands.has("hand_r") else "left"))
		out.append({"title": str(it.def.get("title", pid)), "slot": slot, "given": _held_pids.has(pid)})
	return out


## The clean switch: every hero lets everything go and goes back to rest (motion.gd play_clean); the line waits.
func _let_go() -> void:
	for a: Actor in actors.values():
		_command({"who": a.id, "play": "off"})
		a.playing.clear()
		a.going = {}
		a.motion.stop_walk()
		a.motion.play_clean({"id": "_rested", "phases": [{"time": 0.02}]})


func _rest(say := true) -> void:
	_pending = {}
	_due_lines.clear()
	_let_go()
	chosen = ""
	_mark_tile("")
	_update_how()
	if _faults != null:
		_faults.visible = false
	if say:
		_say("В покое.")


func _with_elbow(id: String) -> String:
	if _elbow_say == "":
		return id
	var copy: Dictionary = actions()[id].duplicate(true)
	copy["id"] = "_try"
	for ph: Dictionary in copy.get("phases", []):
		for k: String in ["arm_l", "arm_r", "arms"]:
			if ph.get(k, null) is Dictionary:
				ph[k]["elbow"] = _elbow_say
	actions()["_try"] = copy
	return "_try"


static func _walks(act: Dictionary) -> bool:
	for ph: Dictionary in act.get("phases", []):
		if ph.get("legs", null) is Dictionary and ph["legs"].has("walk"):
			return true
	return false


## The lines waiting for every hero to be calm, issued once they are.
func _issue_due() -> void:
	if not _due_lines.is_empty() and _pending.is_empty():
		var calm := true
		for a: Actor in actors.values():
			calm = calm and not a.motion.busy() and a.motion._gait.is_empty()
		if calm:
			for line: Dictionary in _due_lines:
				_command(line)
			_due_lines.clear()


## What plays now on the main hero, each a tile that lets it go.
func _refresh_playing() -> void:
	_issue_due()
	if _playing_box == null:
		return
	var a := _main()
	var ids: Array = []
	if a != null:
		for r in a.motion.runs:
			if not r.done and not str(r.id).begins_with("_") and r.id != "rest":
				ids.append(r)
	var sig := ",".join(ids.map(func(r) -> String: return str(r.id)))
	if _playing_box.get_meta("sig", "-") == sig:
		return
	_playing_box.set_meta("sig", sig)
	_dirty_state = true                         # (what plays is part of the state a page shows)
	for c in _playing_box.get_children():
		c.queue_free()
	if ids.is_empty():
		var none := Label.new()
		none.text = "ничего"
		none.add_theme_color_override("font_color", C_SOFT)
		_playing_box.add_child(none)
	for r in ids:
		var title: String = _title_of(actions().get(r.id, {}), str(r.id)) if actions().has(r.id) else str(r.id)
		var b := _btn(title + "   ✕", func() -> void:
			for h: Actor in actors.values():
				for rr in h.motion.runs:
					if rr.id == r.id:
						h.motion.release(rr), "Tile")
		b.tooltip_text = "отпустить"
		_playing_box.add_child(b)


## The faults the hero check found in this action on the main hero (heroes/<slug>/puppet/actions.json), in words.
func _show_faults(id: String) -> void:
	if _faults == null:
		return
	_faults.visible = false
	var h := _hero_def(hero_id)
	var f: String = str(h.get("checks", ""))
	if f == "" or not FileAccess.file_exists(f):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(f))
	if not (data is Dictionary) or not data.get("actions", {}).has(id):
		return
	var said := {}
	for r: Dictionary in data["actions"][id].get("runs", []):
		for k: String in r.get("faults", {}):
			said[FAULT_WORDS.get(k, k)] = true
	if said.is_empty():
		return
	var main: bool = data["actions"][id].get("stage1", false)
	_log("fault", "«%s» у героя «%s»: %s" % [_title_of(actions().get(id, {}), id), str(_hero_def(hero_id).get("title", hero_id)), ", ".join(said.keys())])
	_faults_text.text = "Брак у этого героя: %s. %s" % [", ".join(said.keys()),
		"Основное действие: из-за него герой не проходит проверку." if main else "Не основное: героя не валит."]
	_faults_text.add_theme_color_override("font_color", C_INK)
	_faults.visible = true


# ----------------------------------------------------------------------------- poses

## The rest pose of the main hero, in the action format (numbers only, nothing "rest").
func rest_pose(who: Actor = null) -> Dictionary:
	var a := who if who != null else _edited()
	var p := {"legs": {"drop": 0.0, "shift": 0.0, "foot_l": [0.0, 0.0], "foot_r": [0.0, 0.0]}, "body": {"lean": 0.0}, "head": 0.0}
	# (the shoulders and the head's drop are said in a pose only when moved: a pose without them is at rest there)
	for ch: String in ["arm_l", "arm_r"]:
		var at := Vector2(0.1, 0.95)
		if a != null and a.motion.rest.has(ch):
			at = MotionScript._cart(a.motion.rest[ch]["at"])
		p[ch] = {"at": [snappedf(at.x, 0.01), snappedf(at.y, 0.01)]}
	return p


## The pose on the heroes: held as a little action that owns every channel.
func _apply_pose() -> void:
	if not _frame.is_empty():
		_apply_frame()
		return
	_pending = {}
	_due_lines.clear()
	_pair_store()
	for a: Actor in actors.values():
		var mine: Dictionary = pose_now
		if row == "pair":                        # (a pair: each its own pose)
			mine = _pose_for(0 if a.id == hero_id else 1)
		var ph := _full(mine)
		ph["time"] = 0.12
		var hold := _full(mine)
		hold["time"] = 1.0
		hold["loop"] = true
		a.playing.clear()
		a.going = {}
		for r in a.motion.runs:
			if r.id != "_pose":
				r.done = true
				r.owned.clear()
		a.motion.runs = a.motion.runs.filter(func(r) -> bool: return not r.done)
		a.motion.play({"id": "_pose", "phases": [ph, hold]})
	_dirty_state = true


# ----------------------------------------------------------------------------- «Править кадр» (stage 2)

## A line of hero `a` that needs the two side by side at arm's reach (a thing handed over): as it is when they stand
## so, else a walk there first with the line after it (the same place an action for two takes: stage.gd _pair_command).
func _apart_first(a: Actor, b: Actor, line: Dictionary) -> Dictionary:
	var me: Vector2 = a.puppet.body_position()
	var them: Vector2 = _from(b, a, b.puppet.body_position())
	var k: float = space.scale_at(b.z) / maxf(space.scale_at(a.z), 0.001)
	var gap: float = 0.3 * (a.arm + b.arm * k) + _half_width(a) + _half_width(b) * k
	var want_x: float = them.x + (-gap if me.x <= them.x else gap)
	if absf(want_x - me.x) <= 0.12 * a.arm and absf(b.z - a.z) <= 0.05 * a.leg:
		return line
	return {"who": a.id, "go": (space.vx + (want_x - space.vx) * space.scale_at(a.z)) / world.x,
			"depth": b.z / maxf(space.depth, 1.0), "then": "front", "_next": line}


## The run of the chosen action on a hero (the forced-elbow copy "_try" counts; a pair's answering half has its own id).
func _run_of(a: Actor) -> Variant:
	if a == null:
		return null
	# (only the chosen action's: after a pose the stage puts the hero into «rest» - that is not what is edited)
	var ok_ids := [chosen, "_try"]
	if actions().has(chosen):
		var pr: Variant = (actions()[chosen] as Dictionary).get("pair", null)
		if pr is Dictionary and pr.has("partner"):
			ok_ids.append(str(pr["partner"]))
		for k2: String in actions():             # (the answering half chosen: the lead the other one plays)
			var p2: Variant = (actions()[k2] as Dictionary).get("pair", null)
			if p2 is Dictionary and str(p2.get("partner", "")) == chosen:
				ok_ids.append(k2)
	for r in a.motion.runs:
		if not r.done and r.id in ok_ids:
			return r
	return null


## The action's definition a run plays (the copy "_try" is the chosen one with its elbow forced).
func _def_id(run_id: String) -> String:
	return chosen if run_id == "_try" else run_id


## The phases of a definition as a hero plays them (a profile action on a frontal hero: its "front" phases).
func _def_phases_key(def: Dictionary, a: Actor) -> String:
	return "front" if def.get("view", "") == "side" and a.motion.view != "side" and def.has("front") else "phases"


## What the hero shows now, as a pose: the arms in angles (with their layers, look, wrist, shoulder) and the head.
func _capture(a: Actor) -> Dictionary:
	var ang := _in_angles({"arm_l": {"at": [0.0, 0.0]}, "arm_r": {"at": [0.0, 0.0]}}, a)
	var p := {}
	for ch: String in ["arm_l", "arm_r"]:
		var c: Variant = a.motion.chans[ch]
		var d := {"raise": float(ang[ch].get("raise", 0.0)), "elbow": float(ang[ch].get("elbow", 0.0))}
		if bool(c.now.get("front", false)):
			d["front"] = true
		var bh := str(c.now.get("behind", ""))
		if bh != "":
			d["behind"] = bh
		if bool(c.now.get("hand_front", false)):
			d["hand_front"] = true
		var lk := str(c.now.get("look", ""))
		if lk != "" and lk != "auto":
			d["look"] = lk
		if c.now.get("wrist", null) is float:
			d["wrist"] = snappedf(float(c.now["wrist"]), 1.0)
		if c.now.get("shoulder", null) is float:
			d["shoulder"] = snappedf(float(c.now["shoulder"]), 0.01)
		# a hand the step turns by «aim» (hands on hips: the back of the hand, its own angle) and one resting on the
		# body keep that while the step is edited: without them a press on a step turned the hand round (the owner, 13.12)
		if float(c.now.get("aim_w", 0.0)) > 0.5 and c.now.get("aim", null) is float:
			d["aim"] = snappedf(float(c.now["aim"]), 1.0)
		if bool(c.now.get("contact", false)):
			d["contact"] = true
		p[ch] = d
	var hc: Variant = a.motion.chans["head"]
	p["head"] = {"tilt": snappedf(float(hc.now.get("tilt", 0.0)), 1.0), "drop": snappedf(float(hc.now.get("drop", 0.0)), 0.01)}
	# the legs as the pose says them: planted (where the feet are, from their places) or free (in angles)
	var lc: Variant = a.motion.chans["legs"]
	var lg := {}
	if bool(lc.now.get("free", false)):
		for k: String in ["hip_l", "knee_l", "hip_r", "knee_r"]:
			if lc.now.get(k, null) is float:
				lg[k] = snappedf(float(lc.now[k]), 1.0)
	else:
		for f: String in ["foot_l", "foot_r"]:
			var fv: Variant = lc.now.get(f, null)
			lg[f] = [snappedf((fv as Vector2).x, 0.01), snappedf((fv as Vector2).y, 0.01)] if fv is Vector2 else [0.0, 0.0]
	for k: String in ["drop", "shift"]:
		lg[k] = snappedf(float(lc.now[k]), 0.01) if lc.now.get(k, null) is float else 0.0
	if lc.now.get("seat", null) is float:      # (seated: it stays on its seat while a hand is moved; the body's or a
		lg["seat"] = snappedf(float(lc.now["seat"]), 0.01)      # foot's dot taken, it is a plain pose again: _drag_to)
	var lf := str(lc.now.get("front", ""))
	if lf in ["l", "r"]:
		lg["front"] = lf
	p["legs"] = lg
	var bc: Variant = a.motion.chans["body"]
	var bd := {"lean": 0.0}
	for k: String in ["lean", "chest"]:
		if bc.now.get(k, null) is float:
			bd[k] = snappedf(float(bc.now[k]), 1.0)
	p["body"] = bd
	return p


## The dots on a pause of an action (the switch «Точки» on): shown, and a press on one starts «Править кадр».
func _pause_dots() -> bool:
	# (the owner, 13.12: steps go away - a chosen movement always shows its dots, playing or not; a press holds it there)
	return _dots_on and hand_cam <= 0.0 and tab == 0 and chosen != "" and _frame.is_empty() and _main() != null


func _frame_start() -> void:
	if not _frame.is_empty():
		return
	if tab != 0 or chosen == "" or not paused:
		_say("Править кадр можно на паузе действия.")
		return
	_dots_on = true            # (the frame is edited with the dots: the switch says so, it never lies - the owner, 05.12)
	var heroes := {}
	var held := _held_step()
	for a: Actor in actors.values():
		var r: Variant = _run_of(a)
		if (r == null or r.i < 0 or r.i >= r.phases.size()) and held >= 0:
			heroes[a.id] = {"run": chosen, "phase": held, "side": _side if (actions()[chosen] as Dictionary).get("params", {}).has("side") else "right",
				"loop": false, "mid": false, "cap": _capture(a)}
			continue
		if r == null or r.i < 0 or r.i >= r.phases.size():
			continue
		var lp := bool(r.phases[r.i].get("loop", false))
		var mid: bool = r.t < (minf(r.ease_time, 4.0) if lp else r.length) - 2.0 * MotionScript.DT
		heroes[a.id] = {"run": r.id, "phase": r.step(), "side": r.side, "loop": lp, "mid": mid, "cap": _capture(a)}
		r.frozen = true
	if heroes.is_empty():               # played to its end, at rest: the dots are on the puppet as it stands (13.12)
		for a0: Actor in actors.values():
			heroes[a0.id] = {"run": chosen, "phase": 0, "side": "right", "loop": false, "mid": false, "cap": _capture(a0)}
	var walking := false                       # (a walk under way: its legs are the walk's, not a pose)
	for a2: Actor in actors.values():
		walking = walking or not a2.motion._gait.is_empty()
	_frame = {"id": chosen, "step": _play_steps, "heroes": heroes, "walk": walking}
	if row == "pair":
		for k in 2:
			var hid: String = _pair_actor(k).id
			pair_pose[k] = (heroes[hid]["cap"] as Dictionary).duplicate(true) if heroes.has(hid) else _capture(_pair_actor(k))
		pose_now = pair_pose[pair_edit]
	else:
		var m: Actor = _main()
		pose_now = (heroes[m.id]["cap"] if heroes.has(m.id) else _capture(m)).duplicate(true)
	_show_mode(1)                              # (the dots; _apply_pose puts the frame's pose on)
	_log("frame", "правка кадра «%s», шаг %d" % [_title_of(actions()[chosen], chosen), int((heroes.values()[0] as Dictionary)["phase"]) + 1])
	_say("Кадр держится. Тяните точки рук и головы, меняйте кисти и слои, потом «Зафиксировать».")
	_dirty_state = true


## The frame's pose on the heroes: a little action owning the arms and the head; the action itself is held (frozen).
func _apply_frame() -> void:
	_pair_store()
	for a: Actor in actors.values():
		var mine: Dictionary = pose_now
		if row == "pair":
			mine = _pose_for(0 if a.id == hero_id else 1)
		_both_follow(a, mine)
		var full := _full(mine)
		var ph := {}
		for ch: String in (["arm_l", "arm_r", "head", "body"] if bool(_frame.get("walk", false)) else ["arm_l", "arm_r", "head", "legs", "body"]):
			if full.has(ch):
				ph[ch] = full[ch]
		var hold := ph.duplicate(true)
		ph["time"] = 0.12
		hold["time"] = 1.0
		hold["loop"] = true
		for r in a.motion.runs:
			if r.id == "_pose":
				r.done = true
				r.owned.clear()
		a.motion.runs = a.motion.runs.filter(func(r) -> bool: return not r.done)
		a.motion.play({"id": "_pose", "phases": [ph, hold]})
	_dirty_state = true


## A number of an action's step changed by d (a swing keeps its swing: its base moves); none there: set to `to`.
static func _shift(spec: Dictionary, key: String, d: float, to: float, snap: float) -> void:
	var v: Variant = spec.get(key, null)
	if v is Dictionary and (v as Dictionary).has("base"):
		v["base"] = snappedf(float(v["base"]) + d, snap)
	elif v is float or v is int:
		spec[key] = snappedf(float(v) + d, snap)
	else:
		spec[key] = snappedf(to, snap)


## «Зафиксировать»: what was changed on the frame goes into the step the pause is in; the action plays to that moment.
func _frame_fix() -> void:
	if _frame.is_empty():
		return
	_pair_store()
	var wrote: Array = []
	var notes: Array = []
	for hid: String in _frame["heroes"]:
		var e: Dictionary = _frame["heroes"][hid]
		var a: Actor = actors.get(hid, null)
		if a == null:
			continue
		var did := _def_id(str(e["run"]))
		if not actions().has(did):
			notes.append("«%s» не нашлось" % did)
			continue
		var mine: Dictionary = pose_now
		if row == "pair":
			mine = _pose_for(0 if hid == hero_id else 1)
		elif hid != _main().id:
			continue                              # (several heroes, one action: the main one's frame is the edit)
		var ed := _in_angles(mine, a)
		var cap: Dictionary = e["cap"]
		var def: Dictionary = (drafts[did] if drafts.has(did) else actions()[did]).duplicate(true)
		var pk := _def_phases_key(def, a)
		var phases: Array = def.get(pk, [])
		var pi := int(e["phase"])
		if pi < 0 or pi >= phases.size():
			continue
		var also: Array = []                         # (the other steps changed with this one: the same pose of an arm)
		var phase: Dictionary = phases[pi]
		var side := str(e["side"])
		var changed := 0
		if side != "both" and phase.has("arms"):  # (one spec for both arms, edited one by one: each its own now)
			phase["arm_l"] = (phase["arms"] as Variant)
			phase["arm_r"] = (phase["arms"] as Variant)
			if phase["arms"] is Dictionary:
				phase["arm_l"] = (phase["arms"] as Dictionary).duplicate(true)
				phase["arm_r"] = (phase["arms"] as Dictionary).duplicate(true)
			phase.erase("arms")
		for ch: String in ["arm_l", "arm_r"]:
			var key: String = ch
			if side == "left":
				key = "arm_r" if ch == "arm_l" else "arm_l"
			elif side == "both":
				key = "arms" if phase.has("arms") else "arm_r"
			var c0: Dictionary = cap.get(ch, {})
			var c1: Dictionary = ed.get(ch, {}) if ed.get(ch, null) is Dictionary else {}
			var was: Variant = phase.get(key, null)
			var spec: Dictionary = (was as Dictionary).duplicate(true) if was is Dictionary else {}
			var n0 := changed
			var arm_set := false                     # (the arm put somewhere else: the steps holding the same pose follow)
			var dr := float(c1.get("raise", c0["raise"])) - float(c0["raise"])
			var de := float(c1.get("elbow", c0["elbow"])) - float(c0["elbow"])
			if absf(dr) >= 2.0 or absf(de) >= 2.0:
				if spec.has("at") or not (spec.has("raise") or spec.has("elbow")):
					var at_was: Variant = spec.get("at", null)
					if at_was is Dictionary and (at_was as Dictionary).has("to"):
						notes.append("рука шла к месту «%s»: теперь она в углах" % str(at_was["to"]))
					spec.erase("at")
					var sw: Array = _swing_in_angles(a, ch, snappedf(float(c1.get("raise", c0["raise"])), 1.0), snappedf(float(c1.get("elbow", c0["elbow"])), 1.0), at_was)
					spec["raise"] = sw[0]
					spec["elbow"] = sw[1]
					arm_set = true
				else:
					if spec.get("elbow", null) is String:
						spec.erase("elbow")
					_shift(spec, "raise", dr, float(c1.get("raise", 0.0)), 1.0)
					_shift(spec, "elbow", de, float(c1.get("elbow", 0.0)), 1.0)
					arm_set = true
				changed += 1
			var dw := float(c1.get("wrist", c0.get("wrist", 0.0))) - float(c0.get("wrist", 0.0))
			if absf(dw) >= 2.0:
				_shift(spec, "wrist", dw, float(c1.get("wrist", 0.0)), 1.0)
				changed += 1
			var dsh := float(c1.get("shoulder", c0.get("shoulder", 0.0))) - float(c0.get("shoulder", 0.0))
			if absf(dsh) >= 0.01:
				_shift(spec, "shoulder", dsh, float(c1.get("shoulder", 0.0)), 0.01)
				changed += 1
			for f: String in ["front", "hand_front"]:
				if bool(c1.get(f, false)) != bool(c0.get(f, false)):
					if bool(c1.get(f, false)):
						spec[f] = true
					else:
						spec.erase(f)
					changed += 1
			if str(c1.get("behind", "")) != str(c0.get("behind", "")):
				if str(c1.get("behind", "")) != "":
					spec["behind"] = str(c1["behind"])
				else:
					spec.erase("behind")
				changed += 1
			# the card's hand (a ready one, or one of its own) and its sleeve: into the step, and off the card
			var hc: Dictionary = hand_custom.get(hid, {}).get(ch, {})
			if not hc.is_empty():
				var hn := str(hc.get("name", "own"))
				if hn == "own" or hn == "" or not HAND3D_GD.LOOKS.has(hn) or hn.begins_with(did + "_hand"):
					var hands: Dictionary = def.get("hands", {})
					hn = "%s_hand%d" % [did, hands.size() + 1]
					var body: Dictionary = hc.duplicate(true)
					body.erase("name")
					hands[hn] = body
					def["hands"] = hands
					HAND3D_GD.LOOKS[hn] = body
				spec["look"] = hn
				hand_custom[hid].erase(ch)
				changed += 1
			var hl := str(hand_layer.get(hid, {}).get(ch, ""))
			if hl in ["over", "under"]:
				if hl == "over":
					spec["hand_front"] = true
				else:
					spec.erase("hand_front")
				hand_layer[hid].erase(ch)
				changed += 1
			if changed > n0:
				phase[key] = spec
				if arm_set and was is Dictionary:
					var base_r := float(_base_of(spec["raise"]))
					var base_e := float(_base_of(spec["elbow"]))
					for pj in range(pi + 1, phases.size()):
						if not (phases[pj] is Dictionary):
							continue
						var oph: Dictionary = phases[pj]
						var both: bool = not oph.has(key) and key != "arms" and oph.get("arms", null) is Dictionary
						var ov: Variant = oph.get("arms" if both else key, null)
						if ov is Dictionary and _same_place(ov, was):
							var o2: Dictionary = (ov as Dictionary).duplicate(true)
							var oa: Variant = o2.get("at", null)
							if oa is Dictionary and bool((oa as Dictionary).get("circle", false)):
								continue                         # (round and round: not a place)
							if oa != null:
								o2.erase("at")
								var sw2: Array = _swing_in_angles(a, ch, base_r, base_e, oa)
								o2["raise"] = sw2[0]
								o2["elbow"] = sw2[1]
							else:
								o2["raise"] = _pose_with_swing(base_r, ov.get("raise", null))
								o2["elbow"] = _pose_with_swing(base_e, ov.get("elbow", null))
							if both:                              # (one spec for both arms: each its own now)
								var oth: String = "arm_l" if key == "arm_r" else "arm_r"
								oph[oth] = (ov as Dictionary).duplicate(true)
								oph.erase("arms")
							oph[key] = o2
							if not pj in also:
								also.append(pj)
		if not bool(_frame.get("walk", false)):
			changed += _fix_legs(phase, cap.get("legs", {}), mine.get("legs", {}) if mine.get("legs", null) is Dictionary else {}, side, a)
		var b0: Dictionary = cap.get("body", {})
		var b1: Dictionary = mine.get("body", {}) if mine.get("body", null) is Dictionary else {}
		for bk: String in ["lean", "chest"]:
			var db := float(b1.get(bk, b0.get(bk, 0.0))) - float(b0.get(bk, 0.0))
			if absf(db) < 2.0:
				continue
			var to_b := float(b1.get(bk, 0.0))
			if side == "left" and a.motion.view != "side":
				db = -db
				to_b = -to_b
			var bw: Variant = phase.get("body", null)
			var bs: Dictionary = (bw as Dictionary).duplicate(true) if bw is Dictionary else {}
			_shift(bs, bk, db, to_b, 1.0)
			phase["body"] = bs
			changed += 1
		var dt := _head_tilt(ed) - float(cap["head"]["tilt"])
		if absf(dt) >= 2.0:
			if side == "left" and a.motion.view != "side":
				dt = -dt
			var hv: Variant = phase.get("head", null)
			if hv is Dictionary and not (hv as Dictionary).has("base"):
				var hd: Dictionary = (hv as Dictionary).duplicate(true)
				_shift(hd, "tilt", dt, dt, 1.0)
				phase["head"] = hd
			elif hv is Dictionary:
				hv["base"] = snappedf(float(hv["base"]) + dt, 1.0)
			elif hv is float or hv is int:
				phase["head"] = snappedf(float(hv) + dt, 1.0)
			else:
				phase["head"] = snappedf(dt, 1.0)
			changed += 1
		if changed == 0:
			continue
		phases[pi] = phase
		def[pk] = phases
		if not _draft_orig.has(did):
			_draft_orig[did] = (actions()[did] as Dictionary).duplicate(true)
		drafts[did] = def
		actions()[did] = def
		_draft_n[did] = int(_draft_n.get(did, 0)) + 1
		var marks: Array = _draft_steps.get(did, [])
		for sj: int in [pi] + also:
			if not sj in marks:
				marks.append(sj)
		_draft_steps[did] = marks
		also.sort()
		wrote.append("«%s» шаг %d%s (%s)" % [_title_of(def, did), pi + 1, (" и с ним " + ", ".join(also.map(func(x: int) -> String: return str(x + 1)))) if not also.is_empty() else "", str(_hero_def(hid).get("title", hid))])
	_hand_apply()
	if wrote.is_empty():
		_say("Ничего не изменилось: подвиньте руку, голову, кисть или слой.")
		return
	_log("frame", "зафиксировано: %s%s" % [", ".join(wrote), ("; " + "; ".join(notes)) if not notes.is_empty() else ""])
	_publish_catalog()
	var m: Actor = _main()
	var me: Dictionary = _frame["heroes"].get(m.id, _frame["heroes"].values()[0]) if m != null else _frame["heroes"].values()[0]
	_frame = {}
	_seek_to(int(me["phase"]))
	_say("Зафиксировано: %s. Действие на конце этого шага, с правкой." % ", ".join(wrote))


## A pair of numbers ([x, y]: a foot) of a step moved by (dx, dy); a swing's base moves; none there: set to `to`.
static func _shift_pair(spec: Dictionary, key: String, dx: float, dy: float, to: Variant) -> void:
	var v: Variant = spec.get(key, null)
	if v is Dictionary and (v as Dictionary).get("base", null) is Array:
		var b: Array = v["base"]
		v["base"] = [snappedf(float(b[0]) + dx, 0.01), snappedf(float(b[1]) + dy, 0.01)]
	elif v is Array and (v as Array).size() >= 2:
		spec[key] = [snappedf(float(v[0]) + dx, 0.01), snappedf(float(v[1]) + dy, 0.01)]
	elif to is Array:
		spec[key] = [snappedf(float(to[0]), 0.01), snappedf(float(to[1]), 0.01)]


## The legs changed on the frame, into the step: the feet, the knees and hips, how low, how far over, which in front.
## (In screen terms both ways; an action played for the left side gets them mirrored.) The number of changes.
func _fix_legs(phase: Dictionary, l0: Dictionary, l1: Dictionary, side: String, a: Actor) -> int:
	if side == "left":
		l0 = a.motion._mirror_legs(l0)
		l1 = a.motion._mirror_legs(l1)
	var lw: Variant = phase.get("legs", null)
	var ls: Dictionary = (lw as Dictionary).duplicate(true) if lw is Dictionary else {}
	var n := 0
	var angles := ["hip_l", "knee_l", "hip_r", "knee_r"]
	var free0 := l0.has("hip_l")
	var free1 := l1.has("hip_l")
	if free1 and not free0:                    # (pulled off the floor or by a knee: the legs in angles now)
		for k: String in angles:
			if l1.has(k):
				ls[k] = snappedf(float(l1[k]), 1.0)
		ls.erase("foot_l")
		ls.erase("foot_r")
		n += 1
	elif free0 and not free1:                  # (pulled down into a squat: the feet on the floor again)
		for k: String in angles + ["hip", "knee"]:
			ls.erase(k)
		for f: String in ["foot_l", "foot_r"]:
			ls[f] = l1.get(f, [0.0, 0.0])
		n += 1
	else:
		for k: String in angles:
			var d := float(l1.get(k, l0.get(k, 0.0))) - float(l0.get(k, 0.0))
			if absf(d) >= 2.0:
				_shift(ls, k, d, float(l1.get(k, 0.0)), 1.0)
				n += 1
		for f: String in ["foot_l", "foot_r"]:
			if l1.get(f, null) is Array and l0.get(f, null) is Array:
				var dx := float(l1[f][0]) - float(l0[f][0])
				var dy := float(l1[f][1]) - float(l0[f][1])
				if absf(dx) >= 0.02 or absf(dy) >= 0.02:
					_shift_pair(ls, f, dx, dy, l1[f])
					n += 1
	for k: String in ["drop", "shift"]:
		var d2 := float(l1.get(k, l0.get(k, 0.0))) - float(l0.get(k, 0.0))
		if absf(d2) >= 0.02:
			_shift(ls, k, d2, float(l1.get(k, 0.0)), 0.01)
			n += 1
	if str(l1.get("front", "")) != str(l0.get("front", "")):
		if str(l1.get("front", "")) in ["l", "r"]:
			ls["front"] = str(l1["front"])
		else:
			ls.erase("front")
		n += 1
	if n > 0:
		phase["legs"] = ls
	return n


## «Обе»: one action for both arms (the second mirrors the first): on a frame the arm moved last is copied onto the
## other one, so what is seen is what is written.
func _both_follow(a: Actor, mine: Dictionary) -> void:
	var e: Dictionary = _frame.get("heroes", {}).get(a.id, {})
	if str(e.get("side", "")) != "both" or not (mine.get("arm_l", null) is Dictionary and mine.get("arm_r", null) is Dictionary):
		return
	var last: Dictionary = _frame.get("last_arms", {})
	var sl := JSON.stringify(mine["arm_l"])
	var sr := JSON.stringify(mine["arm_r"])
	var src := ""
	if last.has("arm_l") and sl != str(last["arm_l"]) and sr == str(last["arm_r"]):
		src = "arm_l"
	elif last.has("arm_r") and sr != str(last["arm_r"]) and sl == str(last["arm_l"]):
		src = "arm_r"
	if src != "":
		var dst := "arm_r" if src == "arm_l" else "arm_l"
		var copy: Dictionary = (mine[src] as Dictionary).duplicate(true)
		copy.erase("front")                      # (over the other arm: one of them only)
		if (mine[dst] as Dictionary).has("front"):
			copy["front"] = mine[dst]["front"]
		mine[dst] = copy
		for k: String in hand_custom.get(a.id, {}).keys():   # (and the card's hand: the same on both)
			pass
	_frame["last_arms"] = {"arm_l": JSON.stringify(mine["arm_l"]), "arm_r": JSON.stringify(mine["arm_r"])}


## Out of the frame: the action from its start, fast, up to that moment (held there when `hold`), the arms its own.
func _frame_replay(hold: bool) -> void:
	var back := int(_frame.get("step", _play_steps))
	var id: String = str(_frame.get("id", chosen))
	_frame = {}
	_show_mode(0)
	_play(id)
	_set_paused(hold)
	_resume_at = back
	_dirty_state = true


## A walk (a gait across the stage), not a pose played on the spot.
func _is_walk(id: String) -> bool:
	return actions().has(id) and str(actions()[id].get("group", "")) == "move" and _walks(actions()[id])


## «К шагу N»: the action from its start up to the end of its step n (a repeating step: once it has got there).
func _seek_to(n: int) -> void:
	if chosen == "" or not actions().has(chosen):
		return
	if _is_walk(chosen):
		return
	var id := chosen
	_frame = {}
	if tab != 0:
		_show_mode(0)
	_play(id)
	_set_paused(true)
	_seek = {"phase": n}
	_resume_at = 1 << 30
	_dirty_state = true


## The chosen action played to its end and held (a pose): its last step (none: -1). A walk or a return to rest ends
## somewhere else: not held.
func _held_step() -> int:
	if chosen == "" or _stopped or _play_steps < 2 or not actions().has(chosen) or _main() == null:
		return -1
	var def: Dictionary = actions()[chosen]
	var phs: Array = def.get(_def_phases_key(def, _main()), [])
	if phs.is_empty() or _run_of(_main()) != null:
		return -1
	var last: Variant = phs[-1]
	if last is Dictionary and (str(last.get("name", "")) == "return" or (last as Dictionary).values().has("rest")):
		return -1
	return phs.size() - 1


func _seek_reached() -> bool:
	if _play_steps > 60 * 90:
		return true
	var r: Variant = _run_of(_main())
	if r == null:
		if not _due_lines.is_empty() or not _pending.is_empty():
			return false                         # (its lines wait for the hero to come to rest: not begun yet)
		return _play_steps > 30                  # (its lines not issued yet, or it is over)
	var n := int(_seek["phase"])
	if not r.src.is_empty() and r.src.has(n):    # (a repeated set: the step the first time it comes)
		n = r.src.find(n)
	if r.i > n:
		return true
	if r.i < n or r.i >= r.phases.size():
		return false
	if bool(r.phases[r.i].get("loop", false)):
		return r.t >= minf(minf(r.ease_time, 4.0), r.length - 1.5 * MotionScript.DT)
	return r.t >= r.length - 1.5 * MotionScript.DT


## Two specs of an arm hold it in the SAME place (whatever swings there, however long it takes): the same place of a
## thing or of the body, or the same angles.
static func _same_place(a: Dictionary, b: Dictionary) -> bool:
	var ka := _place_key(a)
	return ka != "" and ka == _place_key(b)


## An arm put in angles (raise, elbow: degrees) that swung round its place (`at`: { "amp": [x, y], "rate", "phase" },
## arm lengths): the same to-and-fro of the wrist as a swing of the two angles - [raise, elbow], each a number or
## { base, amp, rate, phase }. No swing there: the numbers.
static func _swing_in_angles(a: Actor, ch: String, raise: float, elbow: float, at: Variant) -> Array:
	if not (at is Dictionary) or not ((at as Dictionary).get("amp", null) is Array) or bool((at as Dictionary).get("circle", false)):
		return [raise, elbow]
	var c: Variant = a.puppet.chains["hand_" + ch.right(1)]
	var a1: float = c.l1 / (c.l1 + c.l2)
	var a2: float = 1.0 - a1
	var r0 := deg_to_rad(raise)
	var e0 := deg_to_rad(elbow)
	var amp := Vector2(float(at["amp"][0]), float(at["amp"][1]))
	# (how the wrist moves as each angle grows: motion.gd _from_angles)
	var jr := Vector2(a1 * cos(r0) + a2 * cos(r0 + e0), -(a1 * sin(r0) + a2 * sin(r0 + e0)))
	var je := Vector2(a2 * cos(r0 + e0), -a2 * sin(r0 + e0))
	var det := jr.x * je.y - jr.y * je.x
	var dr := 0.0
	var de := 0.0
	if absf(det) < 0.03:                              # (a straight arm: the forearm alone)
		de = amp.dot(je) / maxf(je.length_squared(), 0.0001)
	else:
		dr = (amp.x * je.y - amp.y * je.x) / det
		de = (jr.x * amp.y - jr.y * amp.x) / det
	var out: Array = [raise, elbow]
	var amps: Array = [clampf(rad_to_deg(dr), -40.0, 40.0), clampf(rad_to_deg(de), -60.0, 60.0)]
	for i in 2:
		if absf(float(amps[i])) >= 0.5:
			var d := {"base": out[i], "amp": snappedf(float(amps[i]), 0.5), "rate": float(at.get("rate", 1.0))}
			if at.has("phase"):
				d["phase"] = float(at["phase"])
			out[i] = d
	return out


## A value's middle: a swing's base, or the value itself.
static func _base_of(v: Variant) -> Variant:
	return (v as Dictionary).get("base", 0.0) if v is Dictionary else v


## Where a spec holds an arm, as a word to compare (a swing's middle is its place): "" = it says no place.
static func _place_key(s: Dictionary) -> String:
	var at: Variant = s.get("at", null)
	if at is Dictionary and (at as Dictionary).has("to"):
		var d: Dictionary = at
		return "to %s %s %.3f %.3f %s" % [str(d["to"]), str(d.get("on", "")), float(d.get("dx", 0.0)), float(d.get("dy", 0.0)), str(d.get("carry", ""))]
	if at is Dictionary and (at as Dictionary).get("base", null) is Array:
		at = (at as Dictionary)["base"]
	if at is Array and (at as Array).size() >= 2:
		return "at %.2f %.2f" % [float(at[0]), float(at[1])]
	if at != null or not s.has("raise"):
		return ""
	var out := "ang"
	for k: String in ["raise", "elbow"]:
		var v: Variant = s.get(k, 0.0)
		if v is Dictionary:
			v = (v as Dictionary).get("base", 0.0)
		if not (v is float or v is int):
			return ""
		out += " %.0f" % float(v)
	return out


## «Копировать позу»: step n of the chosen action takes the pose of step `from` (-1: the one before it) - the pose
## the puppet HAS on that step (what the steps up to it say: arms, head, body, legs); its own time, repeat, name
## stay, and so does its own SWING of a channel (a repeat that strums goes on strumming, in the new place).
func _step_inherit(n: int, from: int = -1) -> void:
	var m := _main()
	if chosen == "" or not actions().has(chosen) or m == null:
		return
	var did := chosen
	var def: Dictionary = (drafts[did] if drafts.has(did) else actions()[did]).duplicate(true)
	var pk := _def_phases_key(def, m)
	var phases: Array = def.get(pk, [])
	if from < 0:
		from = n - 1
	if n < 0 or n >= phases.size() or from < 0 or from >= phases.size() or from == n or not (phases[n] is Dictionary and phases[from] is Dictionary):
		_say("Такого шага нет.")
		return
	var prev := {}
	for i in from + 1:
		if phases[i] is Dictionary:
			var ph: Dictionary = (phases[i] as Dictionary).duplicate(true)
			_split_arms(ph)
			for k: String in ph:
				if not k in ["time", "loop", "name", "ease", "say", "sound"]:
					prev[k] = ph[k]
	var out: Dictionary = (phases[n] as Dictionary).duplicate(true)
	_split_arms(out)
	for k: String in prev:
		out[k] = _pose_with_swing(_still(prev[k]), out.get(k, null))
	phases[n] = out
	def[pk] = phases
	_draft_put(did, def, n)
	_log("frame", "«%s» шаг %d: поза как у шага %d" % [_title_of(def, did), n + 1, from + 1])
	_publish_catalog()
	_seek_to(n)
	_say("Шаг %d: поза как у шага %d. Правьте её дальше." % [n + 1, from + 1])


## «+ шаг» (the owner, 13.12: a step added to a ready movement): a new step after step n, standing in the pose the
## movement has reached there (every channel still, as «поза как у шага» does); the dots then change it. A step that
## repeats or only goes back to rest is never followed by a pose: the new one goes before it. Pairs: not yet (their
## two halves would part).
func _step_add(n: int) -> void:
	var m := _main()
	if chosen == "" or not actions().has(chosen) or m == null:
		return
	var did := chosen
	var def: Dictionary = (drafts[did] if drafts.has(did) else actions()[did]).duplicate(true)
	if def.has("pair") or def.get("partner_only", false) or def.get("group", "") == "two":
		_say("В движение вдвоём шаг пока не добавить.")
		return
	var pk := _def_phases_key(def, m)
	var phases: Array = def.get(pk, [])
	if phases.is_empty():
		_say("У этого движения нет шагов.")
		return
	if n < 0 or n >= phases.size():
		n = phases.size() - 1
	var at := n + 1
	while at - 1 >= 0 and phases[at - 1] is Dictionary and (bool(phases[at - 1].get("loop", false)) or str(phases[at - 1].get("name", "")) == "return"):
		at -= 1                                 # (after a repeat or the way back the pose would never be reached)
	var pose := {}
	for i in at:
		if phases[i] is Dictionary:
			var ph: Dictionary = (phases[i] as Dictionary).duplicate(true)
			_split_arms(ph)
			for k: String in ph:
				if not k in ["time", "loop", "name", "ease", "say", "sound", "hold"]:
					pose[k] = _still(ph[k])
	var src: Dictionary = phases[at - 1] if at > 0 and phases[at - 1] is Dictionary else {}
	var step := {"time": snappedf(clampf(float(src.get("time", 0.5)), 0.2, 1.5), 0.05), "ease": "inout"}
	step.merge(pose)
	phases.insert(at, step)
	def[pk] = phases
	if def.get("repeats", null) is Array:      # (the repeated steps after it move one on)
		var sets: Array = []
		for g: Variant in def["repeats"]:
			if g is Dictionary:
				var g2: Dictionary = (g as Dictionary).duplicate(true)
				if int(g2.get("from", 0)) >= at:
					g2["from"] = int(g2["from"]) + 1
				if int(g2.get("to", 0)) >= at:
					g2["to"] = int(g2["to"]) + 1
				sets.append(g2)
		def["repeats"] = sets
	var marks: Array = []
	for j: Variant in _draft_steps.get(did, []):
		marks.append(int(j) + 1 if int(j) >= at else int(j))
	_draft_steps[did] = marks
	_draft_put(did, def, at)
	_log("frame", "«%s»: новый шаг %d (поза как в конце шага %d)" % [_title_of(def, did), at + 1, at])
	_publish_catalog()
	_seek_to(at)
	_say("Добавлен шаг %d: пока поза как у шага %d. Потяните точки." % [at + 1, at] if at > 0 else "Добавлен шаг 1. Потяните точки.")


## «Копия»: the chosen action, edits and all, as a new one (id `<id>_2`, `_3` …, title «<title> 2»), chosen; a draft
## till «Сохранить» (then it is a file like any other), «Отменить» takes it away.
func _action_copy() -> void:
	if chosen == "" or not actions().has(chosen):
		return
	var from := chosen
	var def: Dictionary = (drafts[from] if drafts.has(from) else actions()[from]).duplicate(true)
	if def.has("pair") or def.get("partner_only", false):
		_say("Движение вдвоём пока не скопировать.")
		return
	var base := RegEx.create_from_string("_\\d+$").sub(from, "")
	var lib := ProjectSettings.globalize_path("res://actions")
	var k := 2
	while actions().has("%s_%d" % [base, k]) or FileAccess.file_exists(lib.path_join("%s_%d.json" % [base, k])):
		k += 1
	var nid := "%s_%d" % [base.left(36), k]
	var title := RegEx.create_from_string(" \\d+$").sub(_title_of(def, from), "")
	def["id"] = nid
	def["title"] = "%s %d" % [title, k]
	def.erase("author")
	actions()[nid] = def
	drafts[nid] = def
	_draft_copy[nid] = from
	_draft_n[nid] = 1
	_draft_steps[nid] = []
	_log("frame", "копия «%s» → «%s» (%s)" % [_title_of(def, from), def["title"], nid])
	_publish_catalog()
	_frame = {}
	_show_mode(0)
	_play(nid)
	_say("Сделана копия: «%s». Правьте её; «Сохранить» запишет новое движение." % def["title"])


## "arms" (both the same) said apart: arm_l and arm_r.
static func _split_arms(d: Dictionary) -> void:
	if d.has("arms"):
		for ak: String in ["arm_l", "arm_r"]:
			if not d.has(ak):
				d[ak] = (d["arms"] as Dictionary).duplicate(true) if d["arms"] is Dictionary else d["arms"]
		d.erase("arms")


## A changed action kept as a draft (till «Сохранить» or «Отменить»); `n`: the step that changed (-1: none of them).
func _draft_put(did: String, def: Dictionary, n: int) -> void:
	if not _draft_orig.has(did):
		_draft_orig[did] = (actions()[did] as Dictionary).duplicate(true)
	drafts[did] = def
	actions()[did] = def
	_draft_n[did] = int(_draft_n.get(did, 0)) + 1
	var marks: Array = _draft_steps.get(did, [])
	if n >= 0 and not n in marks:
		marks.append(n)
	_draft_steps[did] = marks


## «Повторять шаги a..b k раз» (counted from 0, both ends in; k < 2: the steps play once again) in a list of sets:
## the sets the new one touches give way to it.
static func repeats_set(list: Array, a: int, b: int, k: int, n: int) -> Array:
	var out: Array = []
	a = clampi(a, 0, n - 1)
	b = clampi(b, a, n - 1)
	for g: Variant in list:
		if g is Dictionary and (int(g.get("to", -1)) < a or int(g.get("from", -1)) > b):
			out.append(g)
	if k > 1 and n > 0:
		out.append({"from": a, "to": b, "times": mini(k, 50)})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["from"]) < int(y["from"]))
	return out


## The sets for the page: steps counted from 1.
static func _repeats_out(list: Variant) -> Array:
	var out: Array = []
	if list is Array:
		for g: Variant in list:
			if g is Dictionary:
				out.append({"from": int(g.get("from", 0)) + 1, "to": int(g.get("to", 0)) + 1, "times": int(g.get("times", 1))})
	return out


## «Повторять шаги» of the chosen action (a draft, as a changed step is).
func _action_repeat(a: int, b: int, k: int) -> void:
	var m := _main()
	if chosen == "" or not actions().has(chosen) or m == null:
		return
	var did := chosen
	var def: Dictionary = (drafts[did] if drafts.has(did) else actions()[did]).duplicate(true)
	var n: int = (def.get("phases", []) as Array).size()
	if _def_phases_key(def, m) != "phases" or a < 0 or b < a or b >= n:
		_say("Такие шаги не повторить.")
		return
	var sets := repeats_set(def.get("repeats", []), a, b, k, n)
	if sets.is_empty():
		def.erase("repeats")
	else:
		def["repeats"] = sets
	_draft_put(did, def, -1)
	_log("frame", "«%s»: шаги %d–%d %s" % [_title_of(def, did), a + 1, b + 1, ("повторяются %d раз" % k) if k > 1 else "играют один раз"])
	_publish_catalog()
	_say("Шаги %d–%d: %s." % [a + 1, b + 1, ("по %d раз" % k) if k > 1 else "один раз"])


## A channel's value with nothing swinging in it: every swing ({ base, amp, rate }) is its middle, a swing about a
## place of a thing ({ to, amp, rate }) is the place.
static func _still(p: Variant) -> Variant:
	if not (p is Dictionary):
		return (p as Array).duplicate(true) if p is Array else p
	var d: Dictionary = p
	if d.has("amp"):
		if d.has("to"):
			var place := d.duplicate(true)
			for k: String in ["amp", "rate", "phase", "circle"]:
				place.erase(k)
			return place
		var mid: Variant = d.get("base", 0.0)
		return (mid as Array).duplicate(true) if mid is Array else mid
	var out := {}
	for k2: String in d:
		out[k2] = _still(d[k2])
	return out


## A channel's pose `p` (of the step before) with the swing of `own` (this step's) on it, where it has one.
static func _pose_with_swing(p: Variant, own: Variant) -> Variant:
	var out: Variant = (p as Dictionary).duplicate(true) if p is Dictionary else ((p as Array).duplicate(true) if p is Array else p)
	if not (own is Dictionary):
		return out
	var od: Dictionary = own
	if od.has("amp"):                               # (this step swings the value itself)
		if out is Dictionary and (out as Dictionary).has("amp"):
			return out
		var sw := {}
		for k: String in ["amp", "rate", "phase"]:
			if od.has(k):
				sw[k] = od[k]
		if out is Dictionary and (out as Dictionary).has("to"):   # (a place of a thing: the swing goes on there)
			(out as Dictionary).merge(sw, true)
			return out
		if out is Dictionary and (out as Dictionary).has("base"):
			(out as Dictionary).merge(sw, true)
			return out
		if out is float or out is int or out is Array:
			sw["base"] = out
			return sw
		return out
	if out is Dictionary:                           # (a channel of several values: an arm's "at", "raise", a leg's "drop")
		for k2: String in od:
			if od[k2] is Dictionary and (od[k2] as Dictionary).has("amp"):
				out[k2] = _pose_with_swing(out[k2], od[k2]) if (out as Dictionary).has(k2) else (od[k2] as Dictionary).duplicate(true)
	return out


## An edited action back as it was (not saved: nothing to undo on disk).
func _draft_undo(id: String) -> void:
	if _draft_copy.has(id):                     # (a copy never saved: it goes, its original is chosen again)
		var from: String = _draft_copy[id]
		_draft_copy.erase(id)
		actions().erase(id)
		drafts.erase(id)
		_draft_n.erase(id)
		_draft_saved.erase(id)
		_draft_steps.erase(id)
		_log("frame", "копия «%s» убрана" % id)
		_publish_catalog()
		if chosen == id:
			_frame = {}
			_show_mode(0)
			_play(from)
		return
	if not _draft_orig.has(id):
		return
	actions()[id] = _draft_orig[id]
	drafts.erase(id)
	_draft_orig.erase(id)
	_draft_n.erase(id)
	_draft_saved.erase(id)
	_draft_steps.erase(id)
	_log("frame", "правки «%s» отменены" % id)
	_publish_catalog()
	if chosen == id:
		var back := _play_steps
		var was_paused := paused
		_frame = {}
		_show_mode(0)
		_play(id)
		if was_paused:
			_set_paused(true)
			_resume_at = back


func _overlay_drafts() -> void:
	for id: String in drafts:
		actions()[id] = drafts[id]


func _frame_state(st: Dictionary) -> void:
	var m := _main()
	if not _frame.is_empty():
		var e: Dictionary = _frame["heroes"].get(m.id if m != null and _frame["heroes"].has(m.id) else _frame["heroes"].keys()[0], {})
		st["frame"] = {"id": _frame["id"], "phase": int(e.get("phase", 0)), "loop": bool(e.get("loop", false)), "mid": bool(e.get("mid", false)), "heroes": _frame["heroes"].keys(), "both": str(e.get("side", "")) == "both", "walk": bool(_frame.get("walk", false))}
	else:
		st["frame"] = null
	# the chosen action's steps (the chips «шаг 1 2 3»), and the one it is in now
	var steps: Array = []
	if chosen != "" and actions().has(chosen) and m != null:
		var def: Dictionary = actions()[chosen]
		for ph: Variant in def.get(_def_phases_key(def, m), []):
			if ph is Dictionary:
				var holds := false                      # (it says a pose of its own, not only «back to rest»)
				for hk: String in ["arms", "arm_l", "arm_r"]:
					holds = holds or ph.get(hk, null) is Dictionary
				steps.append({"name": str(ph.get("name", "")), "loop": bool(ph.get("loop", false)), "time": float(ph.get("time", 0.5)), "holds": holds})
	st["steps"] = steps
	st["takes"] = _takes.map(func(t: Dictionary) -> Dictionary: return {"n": int(t["n"]), "seconds": float(t["seconds"])})
	st["recording"] = _rec_on
	st["repeats"] = _repeats_out((actions()[chosen] as Dictionary).get("repeats", []) if chosen != "" and actions().has(chosen) else [])
	st["loops"] = _repeats_out(pose_loops)
	st["walks"] = _is_walk(chosen)
	if m != null:                                # (where the feet stand: a walk is checked by it)
		var fl: Vector2 = m.motion.foot_home.get("foot_l", Vector2.ZERO)
		var fr: Vector2 = m.motion.foot_home.get("foot_r", Vector2.ZERO)
		st["feet"] = {"l": [snappedf(fl.x, 0.1), snappedf(fl.y, 0.1)], "r": [snappedf(fr.x, 0.1), snappedf(fr.y, 0.1)],
			"body": snappedf(m.puppet.body_position().x, 0.1), "swing": str(m.motion._gait.get("swing", "")), "leg": snappedf(m.leg, 0.1)}
	var r: Variant = _run_of(m) if tab == 0 else null
	st["step_now"] = r.step() if r != null and r.i < r.phases.size() else (int(st["frame"]["phase"]) if st["frame"] != null else (_held_step() if tab == 0 else -1))
	var dr := {}
	for id: String in drafts:
		dr[id] = {"n": int(_draft_n.get(id, 0)), "saved": int(_draft_saved.get(id, -1)) == int(_draft_n.get(id, 0)), "title": _title_of(drafts[id], id),
			"steps": _draft_steps.get(id, [])}
	st["drafts"] = dr
	st["view_zoom"] = view_zoom


## The pose with its arms said in ANGLES, read from the hero as it stands now (what the person sees is what is
## kept: the elbow's side is in the numbers, so the pose is the same on a tall hero and a short one).
func _in_angles(pose: Dictionary, who: Actor = null) -> Dictionary:
	var out := pose.duplicate(true)
	var a := who if who != null else _edited()
	if a == null:
		return out
	for ch: String in ["arm_l", "arm_r"]:
		if not (out.get(ch, null) is Dictionary) or out[ch].has("raise"):
			continue
		var c: Variant = a.puppet.chains["hand_" + ch.right(1)]
		var s: float = a.motion._sign(ch)
		var up: float = (a.puppet.joint_position(c.b.name) - a.puppet.joint_position(c.a.name)).angle()
		var fo: float = (a.puppet.joint_position(c.end.name) - a.puppet.joint_position(c.b.name)).angle()
		out[ch]["raise"] = snappedf(rad_to_deg(wrapf((PI / 2.0 - up) * s, -PI, PI)), 1.0)
		out[ch]["elbow"] = snappedf(rad_to_deg(wrapf((up - fo) * s, -PI, PI)), 1.0)
		out[ch].erase("at")
	return out


var _bend: Dictionary = {}           # arm -> the side its elbow is bent to while its hand is dragged (1 / -1)


## Where the elbow is for a hand at `target`: two bones from the shoulder, the elbow on the `bend` side of the
## line from the shoulder to the hand (out of reach: the arm straight toward it).
static func _ik_elbow(sh: Vector2, target: Vector2, l1: float, l2: float, bend: float) -> Vector2:
	var d: float = clampf(sh.distance_to(target), absf(l1 - l2) + 0.5, l1 + l2 - 0.5)
	var cos_a: float = clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	return sh + Vector2.from_angle((target - sh).angle() + bend * acos(cos_a)) * l1


## An arm by its elbow and its hand on the stage: the pose gets it in angles (what is kept: «raise», «elbow»).
func _set_arm(a: Actor, ch: String, elbow_at: Vector2, hand_at: Vector2) -> void:
	var c: Variant = a.puppet.chains["hand_" + ch.right(1)]
	var s: float = a.motion._sign(ch)
	var up: float = (elbow_at - a.puppet.joint_position(c.a.name)).angle()
	var fo: float = (hand_at - elbow_at).angle()
	if not (pose_now.get(ch, null) is Dictionary):
		pose_now[ch] = {}
	pose_now[ch]["raise"] = snappedf(rad_to_deg(wrapf((PI / 2.0 - up) * s, -PI, PI)), 1.0)
	pose_now[ch]["elbow"] = snappedf(rad_to_deg(wrapf((up - fo) * s, -PI, PI)), 1.0)
	pose_now[ch].erase("at")
	if pose_now[ch].get("elbow", null) is String:
		pose_now[ch].erase("elbow")


## Before a hand is moved by hand again, its arm goes back from angles to a place (the dots pull places).
func _arm_to_place(a: Actor, ch: String) -> void:
	if not (pose_now.get(ch, null) is Dictionary) or not pose_now[ch].has("raise"):
		return
	var mo: MotionScript = a.motion
	var d: Vector2 = (a.puppet.handle_position("hand_" + ch.right(1)) - mo._shoulder_at(ch, a.puppet.body_position())) / mo.arm
	pose_now[ch]["at"] = [snappedf(d.x * mo._sign(ch), 0.01), snappedf(d.y, 0.01)]
	pose_now[ch].erase("raise")
	pose_now[ch].erase("elbow")


## Where an arm's hand is, by its pose (a place, or angles with an even upper arm and forearm: for the way's length).
static func _hand_of(arm: Dictionary) -> Vector2:
	if arm.has("raise"):
		var r: float = deg_to_rad(float(arm["raise"]))
		var e: float = deg_to_rad(float(arm.get("elbow", 0.0)))
		return Vector2(0.5 * sin(r) + 0.5 * sin(r + e), 0.5 * cos(r) + 0.5 * cos(r + e))
	var p: Array = arm.get("at", [0, 0])
	return Vector2(p[0], p[1])


## THE LOG: what happened in the window, newest last (it outlives a reload, and is written to log.jsonl beside
## the poses for the assistant to read). Any line, or all of them, can be copied for the assistant.
static var _log_lines: Array = []    # [{t, kind, text, data}]
static var _log_open := false
static var _logged_where := ""
var _log_card: PanelContainer
var _log_list: VBoxContainer
const LOG_KEEP := 300
const LOG_KINDS := {"open": "окно", "hero": "герой", "action": "действие", "fault": "брак", "pose": "поза",
	"save": "сохранено", "ai": "ИИ", "file": "файл", "copy": "копия"}


func _log(kind: String, text: String, data: Variant = null) -> void:
	var e := {"t": Time.get_time_string_from_system(), "kind": kind, "text": text}
	if data != null:
		e["data"] = data
	_log_lines.append(e)
	if _log_lines.size() > LOG_KEEP:
		_log_lines = _log_lines.slice(_log_lines.size() - LOG_KEEP)
	var dir: String = str(cfg.get("state_dir", ""))
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
		var path := dir.path_join("log.jsonl")
		var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.seek_end()
			f.store_line(JSON.stringify({"time": Time.get_datetime_string_from_system(false, true), "kind": kind,
				"text": text, "data": data, "world": cfg.get("world_title", ""), "hero": hero_id}))
			f.close()
	if _log_open and _log_list != null:
		_fill_log()


func _log_panel() -> Control:
	_log_card = PanelContainer.new()
	_log_card.visible = _log_open
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_log_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var t := _title("Журнал", 21)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var all := _btn("Весь журнал для ИИ ⧉", func() -> void: _copy_log(-1), "Tile")
	head.add_child(all)
	head.add_child(_btn("Очистить", func() -> void:
		_log_lines.clear()
		_fill_log(), "Tile"))
	v.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 170)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_log_list = VBoxContainer.new()
	_log_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_log_list)
	v.add_child(scroll)
	_fill_log()
	_log_list.resized.connect(func() -> void: scroll.scroll_vertical = int(_log_list.size.y))
	return _log_card


func _fill_log() -> void:
	if _log_list == null:
		return
	for c in _log_list.get_children():
		c.queue_free()
	if _log_lines.is_empty():
		_log_list.add_child(_note("Пока пусто. Сыграйте действие или запомните позу — здесь появится строка.", 16))
		return
	var from: int = maxi(_log_lines.size() - 60, 0)
	for i in range(from, _log_lines.size()):
		var e: Dictionary = _log_lines[i]
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 8)
		var l := Label.new()
		l.text = "%s  %s · %s" % [e["t"], LOG_KINDS.get(e["kind"], e["kind"]), e["text"]]
		l.clip_text = true
		l.tooltip_text = l.text
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 16)
		if e["kind"] == "fault":
			l.add_theme_color_override("font_color", C_MAIN)
		r.add_child(l)
		var cp := _btn("⧉", func() -> void: _copy_log(i), "Tile")
		cp.tooltip_text = "скопировать эту строку для ИИ"
		r.add_child(cp)
		_log_list.add_child(r)


## The head of anything copied for the assistant: where, who (the hero in words, its picture), how ready it is.
func _hero_info() -> String:
	var h: Dictionary = _hero_def(hero_id)
	var dir: String = str(h.get("dir", ""))
	var out: Array = ["Мастерская ТадамШоу · рубрика «%s» · герой «%s» (%s)" % [str(cfg.get("world_title", "")), str(h.get("title", hero_id)), hero_id]]
	var hj: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.get_base_dir().path_join("hero.json"))) if dir != "" and FileAccess.file_exists(dir.get_base_dir().path_join("hero.json")) else null
	var about: Array = []
	if hj is Dictionary:
		for k: String in ["trait", "about"]:
			var v: Variant = hj.get(k, null)
			if v is Dictionary:
				v = v.get("ru", v.get("en", ""))
			if v is String and v != "":
				about.append(v)
	if h.has("height"):
		about.append("ростом %.2f высоты кадра" % float(h["height"]))
	var ready: Dictionary = h.get("ready", {})
	if not ready.is_empty():
		about.append("готовность %d%%%s" % [int(ready.get("percent", 0)), ("; с браком: " + ", ".join(ready.get("bad", []))) if not (ready.get("bad", []) as Array).is_empty() else ""])
	if not about.is_empty():
		out.append("О герое: " + "; ".join(about))
	if dir != "" and FileAccess.file_exists(dir.path_join("portrait.png")):
		out.append("Портрет героя (открой его): " + dir.path_join("portrait.png"))
	if row == "pair":
		var b: Dictionary = _hero_def(partner_id)
		out.append("На сцене %s (второй: %s)" % [_pair_words(), partner_id])
		if str(b.get("dir", "")) != "" and FileAccess.file_exists(str(b["dir"]).path_join("portrait.png")):
			out.append("Портрет второго: " + str(b["dir"]).path_join("portrait.png"))
	elif row != "one":
		out.append("На сцене: %s" % ("все герои рубрики" if row == "all" else "пробные тела"))
	return "\n".join(out)


func _copy_log(i: int) -> void:
	var lines: Array = [_hero_info()]
	var pick: Array = [_log_lines[i]] if i >= 0 else _log_lines
	lines.append("Журнал мастерской%s:" % ("" if i >= 0 else " (%d строк, старые сверху)" % pick.size()))
	for e: Dictionary in pick:
		lines.append("%s %s · %s%s" % [e["t"], LOG_KINDS.get(e["kind"], e["kind"]), e["text"],
			("  " + JSON.stringify(e["data"])) if e.has("data") else ""])
	if i < 0:
		lines.append("Журнал файлом: " + str(cfg.get("state_dir", "")).path_join("log.jsonl"))
	_clip("\n".join(lines))
	_say("Скопировано для ИИ: %s. Вставьте в чат." % ("строка журнала" if i >= 0 else "весь журнал"))


## COPY FOR AI: what the person shows, for the assistant to see. The hero is put in the pose (or in each pose in
## turn), a picture is taken without the dots and kept beside the poses (.tadam/workshop/shots/), and the
## clipboard gets the rubric, the hero, the pose in words and in numbers, the timing, and the picture's path.
var _copying := false


## Text for the assistant: the clipboard of the window; on a page an event (ai_text) the page copies (a browser
## lets a page, not the engine, write its clipboard).
func _clip(text: String) -> void:
	if OS.has_feature("web"):
		_emit("ai_text", {"text": text})
	else:
		DisplayServer.clipboard_set(text)


func _copy_for_ai(which: int) -> void:
	if _copying or poses.is_empty():
		return
	_copying = true
	_pair_store()
	var keep := pose_now.duplicate(true)
	var keep_pair: Array = pair_pose.duplicate(true)
	var keep_sel := _sel
	var dir: String = str(cfg.get("state_dir", "")).path_join("shots") if str(cfg.get("state_dir", "")) != "" else "user://shots"
	DirAccess.make_dir_recursive_absolute(dir)
	var idx: Array = [which] if which >= 0 else range(poses.size())
	_say("Снимаю %s…" % ("позу %d" % (which + 1) if which >= 0 else "позы"))
	var pics: Array = []
	for i: int in idx:
		var same: bool = tab == 1 and JSON.stringify(poses[i]["pose"]) == JSON.stringify(_in_angles(_pose_for(0), _pair_actor(0)) if row == "pair" else _in_angles(pose_now))
		if row == "pair" and same:
			same = JSON.stringify(poses[i].get("partner", {})) == JSON.stringify(_in_angles(_pose_for(1), _pair_actor(1)))
		if not same:                       # (the pose already on the hero is taken as it stands: nothing moves)
			_put_pose(i)
			_apply_pose()
		pics.append(await _snap_hero())
	var files: Array = []
	for k in pics.size():
		var f: String = dir.path_join("pose-%d.png" % (int(idx[k]) + 1))
		(pics[k] as Image).save_png(f)
		files.append(f)
	var sheet := ""
	if which < 0 and pics.size() > 1:
		sheet = dir.path_join("poses.png")
		_strip(pics).save_png(sheet)
	pair_pose = keep_pair
	pose_now = keep
	if row == "pair":
		pair_pose[pair_edit] = pose_now
	_sel = keep_sel
	_apply_pose()
	var lines: Array = [_hero_info()]
	var units := "руки — углы в градусах: raise 0 вниз, 90 в сторону, 180 вверх; elbow + сгиб в ту же сторону; ноги и тело — в длинах ноги"
	if row == "pair":
		var a0 := _pair_actor(0)
		var b0 := _pair_actor(1)
		var gap0: float = (absf(b0.motion._rest_body.x - a0.motion._rest_body.x) - _half_width(a0) - _half_width(b0)) / maxf(0.5 * (a0.arm + b0.arm), 1.0)
		lines.append("Поза для двоих: обе позы записаны как стоят (у каждого arm_r — рука справа на экране); при сохранении правый пишется зеркально в <id>_b. Расстояние: pair.gap %.2f" % gap0)
	if which >= 0 and row == "pair":
		var pp: Dictionary = poses[which]
		lines.append("Поза %d из %d — вот так я хочу. Слева: %s. Справа: %s" % [which + 1, poses.size(), _pose_words(pp["pose"]), _pose_words(pp.get("partner", {}))])
		lines.append("Картинка (открой её): %s" % files[0])
		lines.append("Слева числами (%s): %s" % [units, JSON.stringify(pp["pose"])])
		lines.append("Справа числами: %s" % JSON.stringify(pp.get("partner", {})))
	elif which >= 0:
		var p: Dictionary = poses[which]
		lines.append("Поза %d из %d — вот так я хочу: %s" % [which + 1, poses.size(), _pose_words(p["pose"])])
		lines.append("Картинка (открой её): %s" % files[0])
		lines.append("Поза числами (%s): %s" % [units, JSON.stringify(p["pose"])])
	else:
		lines.append("Движение из %d поз — вот так я хочу:" % poses.size())
		if sheet != "":
			lines.append("Раскадровка, слева направо (открой её): %s" % sheet)
		for k in poses.size():
			var p2: Dictionary = poses[k]
			lines.append("%d. %.2f с, %s%s — %s" % [k + 1, float(p2["time"]), EASE_WORDS.get(str(p2.get("ease", "inout")), "плавно"),
				", держать" if bool(p2.get("hold", false)) else "", _pose_words(p2["pose"])])
			lines.append("   картинка: %s" % files[k])
			if row == "pair":
				lines.append("   справа: %s" % _pose_words(p2.get("partner", {})))
				lines.append("   слева числами: %s" % JSON.stringify(p2["pose"]))
				lines.append("   справа числами: %s" % JSON.stringify(p2.get("partner", {})))
			else:
				lines.append("   числами: %s" % JSON.stringify(p2["pose"]))
		lines.append("Все позы файлом: %s · черновик действия: tadam action from-poses <id> --title \"…\"" % str(cfg.get("state_dir", "")).path_join("poses.json"))
	_clip("\n".join(lines))
	_log("copy", "скопировано для ИИ: %s" % ("поза %d" % (which + 1) if which >= 0 else "все позы (%d)" % poses.size()))
	_copying = false
	_say("Скопировано для ИИ: %s. Вставьте в чат." % ("поза %d с картинкой" % (which + 1) if which >= 0 else "все позы с раскадровкой"))


const EASE_WORDS := {"inout": "плавно", "out": "резкий старт", "in": "резкий конец", "linear": "ровно"}


## The hero as it stands now, still (the dots hidden, the idle life paused while the picture is taken).
func _snap_hero() -> Image:
	var was_still := still
	still = true
	_set_life()
	_dots.visible = false
	for k in 45:
		await get_tree().physics_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_dots.visible = true
	still = was_still
	_set_life()
	# the hero's box on the stage (its dots, and a margin), in the picture's pixels
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for a: Actor in ([_pair_actor(0), _pair_actor(1)] if row == "pair" else [_main()]):
		if a == null:
			continue
		var pts := _dot_points(a)
		for k: String in pts:
			lo = lo.min(pts[k])
			hi = hi.max(pts[k])
	var vis: Vector2 = get_viewport().get_visible_rect().size
	var kx: float = float(img.get_width()) / vis.x
	var ky: float = float(img.get_height()) / vis.y
	var top: float = lo.y - (hi.y - lo.y) * 0.25
	var r := Rect2i(int(maxf(lo.x - 160.0, 0.0) * kx), int(maxf(top, 0.0) * ky),
		int((minf(hi.x + 160.0, SIZE.x) - maxf(lo.x - 160.0, 0.0)) * kx), int((minf(floor_y + 30.0, SIZE.y) - maxf(top, 0.0)) * ky))
	r = r.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	return img.get_region(r)


## The pictures side by side, one height, on the stage's paper.
static func _strip(pics: Array) -> Image:
	var h := 0
	for im: Image in pics:
		h = maxi(h, im.get_height())
	var w := 0
	var scaled: Array = []
	for im: Image in pics:
		var c: Image = im.duplicate()
		c.resize(int(c.get_width() * float(h) / c.get_height()), h, Image.INTERPOLATE_BILINEAR)
		scaled.append(c)
		w += c.get_width() + 16
	var out := Image.create(w, h, false, (scaled[0] as Image).get_format())
	out.fill(Color("efe8da"))
	var x := 0
	for c: Image in scaled:
		out.blit_rect(c, Rect2i(0, 0, c.get_width(), c.get_height()), Vector2i(x, 0))
		x += c.get_width() + 16
	return out


## The hand's look for one arm: ◂ [picture + name] ▸. The arrows, the mouse wheel over it and the ← → keys step
## through the looks; a click on the middle opens all of them as pictures (the owner, 28.11: a long list to read
## through was no way to choose a hand). «авто» lets the engine choose; any other is held in the pose.
func _look_row(ch: String) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var prev := Button.new()
	prev.text = "◂"
	var main := Button.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.alignment = HORIZONTAL_ALIGNMENT_LEFT
	main.clip_text = true
	main.custom_minimum_size = Vector2(0, 66)
	main.tooltip_text = "колесо или ← → — листать, клик — все кисти картинками"
	var next := Button.new()
	next.text = "▸"
	for b: Button in [prev, main, next]:
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_entered.connect(func() -> void: _look_last = ch)
	prev.pressed.connect(func() -> void: _step_look(ch, -1))
	next.pressed.connect(func() -> void: _step_look(ch, 1))
	main.pressed.connect(func() -> void: _look_grid(ch))
	main.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_step_look(ch, -1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			main.accept_event())
	box.add_child(prev)
	box.add_child(main)
	box.add_child(next)
	_look_btns[ch] = main
	_paint_look(ch)
	return box


func _look_of(ch: String) -> String:
	return str(pose_now.get(ch, {}).get("look", "auto")) if pose_now.get(ch, null) is Dictionary else "auto"


func _paint_look(ch: String) -> void:
	var b: Variant = _look_btns.get(ch, null)
	if b == null or not is_instance_valid(b):
		return
	var look := _look_of(ch)
	(b as Button).text = LOOK_NAMES.get(look, look)
	(b as Button).icon = _look_icons.get(look, null)


func _step_look(ch: String, d: int) -> void:
	_look_last = ch
	var i := (maxi(LOOKS.find(_look_of(ch)), 0) + d + LOOKS.size()) % LOOKS.size()
	_pick_look(ch, LOOKS[i])


## Every look as a picture, in a window over the stage: a click puts it on the hand.
func _look_grid(ch: String) -> void:
	_look_last = ch
	var pop := PopupPanel.new()
	pop.theme = _theme()
	pop.add_theme_stylebox_override("panel", _box(C_PAPER, 12, 12, 12))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	pop.add_child(grid)
	var now := _look_of(ch)
	for look: String in LOOKS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = true
		b.button_pressed = look == now
		b.text = LOOK_NAMES.get(look, look)
		b.icon = _look_icons.get(look, null)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 15)
		b.custom_minimum_size = Vector2(190, 110)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.pressed.connect(func() -> void:
			_pick_look(ch, look)
			pop.hide()
			pop.queue_free())
		grid.add_child(b)
	add_child(pop)
	pop.popup_hide.connect(pop.queue_free)
	pop.popup_centered()


## The pictures of the looks: one hidden 3D hand put in each look in turn, as at the end of an arm held out (the
## rules of a level hand), photographed and cut to the hand. Made once; the pickers fill in as they come.
func _make_look_icons() -> void:
	if not _look_icons.is_empty():
		return
	var h = HAND3D_GD.new(false, 0.5)
	add_child(h)
	h.set_screen_rot(PI / 2.0)
	for look: String in LOOKS:
		var pose: String = "" if look == "auto" else str(MotionScript.SKIN_OF.get(look, look))
		if not HAND3D_GD.POSES.has(pose):
			continue
		h.set_pose(pose)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		if not is_instance_valid(h):
			return
		var im: Image = h.texture().get_image()
		if im == null or im.is_empty():
			continue
		im.rotate_90(CLOCKWISE)                  # (as it is seen on the arm: pointing out to the left)
		var r: Rect2i = im.get_used_rect().grow(4).intersection(Rect2i(Vector2i.ZERO, im.get_size()))
		if r.size.x < 4 or r.size.y < 4:
			continue
		var cut := im.get_region(r)
		var sc: float = minf(58.0 / cut.get_height(), 96.0 / cut.get_width())
		cut.resize(maxi(int(cut.get_width() * sc), 1), maxi(int(cut.get_height() * sc), 1), Image.INTERPOLATE_LANCZOS)
		_look_icons[look] = ImageTexture.create_from_image(cut)
		for ch: String in _look_btns:
			_paint_look(ch)
	h.queue_free()


func _pick_look(ch: String, look: String) -> void:
	if not (pose_now.get(ch, null) is Dictionary):
		pose_now[ch] = {}
	if look == "auto":
		pose_now[ch].erase("look")
	else:
		pose_now[ch]["look"] = look
	_apply_pose()
	_paint_look(ch)
	_say("%s кисть: %s." % ["Правая" if ch == "arm_r" else "Левая", LOOK_NAMES.get(look, look)])


func _show_looks() -> void:
	for ch: String in _look_btns:
		_paint_look(ch)


## A pair: the one in front drawn over the other where they overlap (as a film does it: pair.over).
func _pair_order() -> void:
	if row != "pair":
		return
	var a := _pair_actor(0)
	var b := _pair_actor(1)
	if a == null or b == null:
		return
	a.bias = -0.05 if pair_front == 0 else 0.05
	b.bias = -a.bias


func _show_front() -> void:
	_show_looks()
	_show_layers()


# ----------------------------------------------------------------------------- who is in front of whom

## The block «Кто перед кем» of the edited hero: the whole hero against the other one and how far back it stands (a
## pair), each arm (over its body, over the other arm, behind its back, behind the other hero), its legs. Each row
## says where it goes in the pose ("front", "behind", legs "front") or in the pair (pair.over, pair.depth).
func _layers_block() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_layer_segs.clear()
	_layers_title = _note("", 18)
	col.add_child(_layers_title)
	var other := _layer_other()
	if row == "pair":
		_layer_row(col, "Весь герой", "whole", [["перед: " + other, "front"], ["за: " + other, "back"]])
		col.add_child(_line("План", _slider(0.0, 1.0, float(pair_depth[pair_edit]), "%.2f", func(v: float) -> void:
			pair_depth[pair_edit] = v, func() -> void:
			_log("pair", "план %s: %.2f" % [_layer_me(), float(pair_depth[pair_edit])])
			_reload())))
		col.add_child(_help("План: 0 — у переднего края сцены, больше — дальше вглубь (меньше и выше). Есть на сцене с глубиной (локации)."))
	for ch: String in ["arm_r", "arm_l"]:
		var opts: Array = [["спереди", ""], ["поверх другой", "over"], ["за спиной", "body"]]
		if row == "pair":
			opts.append(["за: " + other, "partner"])
		_layer_row(col, "Рука справа" if ch == "arm_r" else "Рука слева", ch, opts)
	_layer_row(col, "Ноги", "legs", [["как нарисовано", ""], ["правая спереди", "r"], ["левая спереди", "l"]])
	_show_layers()
	return col


func _layer_row(col: VBoxContainer, title: String, key: String, opts: Array) -> void:
	var seg := _seg(opts, _layer_now(key), func(v: String) -> void: _set_layer(key, v), "Tile")
	_layer_segs[key] = [seg, opts.map(func(o: Array) -> String: return str(o[1]))]
	col.add_child(_line(title, seg))


## The edited hero's name, and the other one's in a pair.
func _layer_me() -> String:
	var id: String = partner_id if row == "pair" and pair_edit == 1 else hero_id
	return str(_hero_def(id).get("title", id))


func _layer_other() -> String:
	var id: String = hero_id if pair_edit == 1 else partner_id
	return str(_hero_def(id).get("title", id))


## What a row of «Кто перед кем» says now.
func _layer_now(key: String, p: Variant = null) -> String:
	var pn: Dictionary = pose_now if p == null else p
	if key == "whole":
		return "front" if pair_front == pair_edit else "back"
	if key == "legs":
		return str((pn["legs"] as Dictionary).get("front", "")) if pn.get("legs", null) is Dictionary else ""
	var arm: Dictionary = pn[key] if pn.get(key, null) is Dictionary else {}
	var bh := str(arm.get("behind", ""))
	if bh in ["body", "partner"]:
		return bh
	return "over" if bool(arm.get("front", false)) else ""


## A row of «Кто перед кем» set: into the pose (arms, legs) or the pair (the whole hero).
func _set_layer(key: String, v: String) -> void:
	if key == "whole":
		pair_front = pair_edit if v == "front" else 1 - pair_edit
		_pair_order()
		_say("Впереди: %s." % (_layer_me() if v == "front" else _layer_other()))
	elif key == "legs":
		if not (pose_now.get("legs", null) is Dictionary):
			pose_now["legs"] = {}
		if v == "":
			pose_now["legs"].erase("front")
		else:
			pose_now["legs"]["front"] = v
		_apply_pose()
		_say("Ноги: %s." % {"": "как нарисовано", "r": "правая спереди", "l": "левая спереди"}.get(v, v))
	else:
		for ch: String in ["arm_l", "arm_r"]:
			if not (pose_now.get(ch, null) is Dictionary):
				pose_now[ch] = {}
		var arm: Dictionary = pose_now[key]
		arm.erase("front")
		arm.erase("behind")
		if v == "over":
			arm["front"] = true
			pose_now["arm_l" if key == "arm_r" else "arm_r"].erase("front")    # (one arm over the other)
		elif v in ["body", "partner"]:
			arm["behind"] = v
		_apply_pose()
		_say("%s: %s." % ["Рука справа" if key == "arm_r" else "Рука слева",
			{"": "спереди", "over": "поверх другой руки", "body": "за спиной", "partner": "за: " + _layer_other()}.get(v, v)])
	_show_layers()


func _show_layers() -> void:
	if _layers_title != null and is_instance_valid(_layers_title):
		_layers_title.text = "Кто перед кем — %s" % _layer_me()
	for key: String in _layer_segs:
		var seg: HBoxContainer = _layer_segs[key][0]
		if not is_instance_valid(seg):
			continue
		var vals: Array = _layer_segs[key][1]
		var now := _layer_now(key)
		for b: Button in seg.get_children():
			b.set_pressed_no_signal(vals[b.get_index()] == now)


## A pose as it plays: what it does not say (a shoulder, the head's drop) is at rest, not left where it was.
static func _full(pose: Dictionary) -> Dictionary:
	var out := pose.duplicate(true)
	for ch: String in ["arm_l", "arm_r"]:
		if out.get(ch, null) is Dictionary and not out[ch].has("shoulder"):
			out[ch]["shoulder"] = 0.0
		if out.get(ch, null) is Dictionary and not out[ch].has("front"):
			out[ch]["front"] = false
	var h: Variant = out.get("head", 0.0)
	out["head"] = h if h is Dictionary else {"tilt": float(h), "drop": 0.0}
	return out


static func _head_tilt(pose: Dictionary) -> float:
	var h: Variant = pose.get("head", 0.0)
	return float(h.get("tilt", 0.0)) if h is Dictionary else float(h)


func _fix() -> void:
	if row == "pair":                            # a pair: both poses at once, the way as long as the longer one
		_pair_store()
		var ka := _in_angles(_pose_for(0), _pair_actor(0))
		var kb := _in_angles(_pose_for(1), _pair_actor(1))
		var ba: Dictionary = poses[-1]["pose"] if not poses.is_empty() else rest_pose(_pair_actor(0))
		var bb: Dictionary = poses[-1].get("partner", rest_pose(_pair_actor(1))) if not poses.is_empty() else rest_pose(_pair_actor(1))
		var e := {"pose": ka, "partner": kb, "time": maxf(way_time(ba, ka), way_time(bb, kb)), "ease": "inout", "hold": false}
		poses.append(e)
		_log("pose", "запомнена поза %d (%s): слева %s; справа %s" % [poses.size(), _pair_words(), _pose_words(ka), _pose_words(kb)], e)
		_sel = -1
		_fill_poses()
		_save_poses()
		_say("Поза %d запомнена для обоих. Поставьте следующую или нажмите «Показать движение»." % poses.size())
		return
	var before: Dictionary = poses[-1]["pose"] if not poses.is_empty() else rest_pose()
	var kept := _in_angles(pose_now)
	poses.append({"pose": kept, "time": way_time(before, kept), "ease": "inout", "hold": false})
	_log("pose", "запомнена поза %d: %s" % [poses.size(), _pose_words(kept)], kept)
	_sel = -1
	_fill_poses()
	_save_poses()
	_say("Поза %d запомнена. Поставьте следующую или нажмите «Показать движение»." % poses.size())


## How long a hand (or a foot, or the body) needs from one pose to the next: the longest way at HAND_PACE.
static func way_time(a: Dictionary, b: Dictionary) -> float:
	var far := 0.0
	for ch: String in ["arm_l", "arm_r"]:
		if a.get(ch, null) is Dictionary and b.get(ch, null) is Dictionary:
			far = maxf(far, _hand_of(a[ch]).distance_to(_hand_of(b[ch])))
	if a.get("legs", null) is Dictionary and b.get("legs", null) is Dictionary:
		far = maxf(far, 1.5 * absf(float(a["legs"].get("drop", 0.0)) - float(b["legs"].get("drop", 0.0))))
		for f: String in ["foot_l", "foot_r"]:
			var p: Array = a["legs"].get(f, [0, 0])
			var q: Array = b["legs"].get(f, [0, 0])
			far = maxf(far, 1.5 * Vector2(p[0], p[1]).distance_to(Vector2(q[0], q[1])))
	if a.get("body", null) is Dictionary and b.get("body", null) is Dictionary:
		far = maxf(far, absf(float(a["body"].get("lean", 0.0)) - float(b["body"].get("lean", 0.0))) / 40.0)
	far = maxf(far, absf(_head_tilt(a) - _head_tilt(b)) / 50.0)
	for ch3: String in ["arm_l", "arm_r"]:
		far = maxf(far, absf(float(a.get(ch3, {}).get("shoulder", 0.0)) - float(b.get(ch3, {}).get("shoulder", 0.0))) * 3.0)
	return snappedf(clampf(far / HAND_PACE + 0.15, 0.25, 2.0), 0.05)


func _select_pose(i: int) -> void:
	if i < 0 or i >= poses.size():
		return
	_sel = i
	_put_pose(i)
	_show_front()
	_fill_poses()
	_apply_pose()
	_say("Герой в позе %d. Поправьте точки и нажмите красную кнопку на её карточке." % (i + 1))


## The i-th pose onto the hero (a pair: each its own half of it).
func _put_pose(i: int) -> void:
	if row == "pair":
		pair_pose[0] = (poses[i]["pose"] as Dictionary).duplicate(true)
		pair_pose[1] = (poses[i].get("partner", rest_pose(_pair_actor(1))) as Dictionary).duplicate(true)
		pose_now = pair_pose[pair_edit]
	else:
		pose_now = (poses[i]["pose"] as Dictionary).duplicate(true)


## A pair: the list of poses of one of them (0 the left one, 1 the right one), timing and all.
func _half_list(k: int) -> Array:
	var out: Array = []
	for p: Dictionary in poses:
		var e: Dictionary = p.duplicate(true)
		e.erase("partner")
		if k == 1:
			e["pose"] = (p.get("partner", rest_pose(_pair_actor(1))) as Dictionary).duplicate(true)
		out.append(e)
	return out


## A pose for the other side: what an action played mirrored ("side": "left") turns back into this pose.
## Arms and feet are said outward from their own side, so only the sides swap; a lean and a tilt turn round.
static func mirror_pose(p: Dictionary) -> Dictionary:
	var out := p.duplicate(true)
	out.erase("arm_l")
	out.erase("arm_r")
	if p.has("arm_r"):
		out["arm_l"] = (p["arm_r"] as Dictionary).duplicate(true) if p["arm_r"] is Dictionary else p["arm_r"]
	if p.has("arm_l"):
		out["arm_r"] = (p["arm_l"] as Dictionary).duplicate(true) if p["arm_l"] is Dictionary else p["arm_l"]
	if p.get("legs", null) is Dictionary:
		var lg: Dictionary = (p["legs"] as Dictionary).duplicate(true)
		for key: String in ["foot", "hip", "knee"]:
			var l: Variant = lg.get(key + "_l", null)
			var r: Variant = lg.get(key + "_r", null)
			lg.erase(key + "_l")
			lg.erase(key + "_r")
			if r != null:
				lg[key + "_l"] = r
			if l != null:
				lg[key + "_r"] = l
		if str(lg.get("front", "")) in ["l", "r"]:
			lg["front"] = "r" if lg["front"] == "l" else "l"
		if lg.has("shift"):
			lg["shift"] = -float(lg["shift"])
		out["legs"] = lg
	if p.get("body", null) is Dictionary:
		for k: String in ["lean", "chest"]:
			if (p["body"] as Dictionary).has(k):
				out["body"][k] = -float(p["body"][k])
	var h: Variant = p.get("head", null)
	if h is float or h is int:
		out["head"] = -float(h)
	elif h is Dictionary and (h as Dictionary).has("tilt"):
		out["head"]["tilt"] = -float(h["tilt"])
	return out


func _move_pose(i: int, d: int) -> void:
	if i + d < 0 or i + d >= poses.size():
		return
	var p: Variant = poses[i]
	poses.remove_at(i)
	poses.insert(i + d, p)
	_sel = i + d if _sel == i else _sel
	_fill_poses()
	_save_poses()


func _delete_pose(i: int) -> void:
	_log("pose", "удалена поза %d" % (i + 1))
	poses.remove_at(i)
	_sel = -1 if _sel == i else (_sel - 1 if _sel > i else _sel)
	var kept: Array = []                         # (the sets of steps repeated: the step is gone from its set)
	for g: Dictionary in pose_loops:
		var ga := int(g["from"]) - (1 if i < int(g["from"]) else 0)
		var gb := int(g["to"]) - (1 if i <= int(g["to"]) else 0)
		if gb >= ga:
			kept.append({"from": ga, "to": gb, "times": int(g["times"])})
	pose_loops = kept
	_fill_poses()
	_save_poses()


## The pose list as an action (the same as `tadam action from-poses`): a phase a pose, only what changed from the
## pose before, then back to rest.
static func poses_action(list: Array, id: String, title: String, base: Dictionary, loops: Array = []) -> Dictionary:
	var phases: Array = []
	var prev: Dictionary = base
	var used := {}
	var sets := MotionScript.unrolled(list.size(), loops).size() != list.size()
	var round := {}                              # (the first step of a set: its last one)
	if sets:
		for g: Variant in loops:
			if g is Dictionary and int(g.get("times", 1)) > 1 and int(g.get("to", -1)) < list.size() and int(g.get("from", -1)) >= 0:
				round[int(g["from"])] = int(g["to"])
	for pi in list.size():
		var p: Dictionary = list[pi]
		var pose: Dictionary = p["pose"]
		var ph := {"time": float(p.get("time", 0.5))}
		if str(p.get("ease", "inout")) != "inout":
			ph["ease"] = str(p["ease"])
		if p.get("hold", false):
			ph["loop"] = true
		var last: Dictionary = (list[round[pi]] as Dictionary)["pose"] if round.has(pi) else prev
		for ch: String in ["legs", "body", "head", "arm_l", "arm_r"]:
			if pose.has(ch) and (JSON.stringify(pose[ch]) != JSON.stringify(prev.get(ch, null)) or JSON.stringify(pose[ch]) != JSON.stringify(last.get(ch, null))):
				ph[ch] = pose[ch]
				used[ch] = true
		phases.append(ph)
		prev = pose
	var back := {"name": "return", "time": 0.45}
	for ch: String in used:
		back[ch] = "rest"
	phases.append(back)
	var act := {"id": id, "title": title, "group": "gesture", "params": {"side": "right"}, "phases": phases}
	if sets:
		act["repeats"] = loops.duplicate(true)
	return act


func _play_poses() -> void:
	if poses.is_empty():
		_say("Сначала запомните хотя бы одну позу.")
		return
	var act := poses_action(poses, "_poses", "позы", rest_pose(), pose_loops)
	actions()["_poses"] = act
	if row == "pair":                            # each its own half (both as they stand: no mirroring here)
		_pair_store()
		for k in 2:
			var half := poses_action(_half_list(k), "_poses", "позы", rest_pose(_pair_actor(k)), pose_loops)
			if _pair_actor(k) != null:
				_pair_actor(k).motion.play_clean(half, {"side": "right", "duration": 1.5})
		_say("Движение пары из %d поз." % poses.size())
		return
	for a: Actor in actors.values():
		a.motion.play_clean(act, {"side": "right", "duration": 1.5})
	_say("Движение из %d поз. Не нравится переход — поправьте время и плавность на карточке." % poses.size())


func _save_action() -> void:
	var id := _save_id.text.strip_edges()
	if not RegEx.create_from_string("^[a-z][a-z0-9_]{0,39}$").search(id):
		_say("Имя — латинские строчные буквы, цифры и _, с буквы: salute, big_wave.")
		return
	if poses.is_empty():
		_say("Сначала запомните позы.")
		return
	var core: bool = cfg.get("core", false)
	var lib := ProjectSettings.globalize_path("res://actions")
	if not core and FileAccess.file_exists(lib.path_join(id + ".json")):
		_say("«%s» уже есть в общей библиотеке. Выберите другое имя." % id)
		return
	var dir: String = str(cfg.get("save_dir", ""))
	if dir == "":
		_say("Некуда сохранять: откройте мастерскую в папке мира.")
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(id + ".json")
	var title := _save_title.text.strip_edges()
	if row == "pair":
		_save_pair(id, title, dir, core)
		return
	var act := poses_action(poses, id, title if title != "" else id, rest_pose(), pose_loops)
	if bool(cfg.get("propose", false)):
		_log("save", "движение «%s» из %d поз отправлено на проверку" % [id, poses.size()])
		_emit("saved", {"kind": "action", "id": id, "proposed": true, "files": {"actions/%s.json" % id: act}})
		_say("Отправлено на проверку: «%s» (%s). В список движений попадёт после проверки." % [title if title != "" else id, id])
		return
	if FileAccess.file_exists(path):
		var old: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if old is Dictionary:                    # (its passport stays: group, params, author ...)
			var act_new := act.duplicate(true)
			for k: String in old:
				if not act.has(k) or k in ["group", "params", "title"] and title == "":
					act[k] = old[k]
			act["phases"] = act_new["phases"]
			act.erase("repeats")
			if act_new.has("repeats"):
				act["repeats"] = act_new["repeats"]
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(act, " ", false) + "\n")
	f.close()
	_log("save", "сохранено действие «%s» из %d поз: %s" % [id, poses.size(), path])
	reload_actions()
	_overlay_drafts()
	_stamp = _actions_stamp()
	_fill_tiles()
	_emit("saved", {"kind": "action", "id": id, "files": {"actions/%s.json" % id: act}})   # (what the page sends to the server)
	_say("Сохранено: «%s» (%s).%s" % [title if title != "" else id, id, " Общая библиотека: изменится во всех мирах после выпуска." if core else " Оно уже в списке действий."])


## A pair saved: the left one's half leads (`<id>`, with "pair": how far apart, and its partner), the right
## one's is `<id>_b` ("partner_only"). The stage plays the partner MIRRORED (its near hand is its left), so its
## half is written mirrored: played, it turns back into the poses that were set here.
func _save_pair(id: String, title: String, dir: String, core: bool) -> void:
	var a := _pair_actor(0)
	var b := _pair_actor(1)
	if a == null or b == null:
		return
	var id_b := id + "_b"
	if not core and FileAccess.file_exists(ProjectSettings.globalize_path("res://actions").path_join(id_b + ".json")):
		_say("«%s» уже есть в общей библиотеке. Выберите другое имя." % id_b)
		return
	_pair_store()
	var dx: float = absf(b.motion._rest_body.x - a.motion._rest_body.x)
	var gap: float = snappedf(clampf((dx - _half_width(a) - _half_width(b)) / maxf(0.5 * (a.arm + b.arm), 1.0), -0.5, 3.0), 0.01)
	var name: String = title if title != "" else id
	var lead := poses_action(_half_list(0), id, name, rest_pose(a), pose_loops)
	lead["group"] = "two"
	lead["pair"] = {"gap": gap, "view": "front", "partner": id_b, "over": pair_front == 0}
	if absf(float(pair_depth[0]) - float(pair_depth[1])) > 0.005:
		lead["pair"]["depth"] = snappedf(float(pair_depth[0]) - float(pair_depth[1]), 0.01)
	var half_b: Array = _half_list(1)
	for e: Dictionary in half_b:
		e["pose"] = mirror_pose(e["pose"])
	var other := poses_action(half_b, id_b, name + " (второй в паре)", mirror_pose(rest_pose(b)), pose_loops)
	other["group"] = "two"
	other["partner_only"] = true
	if bool(cfg.get("propose", false)):
		_log("save", "движение для двоих «%s» + «%s» из %d поз отправлено на проверку" % [id, id_b, poses.size()])
		_emit("saved", {"kind": "pair", "id": id, "partner": id_b, "proposed": true, "files": {"actions/%s.json" % id: lead, "actions/%s.json" % id_b: other}})
		_say("Отправлено на проверку: «%s» (%s и %s). В список движений попадёт после проверки." % [name, id, id_b])
		return
	for pair: Array in [[lead, dir.path_join(id + ".json")], [other, dir.path_join(id_b + ".json")]]:
		var act: Dictionary = pair[0]
		var path: String = pair[1]
		if FileAccess.file_exists(path):
			var old: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if old is Dictionary:                # (its passport stays: params, author ...)
				for k: String in old:
					if not act.has(k) or (k == "title" and title == ""):
						act[k] = old[k]
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify(act, " ", false) + "\n")
		f.close()
	_log("save", "сохранено действие для двоих «%s» + «%s» из %d поз (%s, расстояние %.2f): %s" % [id, id_b, poses.size(), _pair_words(), gap, dir], lead["pair"])
	reload_actions()
	_overlay_drafts()
	_stamp = _actions_stamp()
	_fill_tiles()
	_emit("saved", {"kind": "pair", "id": id, "partner": id_b, "files": {"actions/%s.json" % id: lead, "actions/%s.json" % id_b: other}})
	_say("Сохранено для двоих: «%s» (%s и %s). В «Смотреть действия» левый начнёт, правый ответит." % [name, id, id_b])


# ----------------------------------------------------------------------------- the dots

## The hero's own layer seen from the camera's space, where the dots are drawn and the mouse is taken. A hero stands
## in depth by its layer's own transform (it slides and is sized by how far it is): seated on a thing of the place
## it went into the depth and its dots stayed where it had stood (15.12). At the front of the stage this is nothing.
func _dots_rel(a: Actor) -> Transform2D:
	if camera == null or not camera.on or a == null or a.layer == null:
		return Transform2D.IDENTITY
	return camera.transform().affine_inverse() * a.layer.transform


func _dot_points(a: Actor) -> Dictionary:
	var p: Puppet = a.puppet
	var out := {"hand_l": p.handle_position("hand_l"), "hand_r": p.handle_position("hand_r"),
		"foot_l": p.handle_position("foot_l"), "foot_r": p.handle_position("foot_r"),
		"body": p.body_position()}
	# the lean: between the shoulders; the head: its crown (two dots on the face read as a face)
	if p.chains.has("hand_l") and p.chains.has("hand_r"):
		var lift: float = (float(pose_now.get("arm_l", {}).get("shoulder", 0.0)) + float(pose_now.get("arm_r", {}).get("shoulder", 0.0))) * 0.5
		out["neck"] = (p.chains["hand_l"].a.node.global_position + p.chains["hand_r"].a.node.global_position) * 0.5 				+ Vector2(0.0, lift * a.motion.arm)          # (where the shoulders are at rest: a shrug does not move it)
	if p.parts.has("head"):
		var hp = p.parts["head"]
		out["head"] = hp.node.to_global(Vector2(hp.painted.get_center().x, hp.painted.position.y + hp.painted.size.y * 0.1))
	for sd: String in ["l", "r"]:              # the shoulders: on the upper arm's joint; the elbows: on theirs
		if p.chains.has("hand_" + sd):
			out["shoulder_" + sd] = p.chains["hand_" + sd].a.node.global_position
			out["elbow_" + sd] = p.joint_position(p.chains["hand_" + sd].b.name)
			# the wrist's turn: a small dot past the hand, at the fingertips
			var hp2: Variant = p.parts.get("hand_" + sd)
			if hp2 != null:
				out["turn_" + sd] = hp2.node.to_global(hp2.center * 2.0)
	for sd: String in ["l", "r"]:              # the knees (the legs in angles, as the elbows do the arms)
		if p.chains.has("foot_" + sd):
			out["knee_" + sd] = p.joint_position(p.chains["foot_" + sd].b.name)
	if not _frame.is_empty() and bool(_frame.get("walk", false)):
		for k: String in ["foot_l", "foot_r", "knee_l", "knee_r", "body"]:
			out.erase(k)
	var rel := _dots_rel(a)
	if rel != Transform2D.IDENTITY:
		for k: String in out:
			out[k] = rel * (out[k] as Vector2)
	return out


var _mark_arm := ""                 # the arm the panel points at ("arm_l" / "arm_r"), drawn over on the stage
var _mark_hero := ""


func _draw_dots(canvas: Node2D) -> void:
	_draw_stands(canvas)
	var a := _edited()
	if a == null:
		return
	if _mark_arm != "" and hand_cam <= 0.0:
		var ma: Actor = actors.get(_mark_hero, a) if _mark_hero != "" else a
		var mp := _dot_points(ma)
		var sd := _mark_arm.right(1)
		if mp.has("shoulder_" + sd) and mp.has("elbow_" + sd) and mp.has("hand_" + sd):
			var green := Color("3fbf7f")
			canvas.draw_polyline(PackedVector2Array([mp["shoulder_" + sd], mp["elbow_" + sd], mp["hand_" + sd]]), Color(green, 0.9), 8.0, true)
			canvas.draw_circle(mp["hand_" + sd], 13.0, Color(green, 0.95), true, -1.0, true)
	if _trails:
		for h: String in _trail:
			var tr: Array = _trail[h]
			for i in range(1, tr.size()):
				canvas.draw_line(tr[i - 1], tr[i], Color(C_MAIN, float(i) / tr.size() * 0.8), 3.0, true)
	if not (tab == 1 or _pause_dots()) or not _dots_on or hand_cam > 0.0:      # (the camera close on a hand: the dots would hide it)
		return
	if row == "pair":                          # (the other hero's dots, fainter: take one and it is the one edited)
		var o: Actor = _pair_actor(1 - pair_edit)
		if o != null and o != a:
			var po := _dot_points(o)
			for k: String in po:
				var r0: float = DOT * 0.8 * (0.75 if k.begins_with("elbow") or k.begins_with("knee") else (0.6 if k.begins_with("turn") else 1.0))
				canvas.draw_circle(po[k], r0 + 1.5, Color(1, 1, 1, 0.55), true, -1.0, true)
				canvas.draw_circle(po[k], r0, Color(C_DOT_LIMB, 0.45), true, -1.0, true)
	var pts := _dot_points(a)
	if row == "pair" and pts.has("foot_l") and pts.has("foot_r"):
		var fl: Vector2 = pts["foot_l"]
		var fr: Vector2 = pts["foot_r"]
		var fy: float = maxf(fl.y, fr.y) + 34.0
		canvas.draw_line(Vector2(minf(fl.x, fr.x) - 30.0, fy), Vector2(maxf(fl.x, fr.x) + 30.0, fy), Color("3fbf7f"), 5.0, true)
	for k: String in pts:
		var at: Vector2 = pts[k]
		var col: Color = C_DOT_BODY if k in ["body", "neck", "head", "shoulder_l", "shoulder_r"] else C_DOT_LIMB
		var big: float = DOT * (1.25 if k == _drag or k == _hover else 1.0) * (0.75 if k.begins_with("elbow") or k.begins_with("knee") else (0.6 if k.begins_with("turn") else 1.0))
		if k.begins_with("hand"):                # a ring: the hand under it stays seen (a filled dot hid the palm)
			canvas.draw_arc(at, big, 0.0, TAU, 40, Color.WHITE, 4.5, true)
			canvas.draw_arc(at, big, 0.0, TAU, 40, Color(col, 0.95), 2.2, true)
			canvas.draw_circle(at, 2.5, Color.WHITE, true, -1.0, true)
			continue
		canvas.draw_circle(at, big + 2.0, Color.WHITE, true, -1.0, true)
		canvas.draw_circle(at, big, Color(col, 0.95 if k == _drag or k == _hover else 0.8), true, -1.0, true)
	var font := ThemeDB.fallback_font
	var name := _drag if _drag != "" else _hover
	if name != "":
		var at2: Vector2 = pts[name] + Vector2(22, -18)
		var text: String = DOT_NAMES.get(name, name)
		if name.begins_with("hand") or name.begins_with("turn"):
			var arm: Dictionary = pose_now.get("arm_" + name.right(1), {})
			var extra: Array = []
			if arm.has("look"):
				extra.append(LOOK_NAMES.get(arm["look"], arm["look"]))
			if arm.has("wrist"):
				extra.append("поворот %d°" % int(arm["wrist"]))
			if arm.get("elbow", null) is String:
				extra.append(ELBOW_NAMES.get(arm["elbow"], arm["elbow"]))
			if not extra.is_empty():
				text += " · " + ", ".join(extra)
		var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
		# above the dot (beside it the label lay on the hand being moved)
		at2 = pts[name] + Vector2(-size.x * 0.5, -DOT * 1.6 - 14.0)
		at2.x = clampf(at2.x, 14.0, SIZE.x - size.x - 14.0)
		canvas.draw_rect(Rect2(at2 + Vector2(-10, -size.y + 2), size + Vector2(20, 10)), C_INK, true)
		canvas.draw_string(font, at2, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if tab == 2 and _locedit != null and _locedit.key(event.keycode):
			return
		if event.keycode == KEY_F and tab == 1 and not (_save_id != null and (_save_id.has_focus() or _save_title.has_focus())):
			_fix()
		elif event.keycode == KEY_SPACE and not OS.has_feature("web"):     # (the master's page: Space held = a take)
			_set_paused(not paused)
		elif event.keycode in [KEY_LEFT, KEY_RIGHT] and tab == 1 and _look_btns.has(_look_last) 				and not (_save_id != null and (_save_id.has_focus() or _save_title.has_focus())):
			_step_look(_look_last, -1 if event.keycode == KEY_LEFT else 1)
		elif event.keycode == KEY_PERIOD:
			_set_paused(true)
			_steps_wanted += 1


## The dots take the mouse BEFORE the stage's own layers (titles, effects: full-screen controls that would eat
## every click), but only over the stage and not over the clock under the hero.
func _input(event: InputEvent) -> void:
	if not (event is InputEventMouse):
		return
	if row == "pair" and (_stand_drag >= 0 or _drag == ""):
		var m0: Vector2 = get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
		var over: bool = m0.x < SIZE.x
		if camera != null and camera.on:
			m0 = camera.transform().affine_inverse() * m0    # (a wide location: the ⇆ are in the world, as the dots)
		if (over or _stand_drag >= 0) and _stand_mouse(event, m0):
			get_viewport().set_input_as_handled()
			return
	if tab == 2 and _locedit != null:
		var ml: Vector2 = get_canvas_transform().affine_inverse() * (event as InputEventMouse).position
		if (ml.x < _picture().x or _locedit.busy()) and _locedit.mouse(event, ml):
			get_viewport().set_input_as_handled()
		return
	if tab != 1 and not _pause_dots():
		return
	var a := _edited()
	if a == null:
		return
	var m: Vector2 = get_canvas_transform().affine_inverse() * (event as InputEventMouse).position   # (the event's own spot, never the OS cursor)
	# (the strip at the bottom is the desktop panel's clock under the hero; a page has nothing there, and the feet's
	# dots stand right on its edge - a press on a foot's lower half was not taken, «вторую ногу никак», 14.12)
	if (m.x >= SIZE.x or m.y >= SIZE.y - (0.0 if no_panel else 160.0)) and _drag == "":
		_hover = ""
		return
	if camera != null and camera.on:
		m = camera.transform().affine_inverse() * m      # (a wide location: the dots are in the world, the camera moved)
	if tab != 1:
		# a pause of an action: its dots are on the heroes; pressing one holds the frame to edit, and the press goes on
		# as the dot's drag (the owner, 05.12: the dots' switch on and no dots on a pause read as a bug)
		if not (event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
			_hover = ""
			return
		var o0: Actor = _pair_actor(1 - pair_edit) if row == "pair" else null
		if _pick(a, m) == "" and (o0 == null or _pick(o0, m) == ""):
			if o0 != null and _on_puppet(o0, a, m):    # (the other puppet itself pressed: it is the one chosen)
				_pick_edit(1 - pair_edit)
				get_viewport().set_input_as_handled()
			return
		if not paused:                         # (a dot taken while it plays: the movement stops right there)
			_set_paused(true)
		_frame_start()
		if tab != 1:
			return
		a = _edited()
	if row == "pair" and _drag == "" and _dots_on and hand_cam <= 0.0 and event is InputEventMouseButton 			and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT 			and _pick(a, m) == "":
		var ko := 1 - pair_edit
		var other: Actor = _pair_actor(ko)
		if other != null and (_pick(other, m) != "" or _on_puppet(other, a, m)):
			_pick_edit(ko)
			a = _edited()
	if _dots_mouse(event, a, m):
		get_viewport().set_input_as_handled()


## A press on the puppet `a` itself, not on `than` (a pair: the one pressed is the one chosen): inside the box of its
## dots, a little wider, and nearer to its body than to the other's (arms round each other cross the boxes).
func _on_puppet(a: Actor, than: Actor, m: Vector2) -> bool:
	var pts := _dot_points(a)
	if pts.is_empty() or not pts.has("body"):
		return false
	var box := Rect2(pts["body"], Vector2.ZERO)
	for k: String in pts:
		box = box.expand(pts[k])
	if not box.grow(36.0).has_point(m):
		return false
	var other: Dictionary = _dot_points(than) if than != null else {}
	return not other.has("body") or absf(m.x - (pts["body"] as Vector2).x) < absf(m.x - (other["body"] as Vector2).x)


func _dots_mouse(event: InputEvent, a: Actor, m: Vector2) -> bool:
	if not _dots_on or hand_cam > 0.0:
		_hover = ""
		return false
	if event is InputEventMouseMotion:
		if _drag != "":
			_drag_to(a, _drag, m + _drag_off)
			return true
		_hover = _pick(a, m)
		return false
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		var k := _pick(a, m)
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed and k != "":
				_drag = k
				_drag_off = _dot_points(a)[k] - m
				_drag_pivot = a.puppet.body_position()
				return true
			if not e.pressed and _drag != "":
				_emit("pose", {"dot": _drag, "who": a.id, "pose": _in_angles(pose_now, a)})
				_drag = ""
				return true
			return false
		elif e.pressed and e.button_index == MOUSE_BUTTON_RIGHT and k.begins_with("hand"):
			if e.shift_pressed:
				_arm_to_place(a, "arm_" + k.right(1))        # (the elbow is chosen for a place, not for angles)
			var arm: Dictionary = pose_now["arm_" + k.right(1)]
			if e.shift_pressed:
				var i := (ELBOWS.find(str(arm.get("elbow", ""))) + 1) % ELBOWS.size()
				if ELBOWS[i] == "":
					arm.erase("elbow")
				else:
					arm["elbow"] = ELBOWS[i]
			else:
				var j := (LOOKS.find(str(arm.get("look", "auto"))) + 1) % LOOKS.size()
				if LOOKS[j] == "auto":
					arm.erase("look")
				else:
					arm["look"] = LOOKS[j]
				_show_looks()
			_apply_pose()
			return true
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and k.begins_with("hand"):
			var arm2: Dictionary = pose_now["arm_" + k.right(1)]
			var w := clampf(float(arm2.get("wrist", 0.0)) + (5.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -5.0), -80.0, 80.0)
			if absf(w) < 0.5:
				arm2.erase("wrist")
			else:
				arm2["wrist"] = w
			_apply_pose()
			return true
	return false


func _pick(a: Actor, m: Vector2) -> String:
	var best := ""
	var best_d := REACH
	var pts := _dot_points(a)
	for k: String in pts:
		var d: float = (pts[k] as Vector2).distance_to(m)
		if d < best_d:
			best_d = d
			best = k
	return best


## A dot pulled to a point of the stage: the pose in the action's measures (arm and leg lengths from the
## shoulder, the hip, the foot's place; degrees), for the action's right side.
func _drag_to(a: Actor, k: String, to: Vector2) -> void:
	to = _dots_rel(a).affine_inverse() * to       # (told where the dots are drawn; the puppet is moved in its own layer)
	if (k == "body" or k.begins_with("foot") or k.begins_with("knee")) and pose_now.get("legs", null) is Dictionary:
		(pose_now["legs"] as Dictionary).erase("seat")
	var mo: MotionScript = a.motion
	var p: Puppet = a.puppet
	if k.begins_with("hand"):
		# the arm is set in ANGLES, the elbow staying on the side it is bent to now (a place for the hand let the
		# engine pick the elbow, and it flipped over as the hand went up)
		var c: Variant = p.chains["hand_" + k.right(1)]
		var sh0: Vector2 = p.joint_position(c.a.name)
		var el0: Vector2 = p.joint_position(c.b.name)
		var wr0: Vector2 = p.joint_position(c.end.name)
		var target: Vector2 = to - (p.handle_position(k) - wr0)       # (the dot is on the hand, the arm ends at the wrist)
		# one hand at a time on the chest: with the other already past the middle, this one stops at it (the owner,
		# 28.11: arms crossed on the chest are no gesture, «так даже сделать нельзя было»)
		var other: String = "hand_" + ("l" if k.right(1) == "r" else "r")
		if p.chains.has(other):
			# (the middle is the BODY's own line, counted in its frame: on a hero lying on his side the line stood
			# upright through his hips, and a hand laid along the body stopped at it - «руку ровно положить не могу»,
			# the owner, 14.12)
			var rn: Node2D = p.root.node
			var sh_l: Vector2 = rn.to_local(sh0)
			var t_l: Vector2 = rn.to_local(target)
			var o_sh: Vector2 = rn.to_local(p.joint_position(p.chains[other].a.name))
			var o_wr: Vector2 = rn.to_local(p.joint_position(p.chains[other].end.name))
			if o_wr.x * signf(o_sh.x) < 0.0 and t_l.x * signf(sh_l.x) < 0.0:
				t_l.x = 0.0
				target = rn.to_global(t_l)
		var ch3 := "arm_" + k.right(1)
		# (the side is the POSE's: the drawn arm lags behind a fast mouse, and read from it the elbow flipped to and fro)
		var bend: float = 0.0
		var l1: float = sh0.distance_to(el0)
		var l2: float = el0.distance_to(wr0)
		if absf((wr0 - sh0).normalized().cross((el0 - sh0).normalized())) > 0.25:
			bend = signf((wr0 - sh0).cross(el0 - sh0))          # (an arm clearly bent: as it is drawn)
		else:                                                   # (straight: the elbow out and down, never into the body)
			var best := -INF
			for b: float in [1.0, -1.0]:
				var e: Vector2 = _ik_elbow(sh0, target, l1, l2, b)
				var score: float = (e.x - sh0.x) * mo._sign(ch3) + (e.y - sh0.y)
				if score > best:
					best = score
					bend = b
		var e_now: Variant = pose_now.get(ch3, {}).get("elbow", null)
		if (e_now is float or e_now is int) and absf(float(e_now)) >= 1.0:
			bend = signf(float(e_now)) * mo._sign(ch3)
		elif _bend.has(ch3):
			bend = _bend[ch3]
		_bend[ch3] = bend if bend != 0.0 else 1.0
		_set_arm(a, ch3, _ik_elbow(sh0, target, l1, l2, _bend[ch3]), target)
	elif k.begins_with("turn"):
		# the hand turned in the wrist, the arm left as it is: the angle from the forearm's line to the mouse
		var c4: Variant = p.chains["hand_" + k.right(1)]
		var wr4: Vector2 = p.joint_position(c4.end.name)
		var el4: Vector2 = p.joint_position(c4.b.name)
		var ch4 := "arm_" + k.right(1)
		var rel: float = rad_to_deg(wrapf((to - wr4).angle() - (wr4 - el4).angle(), -PI, PI)) * mo._sign(ch4)
		if not (pose_now.get(ch4, null) is Dictionary):
			pose_now[ch4] = {}
		var w4: float = snappedf(clampf(rel, -MotionScript.WRIST_MAX, MotionScript.WRIST_MAX), 1.0)
		if absf(w4) < 2.0:
			pose_now[ch4].erase("wrist")
		else:
			pose_now[ch4]["wrist"] = w4
	elif k.begins_with("elbow"):
		var c2: Variant = p.chains["hand_" + k.right(1)]
		var sh2: Vector2 = p.joint_position(c2.a.name)
		var up_len: float = sh2.distance_to(p.joint_position(c2.b.name))
		_set_arm(a, "arm_" + k.right(1), sh2 + (to - sh2).normalized() * up_len, p.joint_position(c2.end.name))
		_bend.erase("arm_" + k.right(1))         # (the side is the one the elbow was pulled to: in the pose now)
	elif k.begins_with("knee"):
		# the whole leg turns in the hip toward the mouse, the knee keeping its bend; the legs go FREE (in angles)
		_legs_free(a)
		var sd: String = k.right(1)
		var fc: Variant = p.chains["foot_" + sd]
		var th: float = (to - p.joint_position(fc.a.name)).angle()
		pose_now["legs"]["hip_" + sd] = snappedf(rad_to_deg(wrapf((PI / 2.0 - (th - p.root.node.global_rotation)) * mo._sign("foot_" + sd), -PI, PI)), 1.0)
	elif k.begins_with("foot") and bool(pose_now["legs"].has("hip_l")):
		# free legs: the foot goes where it is pulled, the leg straight when it is pulled to its full length (the
		# owner, 28.11: a flying kick, one leg bent, the other straight)
		var fc2: Variant = p.chains[k]
		var t: Vector2 = to - (p.handle_position(k) - p.joint_position(fc2.end.name))
		_leg_to(a, k, p.joint_position(fc2.a.name), t, p.root.node.global_rotation)
	elif k.begins_with("foot"):
		var home: Vector2 = mo.foot_home.get(k, p.handle_position(k))
		var off := (to - home) / mo.leg
		pose_now["legs"][k] = [snappedf(clampf(off.x * mo._sign(k), -0.9, 1.1), 0.01), snappedf(clampf(-off.y, 0.0, 1.2), 0.01)]
		# BOTH feet off the floor: nothing holds him up, he hung in the air as on a chair nobody sees. The legs go
		# free as they are and he comes down onto the floor (the owner, 14.12: one leg out, the other «никак», and
		# no way to seat or lay him)
		var up2 := true
		for f2: String in ["foot_l", "foot_r"]:
			var fv: Variant = pose_now["legs"].get(f2, [0.0, 0.0])
			if not (fv is Array) or float(fv[1]) <= 0.08:
				up2 = false
		if up2:
			_legs_free(a)
			pose_now["legs"]["drop"] = 0.0
	elif k == "body":
		var off2 := (to - mo._rest_body) / mo.leg
		# (well over his standing height: a hero pulled up out of a squat a hair too far had his legs set free as
		# they were that moment, bent, and stayed hanging so - «встать не может», 14.12. And legs that stood on the
		# floor hang STRAIGHT from the hips, not as the drawing, still on its way up, has them)
		if off2.y < -0.1:
			if not pose_now["legs"].has("hip_l") and _feet_down(pose_now):
				for sd0: String in ["l", "r"]:
					pose_now["legs"]["hip_" + sd0] = 0.0
					pose_now["legs"]["knee_" + sd0] = 0.0
					pose_now["legs"].erase("foot_" + sd0)
			_legs_free(a)                        # (up off the floor: in the air, the legs hang from the hips)
		elif off2.y > 0.03 and pose_now["legs"].has("hip_l") and _legs_under(pose_now):
			_legs_planted()                      # (pulled down: a squat - the feet back on the floor, the knees bend;
												 # free legs only went down with the body - the owner, 28.11)
												 # Only legs that point down: a hero laid out in the air, legs along
												 # the body, had them spun round like a fan onto the floor (14.12);
												 # those stay as laid, and the body falls onto the floor (motion.gd)
		# pulled down AND well aside, past where a squat can shift: he falls on that side, the legs staying behind
		# (the owner, 14.12: «тянуть вниз в сторону - он должен падать, ноги должны в сторону идти»). Decided once,
		# from the mouse against his standing place: nothing here reads the drawn body, so nothing can spin
		if not pose_now["legs"].has("hip_l") and absf(off2.x) > 0.6 and off2.y > 0.15:
			_legs_straight()
			pose_now["body"]["lean"] = signf(off2.x) * 85.0
		var free2: bool = pose_now["legs"].has("hip_l")
		# (free legs: the floor holds him, and he falls onto it by himself - a drop pressed him INTO it and the floor
		# threw him back, «лежит и прыгает»)
		pose_now["legs"]["drop"] = snappedf(clampf(off2.y, -1.0 if free2 else 0.0, 0.0 if free2 else 0.6), 0.01)
		pose_now["legs"]["shift"] = snappedf(clampf(off2.x, -0.4, 0.4), 0.01)
	elif k == "neck":
		# (round the body's place at the PRESS: counted round where the body is drawn now, a body that fell under
		# the mouse changed its own angle, which moved the body again - it shook and spun like a top, 14.12)
		var v := to - _drag_pivot
		var raw: float = rad_to_deg(atan2(v.x, -v.y))
		var was: float = float(pose_now["body"].get("lean", 0.0))
		# standing, he leans to 45 degrees; pulled well past that he FALLS: the legs let go of the floor, straight
		# along the body, and he lies down on his side (the owner, 14.12: «если я его преодолею должен упасть»)
		if not pose_now["legs"].has("hip_l") and absf(raw) > 62.0:
			_legs_straight()
		var lim: float = 95.0 if pose_now["legs"].has("hip_l") else 45.0
		if absf(raw) > 90.0 and absf(was) > 45.0 and signf(raw) != signf(was):
			raw = signf(was) * lim               # (the mouse went under him: he stays on the side he lies on)
		pose_now["body"]["lean"] = snappedf(clampf(raw, -lim, lim), 1.0)
	elif k == "head":
		# round the neck joint: aside tilts it; pulled down toward the neck, the head is drawn into the collar
		var hp: Variant = p.parts["head"]
		var drop_now: float = float(pose_now["head"].get("drop", 0.0)) if pose_now["head"] is Dictionary else 0.0
		var hh: float = (hp.painted as Rect2).size.y * absf(p.scale.y)
		var neck: Vector2 = (hp.node.global_position as Vector2) - Vector2(0.0, drop_now * hh)    # (where it sits undrawn)
		var v2: Vector2 = to - neck
		var crown_len: float = absf(hp.painted.position.y + hp.painted.size.y * 0.1) * absf(p.scale.y)
		var tilt: float = snappedf(clampf(rad_to_deg(atan2(v2.x, -v2.y)) - float(pose_now["body"].get("lean", 0.0)), -35.0, 35.0), 1.0)
		var drop: float = snappedf(clampf((crown_len - v2.length()) / maxf(hh, 1.0), -0.15, 0.25), 0.01)
		pose_now["head"] = tilt if absf(drop) < 0.02 else {"tilt": tilt, "drop": drop}
	elif k.begins_with("shoulder"):
		var ch2 := "arm_" + k.right(1)
		var up_now: float = float(pose_now[ch2].get("shoulder", 0.0))
		var home_y: float = p.chains["hand_" + k.right(1)].a.node.global_position.y + up_now * mo.arm
		var up: float = snappedf(clampf((home_y - to.y) / mo.arm, -0.08, 0.16), 0.01)
		if absf(up) < 0.01:
			pose_now[ch2].erase("shoulder")
		else:
			pose_now[ch2]["shoulder"] = up
	_apply_pose()


## The legs on the floor again (a squat asked by the body pulled down): the feet back on their places.
## Whether free legs point down, under the body, as in a squat (both hips within 40 degrees, the body upright):
## then pulling the body down plants them again.
static func _legs_under(pose: Dictionary) -> bool:
	var lg: Dictionary = pose.get("legs", {})
	var lean: float = float(pose.get("body", {}).get("lean", 0.0)) if pose.get("body", {}) is Dictionary else 0.0
	return absf(lean) < 30.0 and absf(float(lg.get("hip_l", 0.0))) < 40.0 and absf(float(lg.get("hip_r", 0.0))) < 40.0


## A free leg reaching from its hip (at `hip_at`, px) to the ankle place `t`: the leg turns in the hip and bends at the
## knee the way it bends now; out of reach it points at it, straight. `turn`: the body's turn the hip angle counts from.
func _leg_to(a: Actor, k: String, hip_at: Vector2, t: Vector2, turn: float) -> void:
	var p: Puppet = a.puppet
	var mo: Variant = a.motion
	var fc: Variant = p.chains[k]
	var hip_now: Vector2 = p.joint_position(fc.a.name)
	var kn: Vector2 = p.joint_position(fc.b.name)
	var an: Vector2 = p.joint_position(fc.end.name)
	var l1: float = hip_now.distance_to(kn)
	var l2: float = kn.distance_to(an)
	var d: float = clampf(hip_at.distance_to(t), absf(l1 - l2) + 0.5, l1 + l2 - 0.01)
	var ang: float = acos(clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
	var bend: float = signf((kn - hip_now).cross(an - hip_now))
	if bend == 0.0:
		bend = float(_bend.get(k, -mo._sign(k)))
	_bend[k] = bend
	var base: float = (t - hip_at).angle()
	var th2: float = base - bend * ang
	var knee_at: Vector2 = hip_at + Vector2.from_angle(th2) * l1
	var sh2: float = (hip_at + Vector2.from_angle(base) * d - knee_at).angle()
	var s2: float = mo._sign(k)
	var sd: String = k.right(1)
	pose_now["legs"]["hip_" + sd] = snappedf(rad_to_deg(wrapf((PI / 2.0 - (th2 - turn)) * s2, -PI, PI)), 1.0)
	pose_now["legs"]["knee_" + sd] = snappedf(rad_to_deg(wrapf((th2 - sh2) * s2, -PI, PI)), 1.0)


## Planted legs with both feet on their places on the floor.
static func _feet_down(pose: Dictionary) -> bool:
	for f: String in ["foot_l", "foot_r"]:
		var v: Variant = pose.get("legs", {}).get(f, [0.0, 0.0])
		if not (v is Array) or (v as Array).size() < 2 or absf(float(v[0])) > 0.02 or absf(float(v[1])) > 0.02:
			return false
	return true


## The legs let go of the floor and hang straight along the body (a fall): free, in angles, said outright - read
## from a drawing that is still on its way they came out as nonsense (hip 121, knee -89) and he was twisted.
func _legs_straight() -> void:
	var lg: Dictionary = pose_now["legs"]
	for sd: String in ["l", "r"]:
		lg["hip_" + sd] = 0.0
		lg["knee_" + sd] = 0.0
		lg.erase("foot_" + sd)
	lg["drop"] = 0.0


func _legs_planted() -> void:
	var lg: Dictionary = pose_now["legs"]
	for sd: String in ["l", "r"]:
		lg.erase("hip_" + sd)
		lg.erase("knee_" + sd)
		lg["foot_" + sd] = [0.0, 0.0]


## The legs said in ANGLES from now on (a knee pulled, the body lifted off the floor): as the hero stands now.
func _legs_free(a: Actor) -> void:
	var lg: Dictionary = pose_now["legs"]
	if lg.has("hip_l"):
		return
	var p: Puppet = a.puppet
	var turn: float = p.root.node.global_rotation
	for sd: String in ["l", "r"]:
		var ch: Variant = p.chains["foot_" + sd]
		var s: float = a.motion._sign("foot_" + sd)
		var th: float = (p.joint_position(ch.b.name) - p.joint_position(ch.a.name)).angle()
		var sh: float = (p.joint_position(ch.end.name) - p.joint_position(ch.b.name)).angle()
		lg["hip_" + sd] = snappedf(rad_to_deg(wrapf((PI / 2.0 - (th - turn)) * s, -PI, PI)), 1.0)
		lg["knee_" + sd] = snappedf(rad_to_deg(wrapf((th - sh) * s, -PI, PI)), 1.0)
		lg.erase("foot_" + sd)


# ----------------------------------------------------------------------------- the files

func _actions_stamp() -> String:
	var s := ""
	for d: String in [ProjectSettings.globalize_path("res://actions"), world_actions_dir, live_actions_dir]:
		if d == "" or not DirAccess.dir_exists_absolute(d):
			continue
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".json") and not f.ends_with(".check.json"):
				s += "%s:%d;" % [f, FileAccess.get_modified_time(d.path_join(f))]
	return s


# ----------------------------------------------------------------------------- live actions (web)
# The owner, 13.12: «нужна опция, чтобы ты мог менять, а я сразу видел». In the browser the library is the copy baked
# into the pack; `tadam master` says, every second, which action files are on disk and when each was changed
# (cfg "live": /live/actions). A changed one is fetched into LIVE_DIR, which the library reads first, and the action
# on the stage plays again (_watch_files) - no page reload, no new pack. A file gone from disk goes from LIVE_DIR too.

const LIVE_DIR := "user://live/actions"
var _live_http: HTTPRequest = null
var _live_seen: Dictionary = {}    # file name -> its modified time as the master said when it was fetched
var _live_queue: Array = []        # [name, time] still to fetch
var _live_t := 1.0
var _live_busy := false


## A TAKE (the owner, 13.12: «зажимаю пробел — идёт запись, отпускаю — всё, что накопилось, даю тебе»): while Space
## is held the puppets' poses are written 20 times a second (as the dots set them); let go, the take is played back
## once as it was, a line goes into the journal and the take goes to the master (POST /live/take) for Claude, who
## turns it into a movement.
const REC_FPS := 20.0
const REC_MAX := 60.0                 # seconds: a forgotten Space does not write for ever
var _rec_on := false
var _rec_t0 := 0
var _rec_next := 0.0
var _rec_frames: Array = []
var _rec_hands_last := ""
var _rec_n := 0
var _take_post: HTTPRequest = null
var _takes: Array = []                # this session's takes in order: the strip «1 · 2,3 с», «2 · 1,8 с» … (the owner, 13.12)


func _rec_start() -> void:
	if _rec_on:
		return
	if tab == 0 and _frame.is_empty() and _pause_dots():   # the movement stops where it is and the take is of the dots' pose,
		_set_paused(true)                                    # not of a puppet still swinging in its loop (a take of «туда-сюда»)
		_frame_start()
	_rec_on = true
	_rec_t0 = Time.get_ticks_msec()
	_rec_next = 0.0
	_rec_frames = []
	_rec_hands_last = ""
	_say("● Запись: двигайте точки, отпустите пробел — запись кончится.")
	_log("rec", "запись %d началась" % (_rec_n + 1))


func _rec_tick() -> void:
	if not _rec_on:
		return
	var t := float(Time.get_ticks_msec() - _rec_t0) / 1000.0
	if t > REC_MAX:
		_rec_stop()
		return
	if t < _rec_next:
		return
	_rec_next = t + 1.0 / REC_FPS
	var fr := {"t": snappedf(t, 0.01), "heroes": _rec_poses()}
	var hs := JSON.stringify(hand_custom)              # the hand («Кисть») as it changes during the take: fingers that
	if hs != _rec_hands_last:                          # curl while the arm stays (to beckon) are the movement (13.12)
		fr["hands"] = hand_custom.duplicate(true)
		_rec_hands_last = hs
	_rec_frames.append(fr)


## Every hero's pose for a take: the one the dots are on as the dots set it (pose_now: the drawn puppet catches up
## with it only later - a take of the drawn one missed the whole drag, 13.12), the others as they stand.
func _rec_poses() -> Dictionary:
	var heroes := {}
	var dots_on := tab == 1 or not _frame.is_empty()
	for a: Actor in actors.values():
		if dots_on and row == "pair" and (a.id == hero_id or a.id == partner_id):
			heroes[a.id] = _in_angles(_pose_for(0 if a.id == hero_id else 1).duplicate(true), a)
		elif dots_on and a == _edited():
			heroes[a.id] = _in_angles(pose_now.duplicate(true), a)
		else:
			heroes[a.id] = _capture(a)
	return heroes


func _rec_stop() -> void:
	if not _rec_on:
		return
	_rec_on = false
	var t := float(Time.get_ticks_msec() - _rec_t0) / 1000.0
	if _rec_frames.is_empty():        # a short tap = one pose (the owner, 13.12: «ставлю руку, нажимаю пробел, отпускаю»)
		_rec_frames.append({"t": 0.0, "heroes": _rec_poses()})
	_rec_n += 1
	var titles := {}
	for a: Actor in actors.values():
		titles[a.id] = str(_hero_def(a.id).get("title", a.id))
	var take := {"n": _rec_n, "seconds": snappedf(t, 0.01), "fps": REC_FPS, "action": chosen, "step": _held_step() if tab == 0 else -1,
		"heroes": titles, "frames": _rec_frames, "hands": hand_custom.duplicate(true), "layers": hand_layer.duplicate(true)}
	_takes.append(take)
	_dirty_state = true
	_log("rec", "запись %d: %.1f с, %d поз" % [_rec_n, t, _rec_frames.size()])
	_say("Запись %d: %.1f с. Играет, как записалась." % [_rec_n, t])
	_rec_play(_rec_frames)
	if OS.has_feature("web") and live_actions_dir != "":
		if _take_post == null:
			_take_post = HTTPRequest.new()
			add_child(_take_post)
		_take_post.cancel_request()
		_take_post.request(_live_url("/live/take"), PackedStringArray(["content-type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(take))


func _take_cmd(what: String, n: int) -> void:
	var hit: Array = _takes.filter(func(t: Dictionary) -> bool: return int(t["n"]) == n)
	match what:
		"play":
			if not hit.is_empty():
				_rec_play(hit[0]["frames"])
		"all":                         # ▶ with takes and no steps: all the takes in order, one after another
			var all: Array = []
			var off := 0.0
			for t: Dictionary in _takes:
				for fr: Dictionary in t["frames"]:
					all.append({"t": off + float(fr["t"]) + 0.3, "heroes": fr["heroes"]})
				off += float(t["seconds"]) + 0.3
			_rec_play(all)
		"del":
			_takes = _takes.filter(func(t: Dictionary) -> bool: return int(t["n"]) != n)
			_log("rec", "запись %d убрана" % n)
		"clear":
			_takes = []
		"send":                        # all the takes, in order, to Claude as ONE movement: POST /live/batch
			if _takes.is_empty():
				_say("Записей нет: зажмите пробел и двигайте точки.")
				return
			if OS.has_feature("web") and live_actions_dir != "":
				if _take_post == null:
					_take_post = HTTPRequest.new()
					add_child(_take_post)
				_take_post.cancel_request()
				_take_post.request(_live_url("/live/batch"), PackedStringArray(["content-type: application/json"]), HTTPClient.METHOD_POST,
					JSON.stringify({"action": chosen, "takes": _takes}))
			_log("rec", "передано Claude: записей %d (%s)" % [_takes.size(), ", ".join(_takes.map(func(t: Dictionary) -> String: return str(t["n"])))])
			_say("Передано Claude: записей %d." % _takes.size())
	_dirty_state = true


## The take played back as it was written: every 2nd pose a step (10 a second), the time between them kept; at its
## end the hero stays in the take's last pose and the dots are on it (it is the pose they edit next).
func _rec_play(frames: Array) -> void:
	if frames.is_empty():
		return
	var last_fr: Dictionary = frames[-1]
	for a: Actor in actors.values():
		var phases: Array = []
		var last_t := 0.0
		for i in range(0, frames.size(), 2):
			var fr: Dictionary = frames[i]
			if not (fr["heroes"] as Dictionary).has(a.id):
				continue
			var ph := _full(fr["heroes"][a.id])
			ph["time"] = maxf(float(fr["t"]) - last_t, 0.02) if i > 0 else 0.15
			last_t = float(fr["t"])
			phases.append(ph)
		if phases.is_empty():
			continue
		var hold := _full(last_fr["heroes"].get(a.id, phases[-1]))
		hold["time"] = 1.0
		hold["loop"] = true
		phases.append(hold)
		for r in a.motion.runs:
			if r.id in ["_pose", "_take"]:
				r.done = true
				r.owned.clear()
		a.motion.runs = a.motion.runs.filter(func(r) -> bool: return not r.done)
		a.motion.play({"id": "_pose", "phases": phases})
	var m := _edited()
	if m != null and (last_fr["heroes"] as Dictionary).has(m.id) and (tab == 1 or not _frame.is_empty()):
		if row == "pair":
			pair_pose[pair_edit] = (last_fr["heroes"][m.id] as Dictionary).duplicate(true)
		pose_now = (last_fr["heroes"][m.id] as Dictionary).duplicate(true)


## WHAT IS ON THE STAGE NOW, for Claude (the owner, 13.12: «я выставляю — ты сразу видишь»): twice a second, when it
## changed, the master gets the chosen movement, the step, every hero's pose as the dots set it (angles, hands,
## legs, body, head), a new movement's steps and the unsaved edit of the chosen one; Claude reads GET /live/now.
var _live_post: HTTPRequest = null
var _live_post_busy := false
var _live_now_t := 0.0
var _live_now_last := ""


func _live_now_tick(delta: float) -> void:
	_live_now_t += delta
	if _live_now_t < 0.5 or _live_post_busy:
		return
	_live_now_t = 0.0
	var heroes := {}
	for a: Actor in actors.values():
		# (and the hand as it is posed in «Кисть»: the 3D hand turned, fingers bent - a take of angles only lost it, 13.12)
		heroes[a.id] = {"title": str(_hero_def(a.id).get("title", a.id)), "pose": _capture(a), "hand": hand_custom.get(a.id, {}), "hand_layer": hand_layer.get(a.id, {})}
	var r: Variant = _run_of(_main()) if tab == 0 else null
	var now := {"action": chosen, "title": _title_of(actions()[chosen], chosen) if chosen != "" and actions().has(chosen) else "",
		"step": (r.step() if r != null and r.i < r.phases.size() else (int(_frame["heroes"].values()[0].get("phase", -1)) if not _frame.is_empty() else _held_step() if tab == 0 else -1)),
		"editing_step": not _frame.is_empty(), "new_movement": tab == 1, "heroes": heroes,
		"new_steps": poses if tab == 1 else [], "edit": drafts.get(chosen, null) if chosen != "" else null}
	var text := JSON.stringify(now)
	if text == _live_now_last:
		return
	_live_now_last = text
	if _live_post == null:
		_live_post = HTTPRequest.new()
		add_child(_live_post)
	_live_post_busy = true
	_live_post.request_completed.connect(func(_r: int, _c: int, _h: PackedStringArray, _b: PackedByteArray) -> void: _live_post_busy = false, CONNECT_ONE_SHOT)
	if _live_post.request(_live_url("/live/now"), PackedStringArray(["content-type: application/json"]), HTTPClient.METHOD_POST, text) != OK:
		_live_post_busy = false
		_live_now_last = ""


func _live_url(path: String) -> String:
	return str(JavaScriptBridge.eval("location.origin", true)) + path


func _live_tick(delta: float) -> void:
	if live_actions_dir == "":
		return
	_live_now_tick(delta)
	if _live_busy:
		return
	_live_t += delta
	if _live_t < 1.0:
		return
	_live_t = 0.0
	if _live_http == null:
		_live_http = HTTPRequest.new()
		add_child(_live_http)
	_live_busy = true
	_live_http.request_completed.connect(_live_got_list, CONNECT_ONE_SHOT)
	if _live_http.request(_live_url(str(cfg["live"]))) != OK:
		_live_http.request_completed.disconnect(_live_got_list)
		_live_busy = false
		_live_http.queue_free()          # (a stuck request: a new HTTPRequest next time)
		_live_http = null


func _live_got_list(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	_live_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var got: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (got is Dictionary) or not (got.get("files", null) is Dictionary):
		return
	var files: Dictionary = got["files"]
	var gone := false
	for name: String in DirAccess.get_files_at(LIVE_DIR):     # (a copy an earlier visit left counts too)
		if not files.has(name):
			_live_seen.erase(name)
			DirAccess.remove_absolute(LIVE_DIR.path_join(name))
			gone = true
	_live_queue.clear()
	for name: String in files:
		if str(_live_seen.get(name, "")) != str(files[name]):
			_live_queue.append([name, files[name]])
	if _live_queue.is_empty() and not files.is_empty() and not live_is_world and not live_full:
		live_full = true                  # (every file of the core library is here: the baked copy steps aside)
		gone = true
	if gone:
		_stamp = ""                       # (the watcher reads the library again)
	_live_next()


func _live_next() -> void:
	if _live_queue.is_empty():
		return
	var names: Array = []
	for it: Array in _live_queue:
		names.append(str(it[0]))
	_live_busy = true
	_live_http.request_completed.connect(_live_got_batch, CONNECT_ONE_SHOT)
	if _live_http.request(_live_url("%s?get=%s" % [str(cfg["live"]), ",".join(names)])) != OK:
		_live_http.request_completed.disconnect(_live_got_batch)
		_live_queue.clear()
		_live_busy = false


## The changed files, all in one answer (a first look fetches the whole library at once: ~90 files).
func _live_got_batch(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	_live_busy = false
	var queue := _live_queue.duplicate()
	_live_queue.clear()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var got: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (got is Dictionary) or not (got.get("texts", null) is Dictionary):
		return
	var texts: Dictionary = got["texts"]
	var wrote := false
	for it: Array in queue:
		var name := str(it[0])
		var text: Variant = texts.get(name, null)
		if not (text is String) or not (JSON.parse_string(text) is Dictionary):
			continue
		var f := FileAccess.open(LIVE_DIR.path_join(name), FileAccess.WRITE)
		if f != null:
			f.store_string(text)
			f.close()
			_live_seen[name] = it[1]
			wrote = true
			var aid := name.get_basename()
			if drafts.has(aid) and not _draft_copy.has(aid):   # Claude's new version of it wins over an old unsaved edit
				drafts.erase(aid)                              # here (the owner, 13.12: «будто ничего не меняется» -
				_draft_orig.erase(aid)                         # the edit kept playing the movement as it was)
				_draft_n.erase(aid)
				_draft_saved.erase(aid)
				_draft_steps.erase(aid)
				_log("live", "«%s» пришло новое: несохранённая правка снята" % aid)
	if wrote:
		_stamp = ""                       # (a second's clock can miss two writes: the watcher is told outright)


## An action file changed on disk (Claude wrote it): read the library again; the action on the stage plays again.
func _watch_files() -> void:
	var st := _actions_stamp()
	if st != _stamp:
		_stamp = st
		# (another action's file, or the chosen one while its step is being edited: the stage is left alone - a
		# replay would take the owner's step and dots away from under his hand, 13.12)
		var was := JSON.stringify(actions()[chosen]) if chosen != "" and actions().has(chosen) else ""
		reload_actions()
		_overlay_drafts()
		_fill_tiles()
		_publish_catalog()
		var same := chosen != "" and actions().has(chosen) and JSON.stringify(actions()[chosen]) == was
		if tab == 0 and chosen != "" and actions().has(chosen) and not same and _frame.is_empty():
			_play(chosen)
			_say("Файл изменился — «%s» играет заново." % _title_of(actions()[chosen], chosen))
			_log("file", "файл действия изменился, «%s» играет заново" % _title_of(actions()[chosen], chosen))
	var dir: String = str(cfg.get("state_dir", ""))
	if dir == "":
		return
	var cmd_path := dir.path_join("cmd.json")
	if FileAccess.file_exists(cmd_path):
		var c: Variant = JSON.parse_string(FileAccess.get_file_as_string(cmd_path))
		if c is Dictionary and int(c.get("n", 0)) > _cmd_seen:
			_cmd_seen = int(c["n"])
			match str(c.get("do", "")):
				"fix":
					_log("ai", "ИИ попросил запомнить позу")
					if tab == 1:
						_fix()
				"pose":
					if c.get("pose", null) is Dictionary:
						pose_now = c["pose"]
						_apply_pose()
				"play":
					if actions().has(str(c.get("action", ""))):
						_show_mode(0)
						_pick_action(str(c["action"]))
				"run":                       # {"do": "run", "cmds": ["loc:barn_ring", "layer:arm_r:partner"]}
					run_all(c.get("cmds", []))
			_dirty_state = true


func _load_poses() -> void:
	var dir: String = str(cfg.get("state_dir", ""))
	if dir == "" or not FileAccess.file_exists(dir.path_join("poses.json")):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("poses.json")))
	if d is Dictionary and d.get("poses", null) is Array:
		poses = d["poses"]
		pose_loops = d["loops"] if d.get("loops", null) is Array else []
	if FileAccess.file_exists(dir.path_join("cmd.json")):
		var c: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("cmd.json")))
		_cmd_seen = int(c.get("n", 0)) if c is Dictionary else 0


func _save_poses() -> void:
	var dir: String = str(cfg.get("state_dir", ""))
	if dir == "":
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("poses.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"hero": hero_id, "side": "right", "rest": rest_pose(), "poses": poses, "loops": pose_loops}, " ", false) + "\n")
	f.close()
	_dirty_state = true


## What is chosen now, for Claude: .tadam/workshop/state.json.
func _write_state() -> void:
	_dirty_state = false
	var st := state()
	if OS.has_feature("web"):                    # (the page reads it: docs/master-mode-tz.md 4)
		JavaScriptBridge.eval("window.tadamNow = %s" % JSON.stringify(st), true)
		return
	var dir: String = str(cfg.get("state_dir", ""))
	if dir == "":
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("state.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(st, " ", false) + "\n")
	f.close()


## WHAT IS CHOSEN NOW: the window's state as the page and Claude see it (state.json, window.tadamNow).
## «Кисть»: the hands being made onto every hero in view (again after a reload: new puppets).
func _hand_apply() -> void:
	for a: Actor in actors.values():
		var lay: Dictionary = hand_layer.get(a.id, {})
		a.motion.hand_layer = lay.duplicate()
		# (and drawn so at once: a paused stage does not step, motion.gd sets the layers only when it does)
		for arm: String in lay:
			var chain: Variant = a.puppet.chains.get("hand_" + arm.right(1), null)
			if chain != null:
				var z: int = maxi(chain.b.z, chain.b.sprite.z_index) + 3 if lay[arm] == "over" else chain.b.sprite.z_index - 1
				chain.end.sprite.z_index = z
				if chain.end.over != null:
					chain.end.over.z_index = z
		for arm: String in ["arm_r", "arm_l"]:
			var hp: Object = a.puppet.parts.get("hand_r" if arm == "arm_r" else "hand_l")
			if hp != null and hp.h3d != null:
				hp.h3d.set_custom(hand_custom.get(a.id, {}).get(arm, {}))


func state() -> Dictionary:
	var a := _main()
	var st := {"world": cfg.get("world", ""), "world_title": cfg.get("world_title", ""), "location": location, "location_piece": loc_sel, "location_unsaved": loc_edits.get(location, {}).keys(), "hero": hero_id, "row": row, "some": some if row == "all" else [], "partner": partner_id if row == "pair" else "", "pair_edit": pair_edit, "tab": ["mechanics", "poses", "location"][tab], "action": chosen, "side": _side, "elbow": _elbow_say,
		"view": a.view if a != null else "front", "pose": pose_now, "poses": poses.size(), "pose_selected": _sel + 1,
		"cmd_seen": _cmd_seen, "at": Time.get_datetime_string_from_system(false, true)}
	st["busy"] = _reloading or not _queued.is_empty() or not _shots.is_empty()    # (a batch of commands still under way)
	st["pair_front"] = pair_front
	st["pair_depth"] = pair_depth
	st["location_view"] = loc_view
	st["location_scale"] = loc_scale.get(location, null)
	# (every place with something not saved: the page's grid of places marks them)
	var lun: Array = []
	for l: Dictionary in cfg.get("locations", []):
		var lid := str(l.get("id", ""))
		if not (loc_edits.get(lid, {}) as Dictionary).is_empty() or not (loc_gone.get(lid, []) as Array).is_empty() or loc_scale.has(lid):
			lun.append(lid)
	st["locations_unsaved"] = lun
	st["layers"] = {"whole": _layer_now("whole") if row == "pair" else "", "arm_r": _layer_now("arm_r"), "arm_l": _layer_now("arm_l"), "legs": _layer_now("legs")}
	st["pair_front"] = pair_front
	if row == "pair":                  # (each hero's own, for its card: the one not edited keeps its pose aside)
		var lb: Array = []
		for k in 2:
			var pk: Dictionary = pose_now if k == pair_edit else _pose_for(k)
			lb.append({"arm_r": _layer_now("arm_r", pk), "arm_l": _layer_now("arm_l", pk), "legs": _layer_now("legs", pk)})
		st["layers_by"] = lb
	st["heroes"] = (cfg.get("heroes", []) as Array).map(func(h: Dictionary) -> String: return str(h.get("id", "")))
	st["locations"] = (cfg.get("locations", []) as Array).map(func(l: Dictionary) -> String: return str(l.get("id", "")))
	var titles := {}
	for h: Dictionary in cfg.get("heroes", []):
		titles[str(h.get("id", ""))] = str(h.get("title", h.get("id", "")))
	for h: Dictionary in cfg.get("proof", []):
		titles[str(h.get("id", ""))] = str(h.get("title", h.get("id", "")))
	st["hero_titles"] = titles
	st["proof"] = (cfg.get("proof", []) as Array).map(func(h: Dictionary) -> String: return str(h.get("id", "")))
	st["proof_pick"] = proof_pick
	st["core"] = bool(cfg.get("core", false))
	st["hand"] = {"arm": hand_arm, "hero": hand_hero, "cam": hand_cam, "custom": hand_custom, "layer": hand_layer, "looks": HAND3D_GD.LOOKS}
	var ltitles := {}
	for l: Dictionary in cfg.get("locations", []):
		ltitles[str(l.get("id", ""))] = str(l.get("title", l.get("id", "")))
	st["location_titles"] = ltitles
	st["gap"] = snappedf(float(pair_x[1]) - float(pair_x[0]), 0.005)
	st["paused"] = paused
	st["speed"] = speed
	st["breath"] = not still
	st["dots"] = _dots_on
	var cards: Array = []
	for i in poses.size():
		var p: Dictionary = poses[i]
		var words := _pose_words(p.get("pose", {}))
		if row == "pair" and p.get("partner", null) is Dictionary:
			words = "слева: %s · справа: %s" % [words, _pose_words(p["partner"])]
		cards.append({"n": i + 1, "words": words, "time": float(p.get("time", 0.5)), "ease": str(p.get("ease", "inout")), "hold": bool(p.get("hold", false))})
	st["cards"] = cards
	# the actions mode (docs/master-mode-tz.md М3): the action chosen, what its buttons change, what plays, the knobs
	var act: Dictionary = actions().get(chosen, {})
	st["chosen_title"] = _title_of(act, chosen) if not act.is_empty() else ""
	st["chosen_sided"] = act.get("params", {}).has("side")
	st["chosen_elbowed"] = not act.is_empty() and _elbow_works(act, chosen)
	# «Сидит на»: only for an action that sits on something (a seat among its test things)
	var seated: bool = (act.get("test_items", []) as Array).any(func(d: Dictionary) -> bool: return d.has("seat"))
	st["seats"] = _seats() if seated else []
	st["seat"] = _seat_pick if _piece_nodes.has(_seat_pick) else ""
	if _items_lib.is_empty():
		_items_lib = _item_catalog()
	st["items_lib"] = _items_lib
	st["held"] = held
	_frame_state(st)
	st["held_now"] = _held_now()
	var by := {}
	for h: String in actors:
		by[h] = _held_now(actors[h])
	st["held_by"] = by
	st["on_stage"] = actors.keys()
	st["chosen_two"] = not act.is_empty() and (act.get("group", "") == "two" or act.has("pair") or act.get("partner_only", false))
	st["energy"] = _energy
	st["tempo"] = _speed
	st["stack"] = _over_mode
	var playing: Array = []
	var m := _main()
	if m != null:
		for r in m.motion.runs:
			if not r.done and not str(r.id).begins_with("_") and r.id != "rest":
				playing.append({"id": str(r.id), "title": _title_of(actions().get(r.id, {}), str(r.id)) if actions().has(r.id) else str(r.id)})
	st["playing"] = playing
	st["log"] = _log_lines.slice(maxi(0, _log_lines.size() - 80)).map(func(e: Dictionary) -> Dictionary:
		return {"t": e.get("t", ""), "kind": LOG_KINDS.get(e.get("kind", ""), e.get("kind", "")), "text": e.get("text", "")})
	st["catalog_n"] = _catalog_n
	st["views_have"] = _views_of(_hero_def(hero_id))
	st["ready"] = _hero_def(hero_id).get("ready", {})
	# «Локация» (docs/master-mode-tz.md М4): where the camera's window is on the strip of the whole place, and every
	# piece where it stands now (moved and not saved too), all in shares of the place
	if tab == 2 and _locedit != null and camera != null and camera.on and world.x > 0.0:
		var half: Vector2 = camera.screen / camera.zoom * 0.5
		st["location_window"] = {"x": (camera.center.x - half.x) / world.x, "w": half.x * 2.0 / world.x,
			"y": (camera.center.y - half.y) / world.y, "h": half.y * 2.0 / world.y}
		var pcs: Array = []
		var put: Array = loc_extra.get(location, [])
		for pid: String in _piece_nodes:
			if pid == "":
				continue
			var r: Rect2 = _piece_nodes[pid]["rect"]
			pcs.append({"id": pid, "rect": [snappedf(r.position.x / world.x, 0.00001), snappedf(r.position.y / world.y, 0.00001), snappedf(r.size.x / world.x, 0.00001), snappedf(r.size.y / world.y, 0.00001)],
				"file": _locedit.file_of(pid), "put": put.has(pid), "group": _locedit.group_of(pid),
				"layer": (_piece_nodes[pid]["layer"] as CanvasLayer).layer, "front": (_piece_nodes[pid]["pc"] as Dictionary)["z"] == -INF,
				"base": _locedit.def_of(pid).get("base", null), "bias": float((_piece_nodes[pid]["pc"] as Dictionary).get("bias", 0.25)),
				"draw": _locedit.def_of(pid).get("draw", null)})
		st["location_pieces"] = pcs
		st["location_with"] = _locedit._sel()             # (the chosen piece and what goes with it: its group, or itself alone)
		st["location_solo"] = loc_solo
		st["location_many"] = _locedit.many()          # (several things chosen with Shift, not one group)
		st["location_gone"] = loc_gone.get(location, [])
		# (the chosen piece on the picture, in shares of it: the page's buttons stand by it)
		var pic: Vector2 = _picture()
		st["location_picture"] = [pic.x, pic.y]
		st["location_box"] = _locedit.box_of(loc_sel, pic)
		st["location_can"] = _locedit.can_depth(loc_sel)     # [further, nearer]: is there anything that way
		st["location_busy"] = _locedit.busy()
		st["location_rounding"] = _locedit._round > 0.0
	return st


## THE ACTIONS a page offers (docs/master-mode-tz.md М3): every action of the library and of the world as the tiles of
## «Действия» list them — its title, group, the world's own or not, for two or not, and why it cannot play here now.
func _catalog() -> Array:
	var out: Array = []
	for id: String in actions():
		var a: Dictionary = actions()[id]
		if id.begins_with("_") or id == "rest" or _VERSION.search(id) != null or a.get("service", false):
			continue
		out.append({"id": id, "title": _title_of(a, id), "group": str(a.get("group", "other")),
			"group_title": GROUP_TITLES.get(str(a.get("group", "other")), str(a.get("group", "other"))),
			"own": world_action_ids.has(id), "two": a.get("group", "") == "two" or a.has("pair") or a.get("partner_only", false),
			"why": _why_not(id)})
	return out


var _catalog_n := 0
## The catalogue given out (once a stage is up, and again when an action file changed): window.tadamActions on a page,
## <state>/catalog.json for Claude.
func _publish_catalog() -> void:
	var c := _catalog()
	_catalog_n += 1
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.tadamActions = %s" % JSON.stringify(c), true)
		if not _thumbs_given:                  # (the things' small pictures, once a window: the page's grid of them)
			_thumbs_given = true
			JavaScriptBridge.eval("window.tadamItemThumbs = %s" % JSON.stringify(_item_thumbs()), true)
	else:
		var dir: String = str(cfg.get("state_dir", ""))
		if dir != "":
			DirAccess.make_dir_recursive_absolute(dir)
			var f := FileAccess.open(dir.path_join("catalog.json"), FileAccess.WRITE)
			if f != null:
				f.store_string(JSON.stringify(c, " ", false) + "\n")
				f.close()
	_dirty_state = true


## An EVENT for whoever drives the window (docs/master-mode-tz.md 4): "pose" (a dot let go), "piece" (a piece of the
## location moved), "saved", "mode", "ready". The page gets it (window.tadamEvent); on a desktop it is a line of
## <state>/events.jsonl (made empty when the window opens).
func _emit(name: String, data: Dictionary = {}) -> void:
	var ev := {"event": name, "data": data, "frame": Engine.get_process_frames()}
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.tadamEvent && window.tadamEvent(%s)" % JSON.stringify(ev), true)
		return
	var dir: String = str(cfg.get("state_dir", ""))
	if dir == "":
		return
	var p := dir.path_join("events.jsonl")
	var f := FileAccess.open(p, FileAccess.READ_WRITE) if FileAccess.file_exists(p) else FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(JSON.stringify(ev))
	f.close()
	_dirty_state = true


# ----------------------------------------------------------------------------- checks of the window itself

## WORKSHOP_SEQ="still@5,tab:1@20,drag:hand_r:560:420@40,fix@80,select:1@100,where:<file>@110,shot:<file>@120,quit@130":
## steps it by itself (tests), quits after.
static var _frames := 0
static var _seq: Array = []
static var _track := ""                # track:<file>: every frame from now on, each hero's hands, a line of JSON


func _scripted() -> void:
	if not OS.has_environment("WORKSHOP_SEQ"):
		return
	_frames += 1
	if _frames == 1:
		for part in OS.get_environment("WORKSHOP_SEQ").split(","):
			_seq.append([int(part.get_slice("@", 1)), part.get_slice("@", 0)])
	if _track != "":
		var tf := FileAccess.open(_track, FileAccess.READ_WRITE) if FileAccess.file_exists(_track) else FileAccess.open(_track, FileAccess.WRITE)
		tf.seek_end()
		var line := {"f": _frames}
		for id: String in actors:
			var pp: Puppet = (actors[id] as Actor).puppet
			for h: String in ["hand_l", "hand_r"]:
				if pp.parts.has(h):
					var at: Vector2 = pp.parts[h].node.global_position
					line[id + "." + h] = [snappedf(at.x, 0.1), snappedf(at.y, 0.1)]
					line[id + "." + h + ".skin"] = pp.parts[h].skin
			var mot: Motion = (actors[id] as Actor).motion
			for chn: String in ["arm_l", "arm_r"]:
				var nw: Variant = mot.chans[chn].now.get("at", null)
				line[id + "." + chn] = [snappedf(nw.x, 0.01), snappedf(nw.y, 0.01)] if nw is Vector2 else str(nw)
		if items != null:
			for iid: String in items.items:
				var itm: Variant = items.items[iid]
				line[iid] = [snappedf(itm.pos.x, 0.1), snappedf(itm.pos.y, 0.1), snappedf(rad_to_deg(itm.rot), 0.1)]
		tf.store_line(JSON.stringify(line))
		tf.close()
	for e: Array in _seq:
		if e[0] != _frames:
			continue
		run(str(e[1]))


## Commands one after another; one that makes the stage again (a location, a pair, the row) leaves the rest to the
## new stage (they run once it is up).
func run_all(cmds: Array) -> void:
	for i in cmds.size():
		if _reloading:
			_queued = cmds.slice(i)
			return
		run(str(cmds[i]))
	_dirty_state = true


## ONE COMMAND of the workshop's language (docs/master-mode-tz.md 4): what a button does, said in words. The self
## test (WORKSHOP_SEQ), a request through cmd.json ("do": "run") and the web page (window.tadamCmds) all give these:
## "<name>:<arg>:<arg>…", e.g. "loc:barn_ring", "layer:arm_r:partner", "shot:<file>".
func run(line: String) -> void:
	var bits: PackedStringArray = line.split(":")
	match bits[0]:
		"tab":
			_show_mode(int(bits[1]))
		"play":
			_seek = {}
			_resume_at = -1
			_pick_action(bits[1])
		"row":                         # row:proof: as the «Один герой / Все герои / Пробные тела» buttons do
			row = bits[1]
			_reload()
		"log":                         # log: open the log; log:<n>: copy its n-th line (0 = all)
			if bits.size() > 1:
				_copy_log(int(bits[1]) - 1)
			else:
				_log_open = true
				_log_card.visible = true
				_fill_log()
		"fetch":                       # fetch:<hero>: its files again from the page's recipe, then the stage made anew
			_fetch_hero(bits[1] if bits.size() > 1 else "")
		"over":                        # over:0 / over:1: as the «Впереди» buttons do (who is in front in a pair)
			pair_front = int(bits[1])
			_pair_order()
		"pscroll":                     # pscroll:<px>: the «Из поз» page scrolled down so far
			_poses_scroll.scroll_vertical = int(bits[1])
		"layer":                       # layer:<whole|arm_r|arm_l|legs>:<value>: as the «Кто перед кем» buttons do
			_set_layer(bits[1], bits[2] if bits.size() > 2 else "")
		"depth":                       # depth:<k>:<share>: as the «План» slider does (a pair)
			pair_depth[int(bits[1])] = float(bits[2])
			_reload()
		"behind":                      # behind:r / behind:l / behind: : an arm behind the other hero
			for ch: String in ["arm_l", "arm_r"]:
				if bits.size() > 1 and ch.right(1) in bits[1]:
					_set_layer(ch, "partner")
				elif _layer_now(ch) == "partner":
					_set_layer(ch, "")
		"front":                       # front:r / front:l / front: : that arm over the other
			var fv: String = bits[1] if bits.size() > 1 else ""
			for ch: String in ["arm_l", "arm_r"]:
				if fv != "" and ch.right(1) == fv:
					_set_layer(ch, "over")
				elif _layer_now(ch) == "over":
					_set_layer(ch, "")
		"copy":                        # copy:<n> (0 = all): as the «Для ИИ» buttons do
			_copy_for_ai(int(bits[1]) - 1)
		"clip":                        # clip:<file>: what the clipboard holds now
			var cf := FileAccess.open(":".join(bits.slice(1)), FileAccess.WRITE)
			cf.store_string(DisplayServer.clipboard_get())
			cf.close()
		"pset":                        # pset:<legs|body|head|arm_l|arm_r>:<key>:<number | x,y>: one number of the pose
			if not (pose_now.get(bits[1], null) is Dictionary):
				pose_now[bits[1]] = {} if bits[1] != "head" else {"tilt": _head_tilt(pose_now)}
			var pv: String = bits[3] if bits.size() > 3 else "0"
			if "," in pv:
				pose_now[bits[1]][bits[2]] = [float(pv.get_slice(",", 0)), float(pv.get_slice(",", 1))]
			else:
				pose_now[bits[1]][bits[2]] = float(pv)
			_apply_pose()
		"arm":                         # arm:arm_r:<raise>:<elbow>[:front]: the arm set in angles, as the dots would
			if not (pose_now.get(bits[1], null) is Dictionary):
				pose_now[bits[1]] = {}
			pose_now[bits[1]].erase("at")
			pose_now[bits[1]]["raise"] = float(bits[2])
			pose_now[bits[1]]["elbow"] = float(bits[3])
			if bits.size() > 4 and bits[4] == "front":
				pose_now[bits[1]]["front"] = true
			else:
				pose_now[bits[1]].erase("front")
			_apply_pose()
		"vzoom":                       # vzoom:<0.4..2.6>: the master's look at the stage, further or closer (1 = as filmed)
			view_zoom = clampf(float(bits[1]) if bits.size() > 1 else 1.0, 0.4, 2.6)
			_zoom_settle = 90
			var zoom_on: bool = (tab == 2 and location != "") or _wide or hand_cam > 0.0 or not is_equal_approx(view_zoom, 1.0)
			if camera != null and camera.on != zoom_on:
				camera.on = zoom_on
				camera.screen = _picture() if zoom_on else world
				if not zoom_on:
					_cam_line = {"camera": "wide"}
			_dirty_state = true
		"mark":                        # mark:<arm_l|arm_r>[@hero] / mark: : that arm shown on the stage (the panel's row under the mouse)
			_mark_arm = ""
			_mark_hero = ""
			if bits.size() > 1 and bits[1] != "":
				var mw := _at_hero(":".join(bits.slice(1)))
				_mark_arm = str(mw[0])
				_mark_hero = str(mw[1][0]) if ":".join(bits.slice(1)).contains("@") and not (mw[1] as Array).is_empty() else ""
		"where":                       # where:<file>: where the main hero's dots are (stage px); where: (the web page) the
			var wa := _edited()        # dots' places in the window (window.tadamDots), for a test with a real mouse
			if bits.size() > 1 and bits[1] != "":
				var pts := _dot_points(wa)
				var out := {}
				for k: String in pts:
					out[k] = [(pts[k] as Vector2).x, (pts[k] as Vector2).y]
				var wf := FileAccess.open(":".join(bits.slice(1)), FileAccess.WRITE)
				wf.store_string(JSON.stringify(out))
				wf.close()
			elif wa != null and OS.has_feature("web"):
				var wo := {}
				var wt: Transform2D = get_canvas_transform()
				if camera != null and camera.on:
					wt = wt * camera.transform()
				var wp := _dot_points(wa)
				for wk: String in wp:
					var wv: Vector2 = wt * (wp[wk] as Vector2)
					wo[wk] = [snappedf(wv.x / SIZE.x, 0.0001), snappedf(wv.y / SIZE.y, 0.0001)]
				JavaScriptBridge.eval("window.tadamDots = %s" % JSON.stringify(wo), true)
		"dots":                        # dots:0 / dots:1: as the «Точки» button does
			_dots_on = bits[1] == "1"
		"look":                        # look:arm_r:edge: as the «Правая кисть» buttons do
			if _look_rows.has(bits[1]) and LOOKS.has(bits[2]):
				_pick_look(bits[1], bits[2])
		"lookgrid":                    # lookgrid:arm_r: as a click on that hand's picture does
			_look_grid(bits[1])
		"side":                        # side:left: as the «Рука» buttons do
			_pick_side(bits[1])
		"elbow":
			_pick_elbow(bits[1] if bits.size() > 1 else "")
		"seat":                        # seat:<piece> / seat: : as the «Сидит на» buttons do
			_pick_seat(bits[1] if bits.size() > 1 else "")
		"drag":
			_drag_to(_edited(), bits[1], Vector2(float(bits[2]), float(bits[3])))
		"hover":
			_hover = bits[1]
		"world":                       # world:<n>: switch to the n-th rubric of the list (0 = the first)
			_switch_world(cfg["worlds"][int(bits[1])])
		"press", "move", "release":    # press:x:y: a real mouse event, through the whole input pipeline
			var at := Vector2(float(bits[1]), float(bits[2]))
			var ev: InputEventMouse
			if bits[0] == "move":
				ev = InputEventMouseMotion.new()
				(ev as InputEventMouseMotion).button_mask = MOUSE_BUTTON_MASK_LEFT
			else:
				ev = InputEventMouseButton.new()
				(ev as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
				(ev as InputEventMouseButton).pressed = bits[0] == "press"
			ev.position = get_viewport().get_screen_transform().affine_inverse() * at if false else at
			ev.global_position = ev.position
			Input.parse_input_event(ev)
		"dot":                         # dot:<name>:<file>: where that dot is now
			var pts2 := _dot_points(_edited())
			var df := FileAccess.open(":".join(bits.slice(2)), FileAccess.WRITE)
			df.store_string(JSON.stringify([(pts2[bits[1]] as Vector2).x, (pts2[bits[1]] as Vector2).y]))
			df.close()
		"fix":
			_fix()
		"still":
			still = true
			_set_life()
		"rest":
			pose_now = rest_pose()
			_apply_pose()
		"lsel":                        # lsel:<piece>: choose a piece of the location (the camera goes to it); lsel: none
			_locedit.choose(bits[1] if bits.size() > 1 else "", true)
		"lsolo":                       # lsolo:<piece>: a piece of a group chosen ALONE (moved and sized without its mates)
			_locedit.choose(bits[1] if bits.size() > 1 else "", true, true)
		"lgroup":                      # lgroup:<piece>,<piece>,…: «Сгруппировать» — these become one layer of the place
			_locedit.group(Array(bits[1].split(",", false)) if bits.size() > 1 and bits[1] != "" else _locedit._sel())   # (none named: what is chosen)
		"lkeys":                       # lkeys:<id>/<bias>/<draw|->,…: «Слои» put in a new order (the page's keys)
			if bits.size() > 1:
				_locedit.keys(bits[1])
		"ladd":                        # ladd:<piece>: one more piece into what is chosen, or out of it (Shift)
			if bits.size() > 1:
				_locedit.also(bits[1])
		"lungroup":                    # lungroup[:<piece>]: «Разгруппировать» the group of that piece (none: of the chosen one)
			_locedit.ungroup(bits[1] if bits.size() > 1 else "")
		"ldup":                        # ldup: the chosen piece (its whole group) once more beside it
			_locedit.dup()
		"ldrop":                       # ldrop:<u>:<v>:<file>: a thing of the rubric put in, its foot at that spot of the
			if bits.size() > 3:             # picture (shares of it); <file> from the world's root: sets/barn/hay.png
				var dp: Vector2 = _picture()
				_locedit.add(":".join(bits.slice(3)), Vector2(float(bits[1]) * dp.x, float(bits[2]) * dp.y))
		"ldel":                        # ldel[:<piece>]: that piece (none: the chosen one) taken away
			_locedit.remove(bits[1] if bits.size() > 1 else "")
		"lmove":                       # lmove:<dx>:<dy>: the chosen piece (its group) moved (world px)
			var pn: Dictionary = _piece_nodes[loc_sel]
			_locedit._move_sel(loc_sel, (pn["rect"] as Rect2).position + Vector2(float(bits[1]), float(bits[2])))
			for mid: String in _locedit._sel():
				_locedit._remember(mid)
		"lscale":                      # lscale:<f>: the chosen piece bigger / smaller
			_locedit._scale(float(bits[1]))
		"lcam":                        # lcam:<x share>[:<zoom>]: the camera there at once
			loc_view["x"] = float(bits[1])
			if bits.size() > 2:
				loc_view["zoom"] = float(bits[2])
			_locedit._aim(0.0)
		"lsize":                       # lsize:<0.4..1.6>: «Размер места» (the stage is made again)
			_locedit._place_size(float(bits[1]))
		"ldepth":                      # ldepth:<by>: the chosen piece further (-) or nearer (+), as Q / E
			_locedit._depth(float(bits[1]))
		"lturn":                       # lturn:<share>: the camera round the place by so much (◀ ▶ 45° = ∓0.125), smoothly
			_locedit._turn(float(bits[1]))
		"lzoom":                       # lzoom:<1..2.6>: the camera's zoom (times the widest), where it looks
			loc_view["zoom"] = clampf(float(bits[1]), 1.0, 2.6)
			_locedit._aim(0.3)
		"lround":                      # lround: «Полный круг»
			_locedit._round = 12.0
		"lsave":                       # lsave: «Сохранить локацию»
			_locedit.save()
		"lreset":                      # lreset: what was not saved in this place is dropped (it stands as saved)
			_locedit.reset()
		"lpick":                       # lpick[:<words>]: open the locations' chooser (and type in its search)
			_open_locations()
			if bits.size() > 1:
				var fe: LineEdit = (_loc_box.get_child(0).get_child(1) as LineEdit)
				fe.text = bits[1]
				fe.text_changed.emit(bits[1])
		"loc":                         # loc:<id> (loc: = the bare floor): as the «Локация» buttons do
			location = bits[1] if bits.size() > 1 else ""
			_reload()
		"partner":                     # partner:<id>: the one on the right of the pair
			partner_id = ":".join(bits.slice(1))
			_reload()
		"pick":                        # pick:<proof id>: that proof body on the stage or off it (row proof, at most four)
			var pid := ":".join(bits.slice(1))
			if proof_pick.has(pid):
				if proof_pick.size() > 1:
					proof_pick.erase(pid)
			else:
				proof_pick.append(pid)
				if proof_pick.size() > PROOF_MAX:
					proof_pick.pop_front()
			_reload()
		"dx":                          # dx:<share>: how far apart the pair stands
			_set_pair_dx(float(bits[1]))
			_reload()
		"stand":                       # stand:<k>:<x>: as dragging the ⇆ under that hero's feet to x (stage px)
			_stand_to(int(bits[1]), float(bits[2]))
		"edit":                        # edit:0 / edit:1: whose pose the dots change, as «Правлю позу» does
			_pick_edit(int(bits[1]))
		"save":                        # save:<id>[:<title>]: as «Сохранить» does
			_save_id.text = bits[1]
			if bits.size() > 2:
				_save_title.text = ":".join(bits.slice(2))
			_save_action()
		"heroes":                      # heroes:<id>,<id>…: who is on the stage, as the ticked faces say (the owner,
			var ids: Array = Array(":".join(bits.slice(1)).split(",", false))   # 05.12): one; two = a pair, left first; more
			if not ids.is_empty():
				if row == "pair":
					_pair_store()
					if ids.size() == 2 and ids[0] == partner_id and ids[1] == hero_id:
						pair_pose.reverse()            # (the same two swapped: each keeps its pose)
				if ids.size() == 1:
					row = "one"
				elif ids.size() == 2:
					row = "pair"
					partner_id = ids[1]
				else:
					row = "all"
					some = [] if ids.size() >= (cfg.get("heroes", []) as Array).size() else ids
				hero_id = ids[0]
				_reload()
		"hero":                        # hero:<id>: as the hero buttons do (in a pair: the one on the left)
			var hid := ":".join(bits.slice(1))       # (a proof body's id has a colon: proof:tall)
			if row == "pair":
				_pair_store()
				if hid == partner_id:
					partner_id = hero_id
					pair_pose.reverse()
			hero_id = hid
			_reload()
		"card":                        # card:<n>:time:<s> | ease:<e> | hold:<0|1> | up | down | delete | select (n from 1)
			var ci := int(bits[1]) - 1
			if ci >= 0 and ci < poses.size() and bits.size() > 2:
				match bits[2]:
					"time":
						poses[ci]["time"] = snappedf(clampf(float(bits[3]), 0.05, 5.0), 0.05)
					"ease":
						poses[ci]["ease"] = bits[3]
					"hold":
						poses[ci]["hold"] = bits[3] == "1"
					"up":
						_move_pose(ci, -1)
					"down":
						_move_pose(ci, 1)
					"delete":
						_delete_pose(ci)
					"select":
						_select_pose(ci)
					"copy":                    # card:<n>:copy:<from>: step n takes the pose of step <from>; its own time and way stay
						var cf := int(bits[3]) - 1 if bits.size() > 3 else -1
						if cf >= 0 and cf < poses.size() and cf != ci:
							poses[ci]["pose"] = (poses[cf]["pose"] as Dictionary).duplicate(true)
							poses[ci].erase("partner")
							if poses[cf].get("partner", null) is Dictionary:
								poses[ci]["partner"] = (poses[cf]["partner"] as Dictionary).duplicate(true)
							_log("pose", "поза %d: как поза %d" % [ci + 1, cf + 1])
							_select_pose(ci)
					"dup":                     # card:<n>:dup: the same step once more, at the end
						poses.append((poses[ci] as Dictionary).duplicate(true))
						_log("pose", "поза %d: ещё раз в конце (поза %d)" % [ci + 1, poses.size()])
						_select_pose(poses.size() - 1)
					"replace":                 # as «Заменить позу N на то, как стоит герой сейчас» does
						if row == "pair":
							_pair_store()
							poses[ci]["pose"] = _in_angles(_pose_for(0), _pair_actor(0))
							poses[ci]["partner"] = _in_angles(_pose_for(1), _pair_actor(1))
						else:
							poses[ci]["pose"] = _in_angles(pose_now)
							poses[ci].erase("partner")
						_log("pose", "заменена поза %d: %s" % [ci + 1, _pose_words(poses[ci]["pose"])], poses[ci])
				_fill_poses()
				_save_poses()
		"clear":                       # clear: as «Очистить» does (the pose cards)
			poses.clear()
			pose_loops = []
			_sel = -1
			_fill_poses()
			_save_poses()
		"view":                        # view:<front|left|right|back>: as «Вид» does (every hero turns)
			for vid: String in actors:
				_command({"who": vid, "turn": bits[1]})
		"energy":                      # energy:<0.5..1.6>: as «Сила» does (the chosen action plays again)
			_energy = clampf(float(bits[1]), 0.5, 1.6)
			_replay()
		"tempo":                       # tempo:<0.5..1.6>: as «Темп» does
			_speed = clampf(float(bits[1]), 0.5, 3.0)
			_replay()
		"stack":                       # stack:1 / stack:0: as «Следующее — поверх этого» does
			_over_mode = bits.size() > 1 and bits[1] == "1"
		"halt":                        # halt: «Стоп»: everything let go, the heroes at rest, the clock running; the
			_frame = {}                # chosen action stays chosen (▶ plays it again)
			_pending = {}
			_due_lines.clear()
			_let_go()
			_clear_props()             # (the thing an action was given for its try - the mug of «положить» left on the
			                           #  floor - goes too: «Сбросить» left it lying, the owner, 14.12)
			_set_paused(false)
			_stopped = true
			_put_held()
			_dirty_state = true
		"item":                        # item:<right|left|both|wear>:<thing>[@hero] gives it (none: to every hero on
			var slot2: String = bits[1] if bits.size() > 1 else ""     # the stage); item:<slot>:[@hero] takes it away;
			var iw := _at_hero(":".join(bits.slice(2)))                # item:all[:@hero] takes everything away
			var key: String = iw[0]
			for h: String in iw[1]:
				if not held.has(h):
					held[h] = {}
				var hh: Dictionary = held[h]
				if slot2 == "all":
					hh.clear()
				elif slot2 in ["right", "left", "both", "wear"]:
					if key == "":
						hh.erase(slot2)
					else:
						if slot2 == "both":            # (two hands on one thing: none in either hand)
							hh.erase("right")
							hh.erase("left")
						elif slot2 in ["right", "left"]:
							hh.erase("both")
						hh[slot2] = key
			_put_held()
			if chosen != "" and actions().has(chosen) and not paused and _any_playing():
				_play(chosen)                  # (what plays now plays again with it; a stopped stage stays still)
			_dirty_state = true
		"stop":                        # stop:<action>: as its ✕ in «Играет» does (let go)
			for h: Actor in actors.values():
				for rr in h.motion.runs:
					if str(rr.id) == bits[1]:
						h.motion.release(rr)
		"pause":                       # pause:1 / pause:0: as «Пауза» does (a frame being edited: dropped, played on)
			if not _frame.is_empty() and not (bits.size() > 1 and bits[1] == "1"):
				_frame_replay(false)
			_set_paused(bits.size() > 1 and bits[1] == "1")
		"frame":                       # frame: «Править кадр» (on a pause); frame:fix «Зафиксировать»; frame:off «Отмена»
			var fw: String = bits[1] if bits.size() > 1 else ""
			if fw == "fix":
				_frame_fix()
			elif fw == "off":
				if not _frame.is_empty():
					_frame_replay(true)
			else:
				_frame_start()
		"rec":                         # rec:on / rec:off: the page's Space held / let go - a take of what the dots do
			if bits.size() > 1 and bits[1] == "on":
				_rec_start()
			elif bits.size() > 1 and bits[1] == "off":
				_rec_stop()
		"take":                        # take:play:<n> | take:del:<n> | take:send | take:clear - the strip of takes
			_take_cmd(bits[1] if bits.size() > 1 else "", int(bits[2]) if bits.size() > 2 else -1)
		"stepadd":                     # stepadd:<n>: «+ шаг» on the chosen action: a new step after step n (from 0), the pose as it stands there
			_step_add(int(bits[1]) if bits.size() > 1 else -1)
		"copyact":                     # copyact: «Копия»: the chosen action (with its edits) as a new one «<title> 2», chosen
			_action_copy()
		"inherit":                     # inherit:<n>[:<from>]: step n (from 0) of the chosen action takes the pose of step <from> (none: the one before it)
			_step_inherit(int(bits[1]) if bits.size() > 1 else 0, int(bits[2]) if bits.size() > 2 else -1)
		"repeat":                      # repeat:<from>:<to>:<times>: steps from..to (from 1) play <times> times over (0 | 1: once again). A new movement: its cards; else the chosen action
			if bits.size() > 3:
				var ra := int(bits[1]) - 1
				var rb := int(bits[2]) - 1
				var rk := int(bits[3])
				if tab == 1:
					if ra >= 0 and rb >= ra and rb < poses.size():
						pose_loops = repeats_set(pose_loops, ra, rb, rk, poses.size())
						_log("pose", "шаги %d–%d: %s" % [ra + 1, rb + 1, ("повторять %d раз" % rk) if rk > 1 else "один раз"])
						_fill_poses()
						_save_poses()
				else:
					_action_repeat(ra, rb, rk)
		"seek":                        # seek:<n>: the chosen action from its start to the end of its step n (from 0), held
			_seek_to(int(bits[1]))
		"draft":                       # draft:save: the edited actions saved (as «Сохранить» does); draft:undo[:<id>]
			if bits.size() > 1 and bits[1] == "save":
				var files := {}
				for did: String in drafts:
					files["actions/%s.json" % did] = drafts[did]
					_draft_saved[did] = _draft_n.get(did, 0)
					_draft_copy.erase(did)             # (a saved copy is a file now: «Отменить» no longer takes it away)
				_log("save", "сохранены правки действий: %s" % ", ".join(drafts.keys()))
				_emit("saved", {"kind": "draft", "files": files})
			elif bits.size() > 1 and bits[1] == "undo":
				_draft_undo(bits[2] if bits.size() > 2 else chosen)
		"step":                        # step: as «Кадр ▸» does
			_set_paused(true)
			_steps_wanted += 1
		"speed":                       # speed:<0.25|0.5|1>: as the clock's speed does
			speed = clampf(float(bits[1]), 0.05, 2.0)
		"breath":                      # breath:1 / breath:0: as «Дыхание» does
			still = not (bits.size() > 1 and bits[1] == "1")
			_set_life()
		"select":                      # select:<n>: the n-th pose onto the hero (1 = the first)
			_select_pose(int(bits[1]) - 1)
		"track":
			_track = ":".join(bits.slice(1))
		"poses":
			_play_poses()
		"runs":                        # runs: each hero's runs, printed (a check)
			for h: Actor in actors.values():
				print("RUNS %s %s" % [h.id, ",".join(h.motion.runs.map(func(r) -> String: return "%s%s[%d/%d %s len=%.2f]" % [r.id, "(done)" if r.done else "", r.i, r.phases.size(), str(r.src), r.length]))])
		"state":
			_write_state()
		"sizes":                       # sizes: the panel against the window, printed (a check of the layout)
			print("SIZES visible=%s panel=%s min=%s" % [get_viewport().get_visible_rect().size, _panel_bg.size, _panel_bg.get_combined_minimum_size()])
		"shot":                        # shot:<file>: the window as it is drawn once what came before has played (20 frames)
			_shots.append([":".join(bits.slice(1)), Engine.get_process_frames() + 20])
		"hand":                        # hand:<arm_r|arm_l>:<k=v;k=v…>[@hero] / hand:<arm>:off[@hero]: the 3D hand posed
			# so on that hero (none: every hero in view) (roll, pitch, turn: deg; index…thumb: three bends; together)
			var hw := _at_hero(":".join(bits.slice(2)))
			hand_arm = bits[1]
			if hw[0] == "" or hw[0] == "off":
				for h: String in hw[1]:
					if hand_custom.has(h):
						hand_custom[h].erase(bits[1])
			else:
				var pose := {"free": true}
				for kv: String in str(hw[0]).split(";"):
					var two := kv.split("=")
					if two.size() != 2:
						continue
					if two[0] in ["index", "middle", "ring", "pinky", "thumb"]:
						pose[two[0]] = Array(two[1].split("/")).map(func(x: String) -> float: return float(x))
					elif two[0] == "name":                 # (the look it came from, or "own": said on the page)
						pose["name"] = two[1]
					else:
						pose[two[0]] = float(two[1])
				for h: String in hw[1]:
					if not hand_custom.has(h):
						hand_custom[h] = {}
					hand_custom[h][bits[1]] = pose.duplicate(true)
			_hand_apply()
			_dirty_state = true
		"hlayer":                      # hlayer:<arm>:<over|under|auto>[@hero]: the hand over its sleeve or in it
			var lw := _at_hero(":".join(bits.slice(2)))
			for h: String in lw[1]:
				if not hand_layer.has(h):
					hand_layer[h] = {}
				if lw[0] in ["over", "under"]:
					hand_layer[h][bits[1]] = lw[0]
				else:
					hand_layer[h].erase(bits[1])
			_hand_apply()
			_dirty_state = true
		"hcam":                        # hcam:<zoom>[:<arm>[@hero]] (0 = off): the camera on that hand
			hand_cam = float(bits[1]) if bits.size() > 1 else 0.0
			if bits.size() > 2:
				var cw := _at_hero(bits[2])
				hand_arm = cw[0]
				hand_hero = str(cw[1][0]) if ":".join(bits.slice(2)).contains("@") and not (cw[1] as Array).is_empty() else ""
			# the camera switched on / off as it is (no new stage: a paused action stays where it is)
			var want_on: bool = (tab == 2 and location != "") or _wide or hand_cam > 0.0 or not is_equal_approx(view_zoom, 1.0)
			if camera != null and camera.on != want_on:
				camera.on = want_on
				camera.screen = _picture() if want_on else world
				if not want_on:
					_cam_line = {"camera": "wide"}
		"quit":                        # quit: once the shots asked for are taken
			_quit_after_shots = true
