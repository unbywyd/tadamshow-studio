extends RefCounted
## THE LOCATION EDITOR of the workshop (docs/environment-tz.md О3): the «Локация» mode.
##   the whole location as a strip on top of the panel, the camera's window drawn on it: pressed or dragged, the
##   camera goes there; «◀ / ▶» turn by 45°, «Полный круг» goes all the way round, the slider is the zoom;
##   the location's pieces as buttons: a press chooses one and brings the camera to it;
##   on the stage: drag a piece to move it, its corners size it, Q / E move it deeper / nearer
##   (behind or in front of the heroes);
##   «Сохранить локацию» writes the pieces' places, sizes and depths into the set's set.json (set.json.bak keeps
##   the one before); `state.json` says what is chosen (Claude reads it).
## The owner, 05.12 (the page's «Локации»): a thing of the WHOLE rubric (a piece of any of its places, a hand prop) is
## put in where it is dropped (`add`), the same one any number of times; a piece is taken away (`remove`); the chosen
## one has four corners to size it by; the empty stage dragged walks the camera along the place; a piece dragged down
## the floor comes nearer (its depth goes with it).
## The edits live in the workshop's static `loc_edits` until saved, so a reload of the scene keeps them.

const STRIP_W := 700.0

var ws                                  # the workshop (engine/workshop.gd: a stage)
var loc: Dictionary                     # the location as the kit gave it (cfg.locations[i]: id, title, dir, scene)
var _strip: TextureRect
var _marks: Control
var _list: HFlowContainer
var _info: Label
var _outline: Node2D
var _drag := ""                         # the piece being dragged
var _drag_off := Vector2.ZERO           # (the pointer's offset from the piece's corner, in its own layer's px)
var _drag_y0 := 0.0                     # (where its top was when taken: its depth goes down the floor with it)
var _size := {}                         # a corner of the chosen piece being dragged: {pid, anchor, corner, rect, scale, spos, hpos}
var _pan := false                       # the empty stage being dragged: the camera walks
var _pan_m0 := Vector2.ZERO
var _pan_x0 := 0.0
const HANDLE := 26.0                    # a corner takes the pointer this near (picture px)
const MIN_TALL := 20.0                  # a piece is never smaller than this (world px) ...
const MAX_TALL := 1.4                   # ... nor taller than this many heights of the place
var _round := 0.0                       # «Полный круг»: seconds left
var _strip_drag := false
var _can := {}                          # {the chosen piece: [can go further, can go nearer]} until something is moved
var _strip_base: Image                   # the location's base picture, small: the strip is drawn from it and the pieces


func _init(workshop, location: Dictionary) -> void:
	ws = workshop
	loc = location


# ----------------------------------------------------------------------------- the panel

func page() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	if loc.is_empty():
		col.add_child(ws._note("Выберите локацию в строке «Локация» выше: здесь будет она вся и её предметы.", 18))
		return col
	col.add_child(ws._help("Вся локация: нажмите или ведите по полосе — камера поедет туда. Предмет на сцене тяните мышью, за уголок — крупнее или мельче, Q / E — дальше или ближе (за героем или перед ним).", 16))
	var bg: String = str(loc.get("scene", {}).get("background", ""))
	if bg != "":
		_strip_base = ws._picture_small(ws._scene_file(bg), 2560)     # (from its tiles when it has them)
	# (the strip fills the panel's width, its height by the picture's shape; the window's marks on it, cut at its edges)
	var ratio: float = float(_strip_base.get_width()) / float(_strip_base.get_height()) if _strip_base != null else 6.0
	var tex: Texture2D = ImageTexture.create_from_image(_strip_base) if _strip_base != null else null
	var box := Control.new()
	box.clip_contents = true
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(0, STRIP_W / ratio)
	box.resized.connect(func() -> void:
		var want: float = roundf(box.size.x / ratio)
		if absf(box.custom_minimum_size.y - want) > 0.5:
			box.custom_minimum_size = Vector2(0, want))
	_strip = TextureRect.new()
	_strip.texture = tex
	_strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_strip.stretch_mode = TextureRect.STRETCH_SCALE
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(_strip)
	_draw_strip()
	_marks = Marks.new()
	_marks.ed = self
	_marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.gui_input.connect(_strip_input)
	box.add_child(_marks)
	col.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(ws._btn("◀ 45°", func() -> void: _turn(-1.0 / 8.0)))
	row.add_child(ws._btn("▶ 45°", func() -> void: _turn(1.0 / 8.0)))
	row.add_child(ws._btn("Полный круг", func() -> void: _round = 12.0))
	col.add_child(row)
	col.add_child(ws._line("Зум", ws._slider(1.0, 2.6, float(ws.loc_view["zoom"]), "×%.2f", func(v: float) -> void:
		ws.loc_view["zoom"] = v
		_aim(0.0))))
	# the size of the place against the heroes (set.json "scale"): the stage is made again with it
	var sz := HBoxContainer.new()
	sz.add_theme_constant_override("separation", 8)
	var now: float = float(ws.loc_scale.get(loc["id"], loc.get("scene", {}).get("scale", 1.0)))
	sz.add_child(ws._btn("Меньше", func() -> void: _place_size(now - 0.05)))
	sz.add_child(ws._btn("Больше", func() -> void: _place_size(now + 0.05)))
	var val := Label.new()
	val.text = "×%.2f" % now
	val.add_theme_font_size_override("font_size", 18)
	val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sz.add_child(val)
	col.add_child(ws._line("Размер места", sz))
	col.add_child(ws._note("Меньше — место меньше, герои в нём крупнее (стул, дверь, батарея — сравните с героем).", 15))
	col.add_child(ws._note("Предметы", 18))
	_list = HFlowContainer.new()
	_list.add_theme_constant_override("h_separation", 6)
	_list.add_theme_constant_override("v_separation", 6)
	col.add_child(_list)
	_fill_list()
	_info = ws._note("", 17)
	col.add_child(_info)
	var act := HBoxContainer.new()
	act.add_theme_constant_override("separation", 8)
	act.add_child(ws._btn("Дальше (Q)", func() -> void: _depth(-1.0)))
	act.add_child(ws._btn("Ближе (E)", func() -> void: _depth(1.0)))
	act.add_child(ws._btn("Мельче", func() -> void: _scale(1.0 / 1.06)))
	act.add_child(ws._btn("Крупнее", func() -> void: _scale(1.06)))
	col.add_child(act)
	col.add_child(ws._btn("Сохранить локацию", save, "Main"))
	_show_info()
	# the outline of the chosen piece, over the stage
	var top := CanvasLayer.new()
	top.layer = 110                         # (over the grade: the outline stays bright)
	ws.add_child(top)
	_outline = Outline.new()
	_outline.ed = self
	top.add_child(_outline)
	_aim(0.0)
	return col


func _fill_list() -> void:
	for c in _list.get_children():
		c.queue_free()
	for pid: String in ws._piece_nodes:
		if pid == "":
			continue
		var b: Button = ws._toggle(pid, pid == ws.loc_sel, func(_on: bool) -> void: choose(pid, true))
		_list.add_child(b)


func _show_info() -> void:
	if _info == null:
		return
	var pid: String = ws.loc_sel
	if pid == "" or not ws._piece_nodes.has(pid):
		_info.text = "Предмет не выбран: нажмите его на сцене или в списке."
		return
	var d: Dictionary = _def(pid)
	var r: Array = d.get("rect", [0, 0, 0, 0])
	_info.text = "«%s»: место %d%% по кругу, высота %.2f кадра, глубина %.3f%s" % [pid, roundi(100.0 * (float(r[0]) + float(r[2]) * 0.5)),
		float(r[3]), float(d.get("base", float(r[1]) + float(r[3]))), " · изменено, не сохранено" if _edits().has(pid) else ""]


# ----------------------------------------------------------------------------- the camera

## The camera to where the view says (over `time` seconds; 0 = at once).
func _aim(time: float) -> void:
	var v: Dictionary = ws.loc_view
	ws._cam_line = {"camera": "wide", "x": float(v["x"]), "y": float(v["y"]), "zoom": float(v["zoom"])}
	ws.camera.move(time)


func _turn(by: float) -> void:
	ws.loc_view["x"] = float(ws.loc_view["x"]) + by
	_aim(0.8)


func step(dt: float) -> void:
	if _round > 0.0:
		_round -= dt
		ws.loc_view["x"] = float(ws.loc_view["x"]) + dt / 12.0
		_aim(0.0)
	if ws.wrap:
		ws.loc_view["x"] = fposmod(float(ws.loc_view["x"]), 1.0)
	if _marks != null:
		_marks.queue_redraw()
	if _outline != null:
		_outline.queue_redraw()


func _strip_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_strip_drag = (e as InputEventMouseButton).pressed
	if (e is InputEventMouseButton and _strip_drag) or (e is InputEventMouseMotion and _strip_drag):
		var p: Vector2 = (e as InputEventMouse).position
		ws.loc_view["x"] = clampf(p.x / _marks.size.x, 0.0, 1.0)
		ws.loc_view["y"] = clampf(p.y / _marks.size.y, 0.2, 0.8)
		_round = 0.0
		_aim(0.0)


# ----------------------------------------------------------------------------- the pieces

## The strip: the base picture with the backdrops and every piece where it stands now (moved ones too).
func _draw_strip() -> void:
	if _strip == null or _strip_base == null or ws.no_panel:
		return
	var img: Image = _strip_base.duplicate()
	var S := Vector2(img.get_width(), img.get_height())
	var sc: Dictionary = loc.get("scene", {})
	var all: Array = []
	for b: Dictionary in sc.get("backdrops", []):
		all.append(b)
	for p: Dictionary in ws.pieces_now(str(loc["id"]), sc.get("pieces", [])):
		all.append(p)
	for p: Dictionary in all:
		var r: Array = p.get("rect", [])
		if r.size() < 4 or str(p.get("image", "")) == "":
			continue
		var got: Array = ws._set_picture(ws._scene_file(str(p["image"])))
		if got.is_empty():
			continue
		var w: int = maxi(1, roundi(float(r[2]) * S.x))
		var h: int = maxi(1, roundi(float(r[3]) * S.y))
		var pic: Image = (got[0] as Image).duplicate()
		pic.convert(Image.FORMAT_RGBA8)
		pic.resize(w, h, Image.INTERPOLATE_BILINEAR)
		var at := Vector2i(roundi(float(r[0]) * S.x), roundi(float(r[1]) * S.y))
		img.blend_rect(pic, Rect2i(0, 0, w, h), at)
		if at.x + w > img.get_width():                 # (a piece over the seam: its end shows at the start)
			img.blend_rect(pic, Rect2i(0, 0, w, h), at - Vector2i(img.get_width(), 0))
	_strip.texture = ImageTexture.create_from_image(img)


func _edits() -> Dictionary:
	var all: Dictionary = ws.loc_edits
	if not all.has(loc["id"]):
		all[loc["id"]] = {}
	return all[loc["id"]]


## A piece as set.json has it now, for the page (base, draw: the rule of layers needs them).
func def_of(pid: String) -> Dictionary:
	return _def(pid)


## A piece as set.json has it now (with the edits not yet saved).
func _def(pid: String) -> Dictionary:
	if _edits().has(pid):
		return _edits()[pid]
	for p: Dictionary in loc.get("scene", {}).get("pieces", []):
		if str(p.get("id", "")) == pid:
			return p
	return {}


## Its new place and size written as set.json says them (shares of the world), and the depth sorted again.
func _remember(pid: String, base_share: float = -1.0, bias: Variant = null) -> void:
	_can = {}
	var pn: Dictionary = ws._piece_nodes[pid]
	var r: Rect2 = pn["rect"]
	var d: Dictionary = _def(pid).duplicate(true)
	var W: Vector2 = ws.world
	d["rect"] = [snappedf(r.position.x / W.x, 0.00001), snappedf(r.position.y / W.y, 0.00001), snappedf(r.size.x / W.x, 0.00001), snappedf(r.size.y / W.y, 0.00001)]
	if base_share >= 0.0:
		d["base"] = snappedf(base_share, 0.0001)
	if bias != null:
		d["bias"] = bias
	_edits()[pid] = d
	ws._emit("piece", {"location": loc["id"], "piece": pid, "rect": d["rect"], "base": d.get("base", null)})
	var pc: Dictionary = pn["pc"]
	pc["x"] = r.get_center().x
	pc["group"] = str(d.get("group", ""))
	if pc.get("own_z", pc["z"]) != -INF:
		var base: float = W.y * float(d.get("base", float(d["rect"][1]) + float(d["rect"][3])))
		pc["own_z"] = ws.space.ground_of(Vector2(r.get_center().x, base)).y
		pc["z"] = pc["own_z"]                      # (of a group: the stage puts it at its group's depth, _group_pieces)
		pc["own_dz"] = ws.space.ground_of(Vector2(r.get_center().x, W.y * float(d["draw"]))).y if d.get("draw", null) != null else pc["own_z"]
		pc["dz"] = pc["own_dz"]
	_show_info()
	_draw_strip()


## `solo`: a piece of a group chosen ALONE (in the list of layers): it is moved and sized by itself, its mates stay.
func choose(pid: String, go: bool, solo := false) -> void:
	ws.loc_sel = pid
	ws.loc_more = []
	ws.loc_solo = solo and pid != "" and group_of(pid) != ""
	_can = {}
	if _list != null:
		for b in _list.get_children():
			(b as Button).set_pressed_no_signal((b as Button).text == pid)
	if go and ws._piece_nodes.has(pid):
		var r: Rect2 = ws._piece_nodes[pid]["rect"]
		ws.loc_view["x"] = r.get_center().x / ws.world.x
		_aim(0.6)
	_show_info()
	ws._dirty_state = true


## The piece under a point of the stage (its own drawing there, not its empty corners); the one drawn on top wins.
func _pick(m: Vector2) -> String:
	var best := ""
	var best_layer := -1000000
	for pid: String in ws._piece_nodes:
		if pid == "":
			continue
		var pn: Dictionary = ws._piece_nodes[pid]
		var layer: CanvasLayer = pn["layer"]
		var p: Vector2 = layer.transform.affine_inverse() * m
		var r: Rect2 = pn["rect"]
		if not r.has_point(p):
			continue
		var img: Image = pn["image"]
		var u: Vector2 = (p - r.position) / r.size * Vector2(img.get_size())
		var px := Vector2i(clampi(int(u.x), 0, img.get_width() - 1), clampi(int(u.y), 0, img.get_height() - 1))
		if img.get_pixelv(px).a < 0.25:
			continue
		if layer.layer > best_layer:
			best_layer = layer.layer
			best = pid
	return best


## The stage's mouse in this mode: press a piece to choose it and drag it; the wheel walks along the place.
func mouse(e: InputEvent, m: Vector2) -> bool:
	if e is InputEventMouseButton:
		var b := e as InputEventMouseButton
		ws._dirty_state = true                    # (a press, a release: the page hears what is held and where the piece stands now)
		if b.button_index == MOUSE_BUTTON_LEFT:
			if b.pressed:
				var hi := _handle_at(m)
				if hi >= 0:                              # a corner of the chosen piece (of its whole group): the size
					var ids: Array = _sel()
					var hr: Rect2 = _union(ids, ws.loc_sel)
					var cw: Array = [hr.position, Vector2(hr.end.x, hr.position.y), hr.end, Vector2(hr.position.x, hr.end.y)]
					var parts := {}
					var low := INF
					for id: String in ids:
						var hn: Dictionary = ws._piece_nodes[id]
						var hb: Vector2 = _beside(id, ws.loc_sel)      # (over the seam of a ring: sized where the chosen one stands)
						parts[id] = {"rect": Rect2((hn["rect"] as Rect2).position + hb, (hn["rect"] as Rect2).size), "scale": (hn["sprite"] as Sprite2D).scale, "spos": (hn["sprite"] as Sprite2D).position, "hpos": _rest(hn) + hb}
						low = minf(low, (hn["rect"] as Rect2).size.y)
					_size = {"pid": ws.loc_sel, "anchor": cw[(hi + 2) % 4], "corner": cw[hi], "rect": hr, "parts": parts, "low": low, "f": 1.0}
					return true
				var pid := _pick(m)
				if pid == "":                            # the empty stage: the camera walks with the pointer
					_pan = true
					_pan_m0 = m
					_pan_x0 = float(ws.loc_view["x"])
					_round = 0.0
					return true
				if b.shift_pressed:                      # Shift: one more into what is chosen (or out of it)
					also(pid)
					return true
				if not (many() and _sel().has(pid)):      # (one of several chosen: they stay chosen and go together)
					choose(pid, false, ws.loc_solo and pid == ws.loc_sel)   # (one taken alone in the list stays alone)
				var pn: Dictionary = ws._piece_nodes[pid]
				_drag = pid
				_drag_off = ((pn["layer"] as CanvasLayer).transform.affine_inverse() * m) - (pn["rect"] as Rect2).position
				_drag_y0 = (pn["rect"] as Rect2).position.y
				return true
			if not _size.is_empty():
				var done: Array = []
				for sid: String in (_size["parts"] as Dictionary):
					if ws._piece_nodes.has(sid):
						done.append(sid)
				if not done.is_empty():
					# (the depth goes with the foot: sized from a top corner it stands where it stood)
					var grown: float = (_union(done).end.y - (_size["rect"] as Rect2).end.y) / ws.world.y
					for sid: String in done:
						var d0: Dictionary = _def(sid)
						var r0: Array = d0.get("rect", [0, 0, 0, 0])
						_remember(sid, clampf(float(d0.get("base", float(r0[1]) + float(r0[3]))) + grown, 0.3, 1.2))
				_size = {}
				return true
			if _pan:
				_pan = false
				if m.distance_to(_pan_m0) < 5.0:         # (a press on nothing: nothing is chosen)
					choose("", false)
				return true
			if _drag != "":
				_drop(_drag)
				_drag = ""
				return true
		elif b.pressed and b.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			# The wheel is a step along the place, over a piece too. (It sized the chosen piece under the pointer: the
			# owner, 09.12, walking the place by the wheel, came over the chosen one — it grew with no end, a long spin
			# made it tens of pictures tall and the page stood still. A piece is sized by its corners, + and −.)
			_round = 0.0
			ws.loc_view["x"] = float(ws.loc_view["x"]) + (-1.0 if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0) * 90.0 / (ws.camera.zoom * ws.world.x)
			_aim(0.15)
			return true
	elif e is InputEventMouseMotion:
		if not _size.is_empty() and ws._piece_nodes.has(_size["pid"]):
			var sn: Dictionary = ws._piece_nodes[_size["pid"]]
			var sp: Vector2 = (sn["layer"] as CanvasLayer).transform.affine_inverse() * m
			var way: Vector2 = (_size["corner"] as Vector2) - (_size["anchor"] as Vector2)
			var r0s: Rect2 = _size["rect"]
			var f: float = (sp - (_size["anchor"] as Vector2)).dot(way) / maxf(way.length_squared(), 1.0)
			_size_to(clampf(f, MIN_TALL / maxf(float(_size["low"]), 1.0), MAX_TALL * ws.world.y / maxf(r0s.size.y, 1.0)))
			return true
		if _pan:
			ws.loc_view["x"] = _pan_x0 - (m.x - _pan_m0.x) / (ws.camera.zoom * ws.world.x)
			_aim(0.0)
			return true
		if _drag != "":
			var pn: Dictionary = ws._piece_nodes[_drag]
			var p: Vector2 = (pn["layer"] as CanvasLayer).transform.affine_inverse() * m
			_move_sel(_drag, p - _drag_off)
			return true
	return false


## Something of the stage is held by the pointer (it is followed off the picture too).
func busy() -> bool:
	return _drag != "" or not _size.is_empty() or _pan


## A piece let go where it was dragged: down the floor it comes nearer, up it goes further (its depth goes with it).
func _drop(pid: String) -> void:
	if not ws._piece_nodes.has(pid):
		return
	var pn: Dictionary = ws._piece_nodes[pid]
	var r: Rect2 = pn["rect"]
	if ws.wrap:                                    # (a ring: its place counted round once)
		var cx: float = fposmod(r.get_center().x, ws.world.x)
		if absf(cx - r.get_center().x) > 0.5:
			_move_sel(pid, Vector2(cx - r.size.x * 0.5, r.position.y))
			r = pn["rect"]
	var dy: float = (r.position.y - _drag_y0) / ws.world.y
	for id: String in _with(pid):
		var d: Dictionary = _def(id)
		var dr: Array = d.get("rect", [0, 0, 0, 0])
		if absf(dy) < 0.0005 or bool(d.get("front", false)):
			_remember(id)
		else:
			_remember(id, clampf(float(d.get("base", float(dr[1]) + float(dr[3]))) + dy, 0.3, 1.2))


## The corners of a piece on the picture (px), from its top left round by the clock.
func _corners(pid: String) -> PackedVector2Array:
	var pn: Dictionary = ws._piece_nodes[pid]
	var t: Transform2D = (pn["layer"] as CanvasLayer).transform
	if many() and _sel().has(pid):                 # (several things, each at its own depth: the box round them as seen)
		var box := Rect2()
		var first := true
		for id: String in _sel():
			var mt: Transform2D = (ws._piece_nodes[id]["layer"] as CanvasLayer).transform
			var mr: Rect2 = ws._piece_nodes[id]["rect"]
			var a := Rect2(mt * mr.position, Vector2.ZERO).expand(mt * mr.end)
			box = a if first else box.merge(a)
			first = false
		return PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)])
	var r: Rect2 = _union(_with(pid), pid)         # (with its group: they stand at one depth, one layer's frame)
	return PackedVector2Array([t * r.position, t * Vector2(r.end.x, r.position.y), t * r.end, t * Vector2(r.position.x, r.end.y)])


## The corner of the chosen piece under the pointer (-1: none).
func _handle_at(m: Vector2) -> int:
	var pid: String = ws.loc_sel
	if pid == "" or not ws._piece_nodes.has(pid) or many():      # (several things: sized by + and −)
		return -1
	var cs := _corners(pid)
	var best := -1
	var near := HANDLE
	for i in 4:
		if cs[i].distance_to(m) <= near:
			near = cs[i].distance_to(m)
			best = i
	return best


## The piece whose corner is held, `f` times the size it had when taken: the opposite corner stays.
func _size_to(f: float) -> void:
	var anchor: Vector2 = _size["anchor"]
	for id: String in (_size["parts"] as Dictionary):
		if not ws._piece_nodes.has(id):
			continue
		var pn: Dictionary = ws._piece_nodes[id]
		var part: Dictionary = _size["parts"][id]
		var r0: Rect2 = part["rect"]
		var nr := Rect2(anchor + (r0.position - anchor) * f, r0.size * f)
		var s: Sprite2D = pn["sprite"]
		s.scale = (part["scale"] as Vector2) * f
		s.position = (part["spos"] as Vector2) * f
		_set_rest(pn, nr.position + ((part["hpos"] as Vector2) - r0.position) * f)
		if ws.life != null:
			ws.life.piece_sized(pn, f / float(_size["f"]))
		pn["rect"] = nr
		(pn["pc"] as Dictionary)["x"] = nr.get_center().x
	_size["f"] = f
	ws._dirty_state = true


## The chosen piece on the picture, in shares of it ([] none): the page's buttons stand by it.
func box_of(pid: String, pic: Vector2) -> Array:
	if pid == "" or not ws._piece_nodes.has(pid):
		return []
	var cs := _corners(pid)
	var lo := cs[0]
	var hi := cs[0]
	for c: Vector2 in cs:
		lo = lo.min(c)
		hi = hi.max(c)
	return [snappedf(lo.x / pic.x, 0.0001), snappedf(lo.y / pic.y, 0.0001), snappedf((hi.x - lo.x) / pic.x, 0.0001), snappedf((hi.y - lo.y) / pic.y, 0.0001)]


## A piece's picture as a file from the world's root ("sets/barn/hay.png", "media/props/key.png").
func file_of(pid: String) -> String:
	var img: String = str(_def(pid).get("image", ""))
	if img == "":
		return ""
	if img.begins_with(_root() + "/"):             # (the workshop holds a place's pictures by their whole paths)
		return img.trim_prefix(_root() + "/")
	var parts: Array = Array(str(loc.get("dir", "")).split("/"))
	for seg: String in img.split("/"):
		if seg == "..":
			parts.pop_back()
		elif seg != "." and seg != "":
			parts.append(seg)
	return "/".join(parts).trim_prefix(_root() + "/")


func _root() -> String:
	return str(loc.get("dir", "")).get_base_dir().get_base_dir()


# ----------------------------------------------------------------------------- putting in, taking away

## A name for one more piece of that picture: its file's name, numbered when taken ("hay", "hay_2").
func _new_id(stem: String) -> String:
	var taken := {}
	for p: Dictionary in loc.get("scene", {}).get("pieces", []):
		taken[str(p.get("id", ""))] = true
	for pid: String in ws._piece_nodes:
		taken[pid] = true
	for pid: String in _edits():
		taken[pid] = true
	stem = stem.to_lower()
	if not taken.has(stem):
		return stem
	var n := 2
	while taken.has("%s_%d" % [stem, n]):
		n += 1
	return "%s_%d" % [stem, n]


## A THING OF THE RUBRIC put into this place: `file` is its picture from the world's root (a piece of any of the
## rubric's places, a hand prop), `m` where it was dropped on the picture (px): its foot stands there. It is as tall
## as it is at home (a piece: its height in its own place against the heroes; a hand prop: a small thing), and is the
## chosen one. The same picture any number of times: each is its own piece.
func add(file: String, m: Vector2) -> String:
	if loc.is_empty() or file == "" or ".." in file:
		return ""
	var image: String = _root().path_join(file)
	var got: Array = ws._set_picture(image)
	if got.is_empty():
		ws._say("Нет такой картинки: %s" % file)
		return ""
	var isz := Vector2((got[0] as Image).get_size())
	var tall: float = 0.125 * ws.SIZE.y            # (a hand prop: a small thing; sized after)
	var like := {}
	if file.begins_with("sets/"):
		for l: Variant in ws.cfg.get("locations", []):
			if not (l is Dictionary) or str((l as Dictionary).get("dir", "")).get_file() != file.get_slice("/", 1):
				continue
			var lsc: Dictionary = (l as Dictionary).get("scene", {})
			for p: Dictionary in ws.pieces_now(str(l["id"]), lsc.get("pieces", [])):
				if str(p.get("image", "")).get_file() == file.get_file() and (p.get("rect", []) as Array).size() == 4:
					var there: float = ws.SIZE.y * (clampf(float(lsc.get("scale", 1.0)), 0.3, 4.0) if str(lsc.get("world", "")) == "picture" else 1.0)
					tall = float(p["rect"][3]) * there
					like = p
					break
	var W: Vector2 = ws.world
	var size := Vector2(tall * isz.x / maxf(isz.y, 1.0), tall)
	var c: Vector2 = ws.camera.center
	var pid := _new_id(file.get_file().get_basename())
	var d := {"id": pid, "image": image,
		"rect": [snappedf((c.x - size.x * 0.5) / W.x, 0.00001), snappedf((c.y - size.y * 0.5) / W.y, 0.00001), snappedf(size.x / W.x, 0.00001), snappedf(size.y / W.y, 0.00001)],
		"base": snappedf((c.y + size.y * 0.5) / W.y, 0.0001)}
	if like.has("bias"):
		d["bias"] = like["bias"]
	_edits()[pid] = d
	if not ws.loc_extra.has(loc["id"]):
		ws.loc_extra[loc["id"]] = []
	(ws.loc_extra[loc["id"]] as Array).append(pid)
	ws._add_piece(d)
	if not ws._piece_nodes.has(pid):
		_edits().erase(pid)
		(ws.loc_extra[loc["id"]] as Array).erase(pid)
		return ""
	ws._place_layers()
	for i in 3:                                    # (its layer is where its depth says: the foot comes under the pointer)
		var pn: Dictionary = ws._piece_nodes[pid]
		var p: Vector2 = (pn["layer"] as CanvasLayer).transform.affine_inverse() * m
		var r: Rect2 = pn["rect"]
		var x: float = fposmod(p.x, W.x) if ws.wrap else p.x
		_move_to(pid, Vector2(x - r.size.x * 0.5, p.y - r.size.y))
		_remember(pid, clampf(p.y / W.y, 0.3, 1.2))
		ws._place_layers()
	choose(pid, false)
	if _list != null:
		_fill_list()
	ws._log("location", "в «%s» поставлен предмет «%s» (%s)" % [str(loc.get("title", loc["id"])), pid, file])
	return pid


## A piece taken away (none named: the chosen one). One put in here and not saved is simply gone; one of the set's own
## is gone from the set when the location is saved.
func remove(pid: String = "") -> void:
	for id: String in ([pid] if pid != "" else _sel()):
		_remove_one(id)
	_lone_groups()


func _remove_one(pid: String) -> void:
	if pid == "" or not ws._piece_nodes.has(pid):
		return
	var pn: Dictionary = ws._piece_nodes[pid]
	(pn["layer"] as CanvasLayer).visible = false      # (kept, unseen: what swings or spins it still has it)
	if ws.life != null:
		ws.life.piece_gone(pn)
	ws._piece_nodes.erase(pid)
	_can = {}
	_edits().erase(pid)
	var extra: Array = ws.loc_extra.get(loc["id"], [])
	if extra.has(pid):
		extra.erase(pid)
	else:
		if not ws.loc_gone.has(loc["id"]):
			ws.loc_gone[loc["id"]] = []
		(ws.loc_gone[loc["id"]] as Array).append(pid)
	if _drag == pid:
		_drag = ""
	ws.loc_more.erase(pid)
	if ws.loc_sel == pid:
		ws.loc_sel = ""
		ws.loc_solo = false
	if _list != null:
		_fill_list()
	_show_info()
	_draw_strip()
	ws._log("location", "из «%s» убран предмет «%s»" % [str(loc.get("title", loc["id"])), pid])
	ws._dirty_state = true


func key(code: int) -> bool:
	if code == KEY_Q:
		_depth(-0.01)
		return true
	if code == KEY_E:
		_depth(0.01)
		return true
	return false


# ----------------------------------------------------------------------------- groups

## The group a piece is of ("" none): set.json "group", the same word on each of its pieces.
func group_of(pid: String) -> String:
	return str(_def(pid).get("group", ""))


## A piece with its mates: every piece of its group that stands here, or itself alone.
func mates(pid: String) -> Array:
	var gid := group_of(pid)
	if gid == "":
		return [pid]
	var out: Array = []
	for id: String in ws._piece_nodes:
		if id != "" and group_of(id) == gid:
			out.append(id)
	if not out.has(pid):
		out.append(pid)
	return out


## What the hand works on: the chosen piece with its group, or alone when it was taken alone ([] nothing chosen).
func _sel() -> Array:
	var pid: String = ws.loc_sel
	if pid == "" or not ws._piece_nodes.has(pid):
		return []
	var out: Array = _own(pid)
	for more: String in ws.loc_more:               # (Shift: more pieces, each with its group)
		for id: String in mates(more):
			if ws._piece_nodes.has(id) and not out.has(id):
				out.append(id)
	return out


## Several things are chosen (Shift), not one piece or one group.
func many() -> bool:
	if ws.loc_more.is_empty() or ws.loc_sel == "" or not ws._piece_nodes.has(ws.loc_sel):
		return false
	return _sel().size() > _own(ws.loc_sel).size()


## Shift on a piece: it joins what is chosen (with its group), or leaves it.
func also(pid: String) -> void:
	if pid == "" or not ws._piece_nodes.has(pid):
		return
	if ws.loc_sel == "" or not ws._piece_nodes.has(ws.loc_sel):
		choose(pid, false)
		return
	var chosen: Array = _sel()
	if chosen.has(pid):
		var out: Array = _own(pid) if pid == ws.loc_sel else mates(pid)
		var rest: Array = chosen.filter(func(id: String) -> bool: return not out.has(id))
		if rest.is_empty():
			choose("", false)
			return
		ws.loc_solo = false
		ws.loc_sel = rest[0]
		ws.loc_more = rest.slice(1)
	else:
		ws.loc_solo = false
		ws.loc_more.append(pid)
	var own: Array = _own(ws.loc_sel)             # (what came with the chosen one's group is not «more»)
	ws.loc_more = ws.loc_more.filter(func(id: String) -> bool: return not own.has(id))
	_can = {}
	_show_info()
	ws._dirty_state = true


## A piece with what goes with it NOW: its group, unless it is the chosen one taken alone.
func _with(pid: String) -> Array:
	if many() and _sel().has(pid):                 # (one of several chosen: all of them)
		return _sel()
	return _own(pid)


## A piece with its own group (or alone, when it is the chosen one taken alone).
func _own(pid: String) -> Array:
	if pid == ws.loc_sel and ws.loc_solo:
		return [pid]
	var out: Array = []
	for id: String in mates(pid):
		if ws._piece_nodes.has(id):
			out.append(id)
	return out


## In a ring a piece stands at x and, the same piece, a ring further either way: the step along the ring that puts
## `id` BESIDE `by`. A bush and a stump either side of the seam are neighbours, not a whole ring apart (the owner,
## 10.12, grouped such two: «выделение понеслось через всю карту» — their frame went round the place, + and − drove
## them apart, the copy stood a ring away).
func _beside(id: String, by: String) -> Vector2:
	if not ws.wrap or id == by or not ws._piece_nodes.has(id) or not ws._piece_nodes.has(by):
		return Vector2.ZERO
	var a: float = (ws._piece_nodes[id]["rect"] as Rect2).get_center().x
	var b: float = (ws._piece_nodes[by]["rect"] as Rect2).get_center().x
	return Vector2(-roundf((a - b) / ws.world.x) * ws.world.x, 0.0)


## The one of these pieces the others are counted beside: the chosen one when it is among them, else the first.
func _lead(ids: Array) -> String:
	if ids.has(ws.loc_sel):
		return ws.loc_sel
	for id: String in ids:
		if ws._piece_nodes.has(id):
			return id
	return ""


## The box round several pieces (world px), where `by` stands (in a ring: each of them beside it; "": their lead).
func _union(ids: Array, by: String = "") -> Rect2:
	if by == "" or not ws._piece_nodes.has(by):
		by = _lead(ids)
	var r := Rect2()
	var first := true
	for id: String in ids:
		if not ws._piece_nodes.has(id):
			continue
		var pr: Rect2 = ws._piece_nodes[id]["rect"]
		pr.position += _beside(id, by)
		r = pr if first else r.merge(pr)
		first = false
	return r


## A piece to a new corner and its mates by the same step.
func _move_sel(pid: String, corner: Vector2) -> void:
	var d: Vector2 = corner - (ws._piece_nodes[pid]["rect"] as Rect2).position
	for id: String in _with(pid):
		_move_to(id, (ws._piece_nodes[id]["rect"] as Rect2).position + d)


## The pieces of the place as they are drawn now, the nearest first: [{id, group, layer}] (the page's list of layers).
func layers() -> Array:
	var out: Array = []
	for id: String in ws._piece_nodes:
		if id == "":
			continue
		out.append({"id": id, "group": group_of(id), "layer": (ws._piece_nodes[id]["layer"] as CanvasLayer).layer})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["layer"]) > int(b["layer"]))
	return out


## «Слои» by hand (the page's list dragged, the owner 11.12: «как в фотошопе переставлять их позицию»): the keys the
## page worked out for the new order (contracts layers.ts, one rule with the studio and the film): every piece's
## "bias" and "draw" (the depth it is drawn at in the order only; "-": its own). spec: id/bias/draw,id/bias/draw,…
func keys(spec: String) -> void:
	var W: Vector2 = ws.world
	var n := 0
	for one: String in spec.split(",", false):
		var f: PackedStringArray = one.split("/")
		if f.size() < 3 or not ws._piece_nodes.has(f[0]):
			continue
		var pid: String = f[0]
		var d: Dictionary = _def(pid).duplicate(true)
		var bias := snappedf(float(f[1]), 0.0001)
		var draw: Variant = null if f[2] == "-" else snappedf(float(f[2]), 0.0001)
		if float(d.get("bias", 0.25)) == bias and d.get("draw", null) == draw:
			continue
		d["bias"] = bias
		d["draw"] = draw                             # (null: saving takes "draw" out of set.json)
		_edits()[pid] = d
		var pn: Dictionary = ws._piece_nodes[pid]
		var pc: Dictionary = pn["pc"]
		pc["bias"] = bias
		if pc.get("own_z", pc["z"]) != -INF:
			var r: Rect2 = pn["rect"]
			pc["own_dz"] = ws.space.ground_of(Vector2(r.get_center().x, W.y * float(draw))).y if draw != null else pc.get("own_z", pc["z"])
			pc["dz"] = pc["own_dz"]
		n += 1
	if n == 0:
		return
	_can = {}
	ws._place_layers()
	_show_info()
	ws._log("location", "в «%s» новый порядок слоёв" % str(loc.get("title", loc["id"])))


## «Сгруппировать»: these pieces become ONE layer of the place. They all take the depth of the one standing nearest
## (the desk under the lamp) and keep, among themselves, the order they are drawn in now. A piece of another group
## leaves it for this one. The group is named after the biggest of them (the desk, not the lamp on it).
func group(ids: Array) -> void:
	var order: Array = []                          # [layer, id]: as drawn now, the furthest first
	for id: Variant in ids:
		var sid := str(id)
		if sid == "" or not ws._piece_nodes.has(sid) or (ws._piece_nodes[sid]["pc"] as Dictionary)["z"] == -INF:
			continue
		if order.any(func(o: Array) -> bool: return o[1] == sid):
			continue
		order.append([(ws._piece_nodes[sid]["layer"] as CanvasLayer).layer, sid])
	if order.size() < 2:
		ws._say("Группа — это два предмета и больше: отметьте их в списке слоёв.")
		return
	order.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	var foot := ""                                 # (the biggest of them: the group goes by its name)
	var foot_area := -INF
	var foot_base := -INF                          # (where the nearest of them stands)
	for o: Array in order:
		var d: Dictionary = _def(o[1])
		var r: Array = d.get("rect", [0, 0, 0, 0])
		var base: float = float(d.get("base", float(r[1]) + float(r[3])))
		foot_base = maxf(foot_base, base)
		var area: float = (ws._piece_nodes[o[1]]["rect"] as Rect2).get_area()
		if area > foot_area:
			foot_area = area
			foot = o[1]
	var gid := _new_group("g_" + foot, order.map(func(o: Array) -> String: return o[1]))
	var first: float = float((ws._piece_nodes[foot]["pc"] as Dictionary).get("bias", 0.25))
	for i in order.size():
		var sid: String = order[i][1]
		var d2: Dictionary = _def(sid).duplicate(true)
		d2["group"] = gid
		_edits()[sid] = d2
		var b: float = snappedf(maxf(first - 0.01 * i, 0.02), 0.001)
		(ws._piece_nodes[sid]["pc"] as Dictionary)["bias"] = b
		_remember(sid, foot_base, b)
	ws._grouped = true
	_lone_groups()
	ws._place_layers()
	choose(foot, false)
	ws._log("location", "в «%s» сгруппированы предметы: %s" % [str(loc.get("title", loc["id"])), ", ".join(order.map(func(o: Array) -> String: return o[1]))])


## «Разгруппировать»: the pieces of that piece's group are each their own again (they stand as they stood).
func ungroup(pid: String = "") -> void:
	if pid == "":
		pid = ws.loc_sel
	if pid == "" or group_of(pid) == "":
		return
	for id: String in mates(pid):
		_leave(id)
	ws.loc_solo = false
	ws._place_layers()
	_can = {}
	ws._dirty_state = true
	ws._log("location", "в «%s» группа предмета «%s» разобрана" % [str(loc.get("title", loc["id"])), pid])


func _leave(pid: String) -> void:
	var d: Dictionary = _def(pid).duplicate(true)
	d["group"] = ""                                # ("" and not gone: saving takes the word out of set.json)
	_edits()[pid] = d
	if ws._piece_nodes.has(pid):
		(ws._piece_nodes[pid]["pc"] as Dictionary)["group"] = ""


## A group left with one piece is no group.
func _lone_groups() -> void:
	var n := {}
	for id: String in ws._piece_nodes:
		var gid := group_of(id) if id != "" else ""
		if gid != "":
			n[gid] = (n.get(gid, []) as Array) + [id]
	for gid: String in n:
		if (n[gid] as Array).size() < 2:
			_leave(n[gid][0])


## A word for a new group, not one of a group that stands here made of other pieces.
func _new_group(stem: String, of: Array) -> String:
	var taken := {}
	for id: String in ws._piece_nodes:
		if id != "" and not of.has(id) and group_of(id) != "":
			taken[group_of(id)] = true
	if not taken.has(stem):
		return stem
	var k := 2
	while taken.has("%s_%d" % [stem, k]):
		k += 1
	return "%s_%d" % [stem, k]


## «Ещё один такой же»: the chosen piece (its whole group) once more beside it, the same size; the copy is the chosen
## one. A group's copy is a group of its own.
func dup() -> void:
	var ids: Array = _sel()
	if ids.is_empty() or loc.is_empty():
		return
	var W: Vector2 = ws.world
	var u: Rect2 = _union(ids)
	var by: float = snappedf((u.size.x * 1.1 + 0.01 * W.x) / W.x, 0.00001)
	var lead := _lead(ids)                         # (a ring: the copies stand together, beside the lead's copy,
	if ws.wrap and u.get_center().x / W.x + by >= 1.0:      # and are counted round the ring once)
		by -= 1.0
	var made: Array = []
	var new_ids := {}
	# (in the order they are drawn: among themselves the copies stand as the originals do)
	var sorted: Array = ids.duplicate()
	sorted.sort_custom(func(a: String, b: String) -> bool: return (ws._piece_nodes[a]["layer"] as CanvasLayer).layer < (ws._piece_nodes[b]["layer"] as CanvasLayer).layer)
	for id: String in sorted:
		var file: String = file_of(id)
		if file == "":
			continue
		var d: Dictionary = _def(id).duplicate(true)
		var r: Array = d.get("rect", [0, 0, 0, 0])
		var nid := _new_id(file.get_file().get_basename())
		d["id"] = nid
		d["image"] = _root().path_join(file)
		d["rect"] = [snappedf(float(r[0]) + _beside(id, lead).x / W.x + by, 0.00001), r[1], r[2], r[3]]
		if not d.has("base"):
			d["base"] = snappedf(float(r[1]) + float(r[3]), 0.0001)
		d.erase("under")                           # (the clean background under the original is the original's)
		d["group"] = ""
		_edits()[nid] = d
		if not ws.loc_extra.has(loc["id"]):
			ws.loc_extra[loc["id"]] = []
		(ws.loc_extra[loc["id"]] as Array).append(nid)
		ws._add_piece(d)
		if not ws._piece_nodes.has(nid):
			_edits().erase(nid)
			(ws.loc_extra[loc["id"]] as Array).erase(nid)
			continue
		made.append(nid)
		new_ids[id] = nid
	if made.is_empty():
		return
	var of := {}                                   # (the copies of one group are a group of their own)
	if not ws.loc_solo:
		for id: String in new_ids:
			var was := group_of(id)
			if was != "":
				if not of.has(was):
					of[was] = []
				(of[was] as Array).append(new_ids[id])
	for was: String in of:
		var copies: Array = of[was]
		if copies.size() < 2:
			continue
		var gid := _new_group("g_" + str(new_ids.get(was.trim_prefix("g_"), new_ids.get(ws.loc_sel, copies[0]))), copies)
		for nid: String in copies:
			(_edits()[nid] as Dictionary)["group"] = gid
			(ws._piece_nodes[nid]["pc"] as Dictionary)["group"] = gid
		ws._grouped = true
	ws._place_layers()
	var head := str(new_ids.get(ws.loc_sel, made[0]))
	var was_many := many()
	choose(head, true)
	if was_many:                                   # (several things copied: the copies are chosen the same way)
		var own: Array = _own(head)
		ws.loc_more = made.filter(func(id: String) -> bool: return not own.has(id))
	if _list != null:
		_fill_list()
	_draw_strip()
	ws._log("location", "в «%s» поставлена копия: %s" % [str(loc.get("title", loc["id"])), ", ".join(made)])


## Where a piece's holder RESTS: a cloud that bobs or drifts is put about that place every step (engine/life.gd), so
## it is moved by moving its rest; a still piece rests where its holder is.
func _rest(pn: Dictionary) -> Vector2:
	if ws.life != null:
		var h: Variant = ws.life.home_of(pn)
		if h != null:
			return h
	return (pn["holder"] as Node2D).position


func _set_rest(pn: Dictionary, at: Vector2) -> void:
	var holder: Node2D = pn["holder"]
	holder.position += at - _rest(pn)             # (what the bob adds this step stays: no jump)
	if ws.life != null:
		ws.life.set_home(pn, at)


## A piece to a new corner (world px): its holder goes with it (a piece life swings or spins keeps its pivot).
func _move_to(pid: String, corner: Vector2) -> void:
	var pn: Dictionary = ws._piece_nodes[pid]
	var r: Rect2 = pn["rect"]
	var d: Vector2 = corner - r.position
	_set_rest(pn, _rest(pn) + d)
	r.position = corner
	pn["rect"] = r
	(pn["pc"] as Dictionary)["x"] = r.get_center().x


## Bigger or smaller by `f`, standing where it stands (the middle of its foot stays).
func _scale(f: float) -> void:
	var ids: Array = _sel()
	if ids.is_empty():
		return
	var lead := _lead(ids)
	var r: Rect2 = _union(ids, lead)
	var low := INF
	var beside := {}                               # (over the seam of a ring: each counted where the lead stands)
	for id: String in ids:
		low = minf(low, (ws._piece_nodes[id]["rect"] as Rect2).size.y)
		beside[id] = _beside(id, lead)
	# (never smaller than can be taken by the pointer, never taller than the corners let it be: a key held down or
	# a button pressed many times stops there)
	f = clampf(f, MIN_TALL / maxf(low, 1.0), MAX_TALL * ws.world.y / maxf(r.size.y, 1.0))
	if is_equal_approx(f, 1.0):
		return
	var foot := Vector2(r.get_center().x, r.end.y)
	for id: String in ids:
		var pn: Dictionary = ws._piece_nodes[id]
		var was: Rect2 = pn["rect"]
		var pr := Rect2(was.position + (beside[id] as Vector2), was.size)
		var s: Sprite2D = pn["sprite"]
		s.scale *= f
		s.position *= f
		var nr := Rect2(foot + (pr.position - foot) * f, pr.size * f)
		# (the holder sits where the drawing's corner was, or at a pivot inside it: it keeps its place in the drawing)
		_set_rest(pn, nr.position + (_rest(pn) - was.position) * f)
		if ws.life != null:
			ws.life.piece_sized(pn, f)
		pn["rect"] = nr
		_remember(id)


## Deeper (−) or nearer (+) by ONE STEP OF THE DRAWING ORDER: the chosen piece goes just behind / just in front of
## the next thing that way which it is drawn over or under (a piece, a hero); with none such, of the next one anywhere.
## (It was a hundredth of the picture's height a press, on a number that only matters between the ground's far line
## and its front edge: a stump dropped above that line took thirty presses to pass a tree, twenty of them changing
## nothing — the owner, 09.12: «я раз 20 нажал уже, но спереди дерева так и не встал».)
func _depth(by: float) -> void:
	var pid: String = ws.loc_sel
	if pid == "" or not ws._piece_nodes.has(pid):
		return
	var t: Dictionary = _depth_step(pid, by > 0.0)
	if t.is_empty():
		return
	# (a group goes as one: all of it to that depth; at one depth its first takes the place in the order, the others
	# keep their steps after it)
	var ids: Array = _sel()
	var top := -INF
	for id: String in ids:
		top = maxf(top, float((ws._piece_nodes[id]["pc"] as Dictionary).get("bias", 0.25)))
	for id: String in ids:
		var pc: Dictionary = ws._piece_nodes[id]["pc"]
		var b: Variant = null
		if t.has("bias"):
			b = snappedf(float(t["bias"]) - (top - float(pc.get("bias", 0.25))), 0.001)
			pc["bias"] = b
		_remember(id, t["base"], b)
	ws._place_layers()                             # (the order is the new one at once: the next press goes from it)
	_can = {}


## Whether the chosen piece can go [further, nearer]: there is something that way to go behind / in front of.
func can_depth(pid: String) -> Array:
	if pid == "" or not ws._piece_nodes.has(pid):
		return [false, false]
	if not _can.has(pid):
		_can = {pid: [not _depth_step(pid, false).is_empty(), not _depth_step(pid, true).is_empty()]}
	return _can[pid]


## Where the piece must stand to be one step nearer (or further) in the drawing order: {"base": share of the
## picture's height[, "bias": the order at one depth]}; {} when nothing is left that way.
func _depth_step(pid: String, nearer: bool) -> Dictionary:
	var pn: Dictionary = ws._piece_nodes[pid]
	var pc: Dictionary = pn["pc"]
	if pc["z"] == -INF:                            # (drawn in front of everyone by the set's own word)
		return {}
	if ws.loc_solo or many():                      # (one of a group taken alone: its depth is its group's; several things: each has its own)
		return {}
	# (a group is one thing in the order: it starts from its last layer that way and meets what any of it meets)
	var ids: Array = _sel()
	var mine: int = (pn["layer"] as CanvasLayer).layer
	var us: Array = []
	for id: String in ids:
		var mn: Dictionary = ws._piece_nodes[id]
		var ml: int = (mn["layer"] as CanvasLayer).layer
		mine = maxi(mine, ml) if nearer else mini(mine, ml)
		us.append({"rect": mn["rect"], "image": mn["image"]})
	var others: Array = []                         # {layer, z, bias, rect[, image]}
	for id: String in ws._piece_nodes:
		if id == "" or ids.has(id):
			continue
		var on: Dictionary = ws._piece_nodes[id]
		var oc: Dictionary = on["pc"]
		if oc["z"] == -INF:
			continue
		# (one of another group: that group's place in the order, to go before or after all of it)
		var ob: float = float((oc["of"] as Array)[0]) if oc.has("of") else float(oc.get("bias", 0.25))
		others.append({"layer": (on["layer"] as CanvasLayer).layer, "z": oc["z"], "bias": ob, "rect": on["rect"], "image": on["image"]})
	for a in ws.actors.values():
		others.append({"layer": (a.layer as CanvasLayer).layer, "z": a.z, "bias": a.bias, "rect": ws._actor_box(a)})
	# (a piece stands on the ground between its far line and its front edge: a hero come nearer than that edge is
	# in front of every piece, whatever is pressed — it is not a step to take)
	var sp = ws.space
	var zmin := 0.0
	var zmax: float = sp.depth if sp.has_depth() else 0.0
	# the next one that way: one it meets on the picture before one it does not, then the nearest in the order
	var best := {}
	for c: Dictionary in others:
		if (c["layer"] > mine) != nearer:
			continue
		if (nearer and float(c["z"]) < zmin - 0.01) or (not nearer and float(c["z"]) > zmax + 0.01):
			continue
		c["meets"] = false
		for u: Dictionary in us:
			if _meet(u, c):
				c["meets"] = true
				break
		var better: bool = best.is_empty() or (c["meets"] and not best["meets"])
		if not better and c["meets"] == best["meets"]:
			better = c["layer"] < best["layer"] if nearer else c["layer"] > best["layer"]
		if better:
			best = c
	if best.is_empty():
		return {}
	var W: Vector2 = ws.world
	var d: Dictionary = _def(pid)
	var r: Array = d.get("rect", [0, 0, 0, 0])
	var out := {"base": float(d.get("base", float(r[1]) + float(r[3])))}
	if sp.has_depth():
		# (a place on the ground a little nearer than that thing's; at the ground's front edge or its far line there
		# is no nearer or further place: there the order at one depth says who is over whom)
		var y: float = sp.floor_at(float(best["z"])) + (0.002 if nearer else -0.002) * W.y
		if y > sp.far_y and y < sp.near_y:
			out["base"] = y / W.y
			return out
		# (a little BEYOND the edge: the ground holds it exactly on the edge, at that thing's own depth — set right on
		# the edge it came out a millionth deeper than a hero standing there, and no order could put it in front)
		out["base"] = ((sp.near_y + 1.0) if nearer else (sp.far_y - 1.0)) / W.y
	out["bias"] = snappedf(float(best["bias"]) + (-0.01 if nearer else 0.01), 0.001)
	return out


## Two things are drawn over one another somewhere: their own drawings, not their empty corners (a hero: its box).
func _meet(a: Dictionary, b: Dictionary) -> bool:
	var W: Vector2 = ws.world
	var ar: Rect2 = a["rect"]
	for dx: float in ([-W.x, 0.0, W.x] if ws.wrap else [0.0]):
		var br := Rect2((b["rect"] as Rect2).position + Vector2(dx, 0.0), (b["rect"] as Rect2).size)
		var both: Rect2 = ar.intersection(br)
		if both.size.x <= 0.0 or both.size.y <= 0.0:
			continue
		if a.get("image") == null or b.get("image") == null:
			return true
		for iy in 16:
			for ix in 16:
				var p: Vector2 = both.position + both.size * Vector2((ix + 0.5) / 16.0, (iy + 0.5) / 16.0)
				if _inked(a["image"], ar, p) and _inked(b["image"], br, p):
					return true
	return false


func _inked(img: Image, r: Rect2, p: Vector2) -> bool:
	var u: Vector2 = (p - r.position) / r.size * Vector2(img.get_size())
	return img.get_pixelv(Vector2i(clampi(int(u.x), 0, img.get_width() - 1), clampi(int(u.y), 0, img.get_height() - 1))).a >= 0.25


# ----------------------------------------------------------------------------- saving

## The place made bigger or smaller against the heroes (kept until saved, as a moved piece is).
func _place_size(v: float) -> void:
	ws.loc_scale[loc["id"]] = snappedf(clampf(v, 0.4, 1.6), 0.01)
	ws._log("location", "размер места ×%.2f" % ws.loc_scale[loc["id"]])
	ws._reload()


## «Отменить»: the place as it was saved: things moved go back, things put in go, things taken away return.
func reset() -> void:
	if loc.is_empty():
		return
	var id: String = str(loc["id"])
	(ws.loc_edits.get(id, {}) as Dictionary).clear()
	ws.loc_extra.erase(id)
	ws.loc_gone.erase(id)
	ws.loc_scale.erase(id)
	ws.loc_sel = ""
	_drag = ""
	ws._log("location", "локация «%s»: несохранённое отменено" % str(loc.get("title", id)))
	ws._reload()


func save() -> void:
	var sized: bool = ws.loc_scale.has(loc.get("id", ""))
	var gone: Array = ws.loc_gone.get(loc.get("id", ""), [])
	if loc.is_empty() or (_edits().is_empty() and gone.is_empty() and not sized):
		ws._say("Нечего сохранять: предметы не двигали.")
		return
	var path: String = str(loc.get("dir", "")).path_join("set.json")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		ws._say("Не открыть %s" % path)
		return
	var text := f.get_as_text()
	f.close()
	var st: Variant = JSON.parse_string(text)
	if not (st is Dictionary):
		ws._say("set.json не читается")
		return
	if not FileAccess.file_exists(path + ".bak"):
		var bk := FileAccess.open(path + ".bak", FileAccess.WRITE)
		bk.store_string(text)
		bk.close()
	if sized:
		st["scale"] = ws.loc_scale[loc["id"]]
	var n: int = _edits().size() + gone.size()
	# (what lives ON a piece goes with it: a lamp's glow to where the lamp stands now; a piece gone takes its own away)
	var was := {}
	for p: Dictionary in st.get("pieces", []):
		was[str(p.get("id", ""))] = p
	var life: Array = []
	for l: Variant in st.get("life", []):
		if not (l is Dictionary):
			life.append(l)
			continue
		var on: String = str((l as Dictionary).get("on", (l as Dictionary).get("piece", "")))
		if on != "" and gone.has(on):
			continue
		if (l as Dictionary).has("on") and (l as Dictionary).has("at") and _edits().has(on) and was.has(on):
			var a: Array = was[on].get("rect", [])
			var b: Array = _edits()[on].get("rect", [])
			var at: Array = l["at"]
			if a.size() == 4 and b.size() == 4 and at.size() == 2 and float(a[2]) > 0.0 and float(a[3]) > 0.0:
				l["at"] = [snappedf(float(b[0]) + (float(at[0]) - float(a[0])) * float(b[2]) / float(a[2]), 0.0001),
					snappedf(float(b[1]) + (float(at[1]) - float(a[1])) * float(b[3]) / float(a[3]), 0.0001)]
				if (l as Dictionary).has("radius"):
					l["radius"] = snappedf(float(l["radius"]) * float(b[3]) / float(a[3]), 0.0001)
		life.append(l)
	if st.has("life"):
		st["life"] = life
	# (set.json names its pictures from its own folder: a thing of another place or a hand prop from the world's root)
	var kept: Array = []
	for p: Dictionary in st.get("pieces", []):
		var pid := str(p.get("id", ""))
		if pid != "" and gone.has(pid):
			continue
		if _edits().has(pid):
			var e: Dictionary = _edits()[pid]
			p["rect"] = e["rect"]
			if e.has("base"):
				p["base"] = e["base"]
			if e.has("bias"):
				p["bias"] = e["bias"]
			if e.has("draw"):
				if e["draw"] == null:
					p.erase("draw")
				else:
					p["draw"] = e["draw"]
			if e.has("group"):
				if str(e["group"]) == "":
					p.erase("group")
				else:
					p["group"] = e["group"]
		kept.append(p)
	var here: String = str(loc.get("dir", "")) + "/"
	for pid: String in ws.loc_extra.get(loc["id"], []):
		if not _edits().has(pid):
			continue
		var e2: Dictionary = (_edits()[pid] as Dictionary).duplicate(true)
		var img: String = str(e2.get("image", ""))
		e2["image"] = img.trim_prefix(here) if img.begins_with(here) else "../../" + img.trim_prefix(_root() + "/")
		if str(e2.get("group", "")) == "":
			e2.erase("group")
		if e2.get("draw", 0) == null:
			e2.erase("draw")
		kept.append(e2)
	st["pieces"] = kept
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(JSON.stringify(st, " ", false) + "\n")
	out.close()
	# the location as the workshop holds it (read once at its start) is the saved one too: a stage made again
	# (another mode, the place's size) shows the pieces where they were saved, not where they were at the start
	var sc: Dictionary = loc.get("scene", {})
	sc["pieces"] = ws.pieces_now(str(loc["id"]), sc.get("pieces", []))
	if sc.has("life"):
		sc["life"] = life
	if sized:
		sc["scale"] = ws.loc_scale[loc["id"]]
	ws._log("location", "локация «%s»: сохранено предметов %d" % [str(loc.get("title", loc["id"])), n])
	ws._emit("saved", {"kind": "location", "id": loc["id"], "pieces": n, "files": {"sets/%s/set.json" % loc["id"]: st}})
	ws._say("Готово: в «%s» записаны места %d предм. (%s)%s. Мастерская и фильмы с этой локацией берут их отсюда; исходная версия (до первого сохранения) — set.json.bak." % [str(loc.get("title", loc["id"])), n, ", ".join(_edits().keys()), (" и размер места ×%.2f" % ws.loc_scale[loc["id"]]) if sized else ""])
	_edits().clear()
	ws.loc_extra.erase(loc["id"])
	ws.loc_gone.erase(loc["id"])
	ws.loc_scale.erase(loc["id"])      # (the size is in the scene held now: no longer "not saved")
	_show_info()
	_draw_strip()
	ws._dirty_state = true


# ----------------------------------------------------------------------------- drawing

## The window of the camera on the strip (twice over the seam of a ring), the chosen piece as a tick.
class Marks extends Control:
	var ed

	func _draw() -> void:
		var cam = ed.ws.camera
		if cam == null or not cam.on:
			return
		var W: Vector2 = ed.ws.world
		var half: Vector2 = cam.screen / cam.zoom * 0.5
		var k := size / W
		var r := Rect2((cam.center - half) * k, half * 2.0 * k)
		for dx: float in [-size.x, 0.0, size.x]:
			var rr := Rect2(r.position + Vector2(dx, 0.0), r.size)
			draw_rect(rr, Color(1, 1, 1, 0.9), false, 2.0)
		var pid: String = ed.ws.loc_sel
		if pid != "" and ed.ws._piece_nodes.has(pid):
			var pr: Rect2 = ed.ws._piece_nodes[pid]["rect"]
			draw_rect(Rect2(pr.position * k, pr.size * k), Color(0.7, 0.16, 0.13, 1.0), false, 2.0)


## The chosen piece's outline on the stage.
class Outline extends Node2D:
	var ed

	func _draw() -> void:
		var pid: String = ed.ws.loc_sel
		if pid == "" or not ed.ws._piece_nodes.has(pid):
			return
		var pn: Dictionary = ed.ws._piece_nodes[pid]
		var t: Transform2D = (pn["layer"] as CanvasLayer).transform
		var mates: Array = ed._sel()
		if ed.many():                              # (several things, each at its own depth: a frame round each)
			for id: String in mates:
				var sr: Rect2 = ed.ws._piece_nodes[id]["rect"]
				var stt: Transform2D = (ed.ws._piece_nodes[id]["layer"] as CanvasLayer).transform
				draw_polyline(PackedVector2Array([stt * sr.position, stt * Vector2(sr.end.x, sr.position.y), stt * sr.end, stt * Vector2(sr.position.x, sr.end.y), stt * sr.position]), Color(0.96, 0.93, 0.87, 0.95), 2.0)
			return
		var r: Rect2 = ed._union(mates, pid)
		var pts := PackedVector2Array([t * r.position, t * Vector2(r.end.x, r.position.y), t * r.end, t * Vector2(r.position.x, r.end.y), t * r.position])
		if mates.size() > 1:                       # (a group: each of its pieces thinly, the frame round them all)
			for id: String in mates:
				var mr: Rect2 = ed.ws._piece_nodes[id]["rect"]
				var mt: Transform2D = (ed.ws._piece_nodes[id]["layer"] as CanvasLayer).transform
				draw_polyline(PackedVector2Array([mt * mr.position, mt * Vector2(mr.end.x, mr.position.y), mt * mr.end, mt * Vector2(mr.position.x, mr.end.y), mt * mr.position]), Color(0.96, 0.93, 0.87, 0.4), 1.0)
		draw_polyline(pts, Color(0.96, 0.93, 0.87, 0.95), 3.0)
		for i in 4:                                # (the corners: taken, they size it)
			var held: bool = not ed._size.is_empty() and is_equal_approx((ed._size["corner"] as Vector2).x, [r.position.x, r.end.x, r.end.x, r.position.x][i])
			draw_rect(Rect2(pts[i] - Vector2(9, 9), Vector2(18, 18)), Color(0.07, 0.09, 0.11, 1.0))
			draw_rect(Rect2(pts[i] - Vector2(6, 6), Vector2(12, 12)), Color(0.76, 0.2, 0.15, 1.0) if held else Color(0.96, 0.93, 0.87, 1.0))
