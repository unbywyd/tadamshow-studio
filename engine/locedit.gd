extends RefCounted
## THE LOCATION EDITOR of the workshop (docs/environment-tz.md О3): the «Локация» mode.
##   the whole location as a strip on top of the panel, the camera's window drawn on it: pressed or dragged, the
##   camera goes there; «◀ / ▶» turn by 45°, «Полный круг» goes all the way round, the slider is the zoom;
##   the location's pieces as buttons: a press chooses one and brings the camera to it;
##   on the stage: drag a piece to move it, the wheel makes it bigger or smaller, Q / E move it deeper / nearer
##   (behind or in front of the heroes);
##   «Сохранить локацию» writes the pieces' places, sizes and depths into the set's set.json (set.json.bak keeps
##   the one before); `state.json` says what is chosen (Claude reads it).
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
var _round := 0.0                       # «Полный круг»: seconds left
var _strip_drag := false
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
	col.add_child(ws._help("Вся локация: нажмите или ведите по полосе — камера поедет туда. Предмет на сцене тяните мышью, колесо — крупнее или мельче, Q / E — дальше или ближе (за героем или перед ним).", 16))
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
	act.add_child(ws._btn("Дальше (Q)", func() -> void: _depth(-0.01)))
	act.add_child(ws._btn("Ближе (E)", func() -> void: _depth(0.01)))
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
	if _strip == null or _strip_base == null:
		return
	var img: Image = _strip_base.duplicate()
	var S := Vector2(img.get_width(), img.get_height())
	var sc: Dictionary = loc.get("scene", {})
	var all: Array = []
	for b: Dictionary in sc.get("backdrops", []):
		all.append(b)
	for p: Dictionary in sc.get("pieces", []):
		all.append(_def(str(p.get("id", ""))) if p.has("id") else p)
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


## A piece as set.json has it now (with the edits not yet saved).
func _def(pid: String) -> Dictionary:
	if _edits().has(pid):
		return _edits()[pid]
	for p: Dictionary in loc.get("scene", {}).get("pieces", []):
		if str(p.get("id", "")) == pid:
			return p
	return {}


## Its new place and size written as set.json says them (shares of the world), and the depth sorted again.
func _remember(pid: String, base_share: float = -1.0) -> void:
	var pn: Dictionary = ws._piece_nodes[pid]
	var r: Rect2 = pn["rect"]
	var d: Dictionary = _def(pid).duplicate(true)
	var W: Vector2 = ws.world
	d["rect"] = [snappedf(r.position.x / W.x, 0.00001), snappedf(r.position.y / W.y, 0.00001), snappedf(r.size.x / W.x, 0.00001), snappedf(r.size.y / W.y, 0.00001)]
	if base_share >= 0.0:
		d["base"] = snappedf(base_share, 0.0001)
	_edits()[pid] = d
	ws._emit("piece", {"location": loc["id"], "piece": pid, "rect": d["rect"], "base": d.get("base", null)})
	var pc: Dictionary = pn["pc"]
	pc["x"] = r.get_center().x
	if pc["z"] != -INF:
		var base: float = W.y * float(d.get("base", float(d["rect"][1]) + float(d["rect"][3])))
		pc["z"] = ws.space.ground_of(Vector2(r.get_center().x, base)).y
	_show_info()
	_draw_strip()


func choose(pid: String, go: bool) -> void:
	ws.loc_sel = pid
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


## The stage's mouse in this mode: press a piece to choose it and drag it; the wheel sizes it.
func mouse(e: InputEvent, m: Vector2) -> bool:
	if e is InputEventMouseButton:
		var b := e as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_LEFT:
			if b.pressed:
				var pid := _pick(m)
				if pid == "":
					return false
				choose(pid, false)
				var pn: Dictionary = ws._piece_nodes[pid]
				_drag = pid
				_drag_off = ((pn["layer"] as CanvasLayer).transform.affine_inverse() * m) - (pn["rect"] as Rect2).position
				return true
			if _drag != "":
				_remember(_drag)
				_drag = ""
				return true
		elif b.pressed and b.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and ws.loc_sel != "":
			if _pick(m) == ws.loc_sel:
				_scale(1.05 if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.05)
				return true
	elif e is InputEventMouseMotion and _drag != "":
		var pn: Dictionary = ws._piece_nodes[_drag]
		var p: Vector2 = (pn["layer"] as CanvasLayer).transform.affine_inverse() * m
		_move_to(_drag, p - _drag_off)
		return true
	return false


func key(code: int) -> bool:
	if code == KEY_Q:
		_depth(-0.01)
		return true
	if code == KEY_E:
		_depth(0.01)
		return true
	return false


## A piece to a new corner (world px): its holder goes with it (a piece life swings or spins keeps its pivot).
func _move_to(pid: String, corner: Vector2) -> void:
	var pn: Dictionary = ws._piece_nodes[pid]
	var r: Rect2 = pn["rect"]
	var d: Vector2 = corner - r.position
	(pn["holder"] as Node2D).position += d
	r.position = corner
	pn["rect"] = r
	(pn["pc"] as Dictionary)["x"] = r.get_center().x


## Bigger or smaller by `f`, standing where it stands (the middle of its foot stays).
func _scale(f: float) -> void:
	var pid: String = ws.loc_sel
	if pid == "" or not ws._piece_nodes.has(pid):
		return
	var pn: Dictionary = ws._piece_nodes[pid]
	var r: Rect2 = pn["rect"]
	var foot := Vector2(r.get_center().x, r.end.y)
	var s: Sprite2D = pn["sprite"]
	var holder: Node2D = pn["holder"]
	s.scale *= f
	s.position *= f
	var nr := Rect2(Vector2(foot.x - r.size.x * f * 0.5, foot.y - r.size.y * f), r.size * f)
	# (the holder sits where the drawing's corner was, or at a pivot inside it: it keeps its place in the drawing)
	holder.position = nr.position + (holder.position - r.position) * f
	pn["rect"] = nr
	_remember(pid)


## Deeper (−) or nearer (+): where on the ground it stands, so heroes go in front of it or behind it.
func _depth(by: float) -> void:
	var pid: String = ws.loc_sel
	if pid == "" or not ws._piece_nodes.has(pid):
		return
	var d: Dictionary = _def(pid)
	var r: Array = d.get("rect", [0, 0, 0, 0])
	var base: float = float(d.get("base", float(r[1]) + float(r[3]))) + by
	_remember(pid, clampf(base, 0.3, 1.2))


# ----------------------------------------------------------------------------- saving

## The place made bigger or smaller against the heroes (kept until saved, as a moved piece is).
func _place_size(v: float) -> void:
	ws.loc_scale[loc["id"]] = snappedf(clampf(v, 0.4, 1.6), 0.01)
	ws._log("location", "размер места ×%.2f" % ws.loc_scale[loc["id"]])
	ws._reload()


func save() -> void:
	var sized: bool = ws.loc_scale.has(loc.get("id", ""))
	if loc.is_empty() or (_edits().is_empty() and not sized):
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
	var n := 0
	for p: Dictionary in st.get("pieces", []):
		var pid := str(p.get("id", ""))
		if _edits().has(pid):
			var e: Dictionary = _edits()[pid]
			p["rect"] = e["rect"]
			if e.has("base"):
				p["base"] = e["base"]
			n += 1
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(JSON.stringify(st, " ", false) + "\n")
	out.close()
	# the location as the workshop holds it (read once at its start) is the saved one too: a stage made again
	# (another mode, the place's size) shows the pieces where they were saved, not where they were at the start
	var sc: Dictionary = loc.get("scene", {})
	var held: Array = sc.get("pieces", [])
	for i in held.size():
		var hid := str((held[i] as Dictionary).get("id", ""))
		if _edits().has(hid):
			held[i] = _edits()[hid]
	if sized:
		sc["scale"] = ws.loc_scale[loc["id"]]
	ws._log("location", "локация «%s»: сохранено предметов %d" % [str(loc.get("title", loc["id"])), n])
	ws._emit("saved", {"kind": "location", "id": loc["id"], "pieces": n, "files": {"sets/%s/set.json" % loc["id"]: st}})
	ws._say("Готово: в «%s» записаны места %d предм. (%s)%s. Мастерская и фильмы с этой локацией берут их отсюда; исходная версия (до первого сохранения) — set.json.bak." % [str(loc.get("title", loc["id"])), n, ", ".join(_edits().keys()), (" и размер места ×%.2f" % ws.loc_scale[loc["id"]]) if sized else ""])
	_edits().clear()
	_show_info()
	_draw_strip()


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
		var r: Rect2 = pn["rect"]
		var pts := PackedVector2Array([t * r.position, t * Vector2(r.end.x, r.position.y), t * r.end, t * Vector2(r.position.x, r.end.y), t * r.position])
		draw_polyline(pts, Color(0.7, 0.16, 0.13, 0.95), 3.0)
