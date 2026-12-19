extends Node
## A REAL 3D HAND instead of a drawn glove (trial, 28.11: the owner - «мб наоборот будет прикольно и руками
## можно жестикулировать»). The open WebXR hand model (engine/hands/3d, MIT, Amazon) stands in its own little 3D
## world; a camera looks at the back of the hand, the wrist at the top of the picture and the fingers down - the
## same way up as the drawn gloves - and the picture it takes every frame is the hand's texture. A look ("fist",
## "point", "palm"...) is a pose of the fingers plus a roll of the whole hand about the forearm.

const W := 380                    # the picture at scale 1, px (the hand is drawn into it at PPM px per metre)
const H := 380
const PPM := 900.0                # px per metre of the model at scale 1
const WRIST_Y := 190.0            # the wrist this far below the top of the picture, px at scale 1
static var CAP_SCALE: Vector3 = (func() -> Vector3:
	var e := OS.get_environment("TADAM_CAP").split(",")
	return Vector3(float(e[0]), float(e[1]), float(e[2])) if e.size() == 3 else Vector3(1.0, 0.62, 0.45)).call()
const WRIST_W := 0.065            # the model's wrist width, metres (its cuff, for the sleeve rule)

const FINGERS := {
	"thumb": ["thumb-metacarpal", "thumb-phalanx-proximal", "thumb-phalanx-distal", "thumb-tip"],
	"index": ["index-finger-metacarpal", "index-finger-phalanx-proximal", "index-finger-phalanx-intermediate", "index-finger-phalanx-distal", "index-finger-tip"],
	"middle": ["middle-finger-metacarpal", "middle-finger-phalanx-proximal", "middle-finger-phalanx-intermediate", "middle-finger-phalanx-distal", "middle-finger-tip"],
	"ring": ["ring-finger-metacarpal", "ring-finger-phalanx-proximal", "ring-finger-phalanx-intermediate", "ring-finger-phalanx-distal", "ring-finger-tip"],
	"pinky": ["pinky-finger-metacarpal", "pinky-finger-phalanx-proximal", "pinky-finger-phalanx-intermediate", "pinky-finger-phalanx-distal", "pinky-finger-tip"],
}
const C := [75, 95, 60]           # a finger curled into the fist
const TF := [45, 45, 35]          # the thumb over the curled fingers
## look -> roll (deg about the forearm: 0 = the back of the hand to us, 180 = the palm, -90 = edge on, thumb to us)
## and the curls of each finger from the knuckle out (deg, toward the palm)
const POSES := {
	"": {"roll": 0, "index": [5, 5, 0], "middle": [5, 5, 0], "ring": [8, 8, 0], "pinky": [10, 8, 0]},
	"palm": {"roll": 180, "index": [5, 5, 0], "middle": [5, 5, 0], "ring": [8, 8, 0], "pinky": [10, 8, 0]},
	"edge": {"roll": -90},
	"level": {"roll": -90},
	# hanging at the side («смирно»): relaxed, the palm to the thigh - edge on to us, the thumb forward
	"hang": {"roll": -90, "index": [6, 8, 4], "middle": [8, 10, 4], "ring": [10, 10, 5], "pinky": [12, 10, 5], "thumb": [0, 0, 0], "together": 1.0},
	# hanging but held out from the body: the palm forward
	"hang_out": {"roll": 180, "index": [8, 10, 5], "middle": [10, 12, 5], "ring": [12, 14, 6], "pinky": [14, 14, 6], "thumb": [0, 0, 0]},
	"relaxed": {"roll": 35, "hang_roll": -90, "index": [15, 20, 10], "middle": [20, 25, 10], "ring": [25, 30, 15], "pinky": [30, 30, 15], "thumb": [10, 10, 0]},
	"fist": {"roll": 0, "index": C, "middle": C, "ring": C, "pinky": C, "thumb": TF},
	"fist_side": {"roll": -90, "index": C, "middle": C, "ring": C, "pinky": C, "thumb": TF},
	"fist_palm": {"roll": 180, "index": C, "middle": C, "ring": C, "pinky": C, "thumb": TF},
	"fist_front": {"roll": 0, "index": C, "middle": C, "ring": C, "pinky": C, "thumb": TF},
	"point": {"roll": 0, "middle": C, "ring": C, "pinky": C, "thumb": TF},
	"thumb": {"roll": 180, "hang_roll": -90, "index": C, "middle": C, "ring": C, "pinky": C, "thumb_up": true},
	"thumb_back": {"roll": 0, "index": C, "middle": C, "ring": C, "pinky": C, "thumb_aim": 0.3},
	"peace": {"roll": 180, "ring": C, "pinky": C, "thumb": TF},
	"ok": {"roll": 180, "index": [45, 70, 40], "thumb": [30, 40, 30]},
	"pinch": {"roll": 120, "hang_roll": -90, "index": [35, 50, 30], "middle": C, "ring": C, "pinky": C, "thumb": [25, 30, 20]},
	"shake": {"roll": -90, "index": [10, 10, 5], "middle": [12, 10, 5], "ring": [14, 12, 5], "pinky": [16, 12, 5], "thumb": [-10, 0, 0]},
	"shake_palm": {"roll": 140, "hang_roll": -90, "index": [10, 10, 5], "middle": [12, 10, 5], "ring": [14, 12, 5], "pinky": [16, 12, 5]},
	"shake_alt": {"roll": -90, "index": [10, 10, 5], "middle": [12, 10, 5], "ring": [14, 12, 5], "pinky": [16, 12, 5]},
	"palm_out": {"roll": 180, "index": [15, 20, 10], "middle": [15, 20, 10], "ring": [18, 22, 10], "pinky": [20, 22, 10]},
	"offer": {"roll": 180, "index": [15, 20, 10], "middle": [15, 20, 10], "ring": [18, 22, 10], "pinky": [20, 22, 10]},
	"edge_back": {"roll": 90},
	# the hand on an instrument's neck (the owner, 04.12): the fingers curled over the neck and coming at us, so the
	# hand is seen end on - the knuckles and the fingertips, the wrist behind them (no place where it meets the sleeve)
	# (the owner's photo: the back of the hand to us, upright, the fingers bent over at the middle joints)
	"fret": {"roll": 0, "pitch": 12, "index": [12, 100, 40], "middle": [12, 100, 40], "ring": [15, 100, 40], "pinky": [18, 100, 40], "thumb": [50, 50, 30]},
}

## the looks: POSES and the hands made in the master's «Кисть» (engine/hands/3d/poses.json: {name: pose}; a pose made
## there carries "free": true - exactly as made, no automatic turns)
static var LOOKS: Dictionary = (func() -> Dictionary:
	var all: Dictionary = POSES.duplicate()
	for path: String in ["res://hands/3d/poses.json", "user://hands/poses.json"]:
		if FileAccess.file_exists(path):
			var got: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if got is Dictionary:
				for k: String in got:
					if got[k] is Dictionary:
						all[k] = got[k]
	return all).call()

static var _scenes: Dictionary = {}      # path -> the loaded glTF state (one load per file)

var vp: SubViewport
var cam: Camera3D
var skel: Skeleton3D
var pivot: Node3D
var rest: Dictionary = {}
var k := 1.0
static var DEBUG := OS.get_environment("TADAM_HAND_DEBUG") == "1"   # (every pose printed)
var look := "?"
var custom: Dictionary = {}     # the master's «Кисть»: a pose being made, over whatever look the hero asks for
var across := false            # (a hand across the body, on the chest: its back to us)
var hanging := false           # (a hand hanging down: a look with hang_roll takes it)
var screen_rot := 0.0          # the hand's rotation on the screen (rad), for a thumb that points up
var cam_right := Vector3.RIGHT
var view_axis := Vector3.BACK   # toward the camera: a turn about it turns the picture
var mirror_roll := false        # (a left hand: its rolls the other way round)
# a new look comes over BLEND s, not in one frame: the palm jumped at the start of every gesture (the owner, 13.12:
# «когда нажимаю плей резко ладони дергаются»)
const BLEND := 0.15
var _shown: Dictionary = {}     # the pose drawn now (blended)
var _from: Dictionary = {}
var _to: Dictionary = {}
var _bt := 1.0

const GLOVE_LIT := 0.82              # the light makes the glove lighter than its colour: this much darker to match the arm
var glove: StandardMaterial3D        # the glove's one material (black; puppet.gd gives it the hero's colour)


## The glove in another colour (the hero's "gloves_colour": its skin, its sleeve).
func set_colour(c: Color) -> void:
	glove.albedo_color = Color(c.r * GLOVE_LIT, c.g * GLOVE_LIT, c.b * GLOVE_LIT)
	_redraw = 2


## THE HAND IS DRAWN ONLY WHEN IT CHANGES (a new pose, a pose on its way, another colour), two frames each time (the
## skeleton takes its bones a frame late). Drawn every frame, the six hands of three heroes were six 3D pictures with
## smoothing a frame for hands that stood still, and the title card stalled in a browser (the owner, 19.12: «лаги
## жесткие на момент заставки»). The picture made last stays in the viewport's texture.
var _redraw := 2


## `left`: the model of an anatomical left hand. k: the picture's scale (the sleeve rule).
func _init(left: bool, scale_k: float) -> void:
	k = scale_k
	mirror_roll = left
	var path := "res://hands/3d/" + ("left" if left else "right") + ".glb"
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var file := path if FileAccess.file_exists(path) else path + ".bin"
	doc.append_from_buffer(FileAccess.get_file_as_bytes(file), "", st)
	var hand: Node3D = doc.generate_scene(st)
	vp = SubViewport.new()
	vp.size = Vector2i(maxi(int(W * k), 8), maxi(int(H * k), 8))
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	pivot = Node3D.new()
	vp.add_child(pivot)
	pivot.add_child(hand)
	skel = _find(hand)
	for b in skel.get_bone_count():
		rest[skel.get_bone_name(b)] = skel.get_bone_global_rest(b)
	var w: Transform3D = rest["wrist"]
	hand.position = -w.origin
	var back: Vector3 = w.basis.y.normalized()       # the back of the hand faces along the wrist's y
	var mat := StandardMaterial3D.new()
	glove = mat
	mat.albedo_color = Color(0.2, 0.2, 0.22)
	mat.roughness = 1.0
	mat.metallic_specular = 0.05
	for m in _meshes(hand):
		if m.get_aabb().size.length() > 1.0:
			m.visible = false                         # (a helper sphere in the file)
		else:
			m.material_override = mat
	# the glove's end at the wrist is ROUND, not the model's cut (the owner, 04.12: a hand over a thing - a pipe, a
	# neck - showed the flat cut where it leaves the sleeve): a flattened ball on the wrist closes it
	var cap := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = WRIST_W * 0.5
	ball.height = WRIST_W
	cap.mesh = ball
	cap.material_override = mat
	hand.add_child(cap)
	cap.transform = Transform3D(w.basis.orthonormalized(), w.origin) * Transform3D(Basis.from_scale(CAP_SCALE), Vector3.ZERO)
	var light := DirectionalLight3D.new()
	vp.add_child(light)
	light.look_at_from_position(back * 1.0 + Vector3(0, 0.8, 0.5), Vector3.ZERO, Vector3.UP)
	light.light_energy = 2.2
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 0.35
	we.environment = e
	vp.add_child(we)
	cam = Camera3D.new()
	cam.cull_mask = 1
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = H / PPM                               # the picture's height in metres
	vp.add_child(cam)
	var centre := Vector3(0, -(H * 0.5 - WRIST_Y) / PPM, 0)
	cam.look_at_from_position(centre + back * 0.6, centre, Vector3.UP)
	cam.current = true
	view_axis = back
	cam_right = cam.global_transform.basis.x if cam.is_inside_tree() else back.cross(Vector3.UP).normalized() * -1.0
	set_pose("")

func texture() -> Texture2D:
	return vp.get_texture()


## The wrist in the picture, px (at this k).
func wrist_px() -> Vector2:
	return Vector2(vp.size.x * 0.5, WRIST_Y * k)

func set_pose(name: String) -> void:
	if name == look:
		return
	look = name
	if custom.is_empty():
		_go(LOOKS.get(name, POSES[""]))

## The master's «Кисть»: this pose now, whatever look the hero asks for; {} gives the hand back to its look.
func set_custom(p: Dictionary) -> void:
	custom = p
	_go(p if not p.is_empty() else LOOKS.get(look, POSES[""]))

## The hand's rotation on the screen changed (rad): a thumb that points up is re-aimed.
func set_screen_rot(r: float) -> void:
	if absf(wrapf(r - screen_rot, -PI, PI)) < 0.03:
		return
	screen_rot = r
	if _bt >= 1.0:
		_apply(custom if not custom.is_empty() else LOOKS.get(look, POSES[""]))

## To pose `p` over BLEND s from the one drawn now (the first one: at once).
func _go(p: Dictionary) -> void:
	if _shown.is_empty():
		_bt = 1.0
		_apply(p)
		return
	_from = _shown.duplicate(true)
	_to = p
	_bt = 0.0


func _process(delta: float) -> void:
	if _bt < 1.0:
		_bt = minf(_bt + delta / BLEND, 1.0)
		_apply(_to if _bt >= 1.0 else _mix(_from, _to, smoothstep(0.0, 1.0, _bt)))
	if _redraw > 0:          # after the pose: a pose that began this frame is drawn this frame
		_redraw -= 1
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE


## Two poses mixed: the turns (the short way round) and each finger's bends; the rest is the new pose's.
static func _mix(a: Dictionary, b: Dictionary, u: float) -> Dictionary:
	var out := b.duplicate(true)
	for key: String in ["roll", "pitch", "turn", "together"]:
		var x := float(a.get(key, 0.0))
		var y := float(b.get(key, 0.0))
		if key == "roll":
			y = x + wrapf(y - x, -180.0, 180.0)
		out[key] = lerpf(x, y, u)
	for f: String in FINGERS:
		var fa: Array = a.get(f, [])
		var fb: Array = b.get(f, [])
		var m: Array = []
		for i in maxi(fa.size(), fb.size()):
			m.append(lerpf(float(fa[i]) if i < fa.size() else 0.0, float(fb[i]) if i < fb.size() else 0.0, u))
		out[f] = m
	return out


func _apply(p: Dictionary) -> void:
	_shown = p
	_redraw = 2
	var roll := float(p.get("roll", 0))
	var free: bool = bool(p.get("free", false))     # (made in «Кисть»: as made, none of the automatic turns)
	# a thumbs up shows its curled fingers to us, the thumb on top - the classic «класс» (the owner, 28.11); only a
	# hanging hand goes edge on (hang_roll)
	if p.has("hang_roll") and not free:
		# a hand hanging down can't keep a turn the wrist doesn't have (the owner, 28.11, pinch on a hanging arm:
		# «так руки не могут выворачиваться наружу»): it goes edge on, as at attention
		var down := Vector2(0.0, 1.0).rotated(screen_rot).y
		if down > (0.5 if hanging else 0.65):
			roll = float(p["hang_roll"])
			hanging = true
		else:
			hanging = false
	else:
		hanging = false
	if p.has("thumb_up") and hanging:
		# no thumbs up from a hanging hand (the owner, 28.11, «класс» with the arms folded: «вывернуты руки»): a
		# plain fist edge on, the thumb over it
		p = POSES["fist_side"]
		roll = float(p.get("roll", 0))
	if not hanging and not free:
		# a hand across the body (it points toward the middle, on the chest): the palm faces the body, so we see its
		# back, whatever the gesture (the owner, 28.11: «на груди всегда тыльная»)
		var points := Vector2(0.0, 1.0).rotated(screen_rot)
		var inward := points.x * (-1.0 if mirror_roll else 1.0)
		# (...but a hand held UP is not one on the chest: in a high five the taller one's hand leaned to its own head
		#  and turned its back to us beside the other's palm - the owner, 14.12: «у одного норм, у другого тыльная»)
		var raised: bool = -points.y > (0.75 if across else 0.65)
		if inward > (0.45 if across else 0.6) and not raised:
			roll = 0.0
			across = true
		else:
			across = false
	# (a raised hand edge on keeps its thumb to us: the owner tried it, 28.11 - a hand goes up so all the way, no
	# turn to the pinky)
	var tilt := 0.0
	if p.has("thumb_up") and not across:
		# the classic «класс» is a fist lying level, its fingers stacked, the thumb on top (the owner, 28.11: on a
		# raised forearm the upright fist read as a claw): the wrist bends it level, outward, whatever the forearm does
		var out := Vector2(1.0 if mirror_roll else -1.0, 0.0).rotated(-screen_rot)
		tilt = clampf(-Vector2(0.0, 1.0).angle_to(out), -PI * 0.55, PI * 0.55)
	if DEBUG:
		print("H3D %d %s look=%s roll=%.0f rot=%.2f hang=%s across=%s" % [Engine.get_process_frames(), name, look, roll, screen_rot, hanging, across])
	# "pitch": the fingers come toward us (deg), about the picture's level axis
	var pitch := deg_to_rad(float(p.get("pitch", 0)))
	tilt += deg_to_rad(float(p.get("turn", 0)))     # "turn": the hand turned in the picture's plane (deg)
	pivot.basis = Basis(view_axis, tilt) * Basis(cam_right, pitch) * Basis(Vector3.UP, deg_to_rad(-roll if mirror_roll else roll))
	for f: String in FINGERS:
		var chain: Array = FINGERS[f]
		var g: Array = []
		for n in chain:
			g.append(rest[n])
		var curls: Array = p.get(f, [])
		for i in range(1, chain.size()):
			var c: float = float(curls[i - 1]) if i - 1 < curls.size() else 0.0
			if c == 0.0:
				continue
			var t: Transform3D = g[i]
			var about := Transform3D(Basis(), t.origin) * Transform3D(Basis(t.basis.x.normalized(), deg_to_rad(-c)), Vector3.ZERO) \
					* Transform3D(Basis(), -t.origin)
			for j in range(i, chain.size()):
				g[j] = about * g[j]
		# the thumb aimed along the hand (thumbs up): its whole chain turns at its base so that it points the way the
		# fingers do (down the picture), leaning this much toward its own side
		if f == "thumb" and (p.has("thumb_aim") or p.has("thumb_up")):
			var base0: Vector3 = g[0].origin
			var now_dir: Vector3 = (g[chain.size() - 1].origin - base0).normalized()
			var side := Vector3(now_dir.x, 0.0, now_dir.z)
			side = side.normalized() if side.length() > 0.001 else Vector3.ZERO
			var want: Vector3 = (Vector3.DOWN + side * float(p.get("thumb_aim", 0.3))).normalized()
			if p.has("thumb_up"):
				# the top of the screen, seen in the hand's picture (it is turned by screen_rot), in the skeleton's frame
				var up2 := Vector2(0.0, -1.0).rotated(-screen_rot)
				var world: Vector3 = (cam_right * up2.x + Vector3.UP * -up2.y).normalized()
				want = (pivot.basis.inverse() * world).normalized()
				# leaning a little toward the fingers: the thumb stands over the fist, not back at the wrist
				want = (want + Vector3.DOWN * float(p.get("thumb_lean", 0.25))).normalized()
			var ax2: Vector3 = now_dir.cross(want)
			if ax2.length() > 0.001:
				# (a thumbs up lifts its base only half way, the rest is the phalanges: whole the thumb grew out of the
				# wrist, not at all it looked broken - the owner, 28.11)
				var part: float = 0.5 if p.has("thumb_up") else 1.0
				var turn := Transform3D(Basis(), base0) * Transform3D(Basis(ax2.normalized(), now_dir.angle_to(want) * part), Vector3.ZERO) * Transform3D(Basis(), -base0)
				for j in chain.size():
					g[j] = turn * g[j]
			if p.has("thumb_up"):
				# and straight: every joint past the base lines up with the aim (the rest pose keeps the thumb bent, the
				# owner, 28.11: «палец для класса не достаточно прямой»)
				for i in range(1, chain.size() - 1):
					var seg: Vector3 = (g[i + 1].origin - g[i].origin).normalized()
					var ax3: Vector3 = seg.cross(want)
					if ax3.length() < 0.001:
						continue
					var o3: Vector3 = g[i].origin
					var st := Transform3D(Basis(), o3) * Transform3D(Basis(ax3.normalized(), seg.angle_to(want)), Vector3.ZERO) * Transform3D(Basis(), -o3)
					for j in range(i, chain.size()):
						g[j] = st * g[j]
				# a real thumbs-up thumb: thick, a little shorter, its tip bent back (the owner, 28.11: the model's thumb
				# straight up was long and thin, «не как ништяк»)
				var tip_back: float = deg_to_rad(float(p.get("thumb_tip_back", 8.0)))
				var o2: Vector3 = g[2].origin
				var bend := Transform3D(Basis(), o2) * Transform3D(Basis(g[2].basis.x.normalized(), tip_back), Vector3.ZERO) * Transform3D(Basis(), -o2)
				for j in range(2, chain.size()):
					g[j] = bend * g[j]
				var short: float = float(p.get("thumb_len", 0.85))
				var o1: Vector3 = g[1].origin
				for j in range(2, chain.size()):
					g[j].origin = o1 + (g[j].origin - o1) * short
				var thick: float = float(p.get("thumb_thick", 1.35))
				for j in chain.size():
					var nxt: Vector3 = g[mini(j + 1, chain.size() - 1)].origin - g[j].origin
					if j == chain.size() - 1:
						nxt = g[j].origin - g[j - 1].origin
					var loc: Vector3 = (g[j].basis.inverse() * nxt).abs()
					var along: int = 0 if loc.x >= loc.y and loc.x >= loc.z else (1 if loc.y >= loc.z else 2)
					var th: float = thick if j > 0 else 1.0       # (the base in the palm as it is: thick there, a cone)
					var sc := Vector3(th, th, th)
					sc[along] = short if j > 0 else 1.0
					g[j].basis = g[j].basis * Basis.from_scale(sc)
		# fingers drawn together: each turns toward the middle finger about the palm's normal at its knuckle
		var tog: float = float(p.get("together", 0.0))
		if tog != 0.0 and f in ["index", "ring", "pinky"]:     # (below 0: spread apart)
			var mid: Transform3D = rest["middle-finger-phalanx-proximal"]
			var base: Transform3D = g[1]
			var dir_f: Vector3 = (g[chain.size() - 1].origin - base.origin).normalized()
			var dir_m: Vector3 = (rest["middle-finger-tip"].origin - mid.origin).normalized()
			var ax: Vector3 = dir_f.cross(dir_m)
			if ax.length() > 0.001:
				var ang: float = dir_f.angle_to(dir_m) * tog
				var about := Transform3D(Basis(), base.origin) * Transform3D(Basis(ax.normalized(), ang), Vector3.ZERO) * Transform3D(Basis(), -base.origin)
				for j in range(1, chain.size()):
					g[j] = about * g[j]
		for i in chain.size():
			skel.set_bone_pose(skel.find_bone(chain[i]), g[i])

static func _find(n: Node) -> Skeleton3D:
	if n is Skeleton3D: return n
	for c in n.get_children():
		var s := _find(c)
		if s: return s
	return null

static func _meshes(n: Node) -> Array:
	var a := []
	if n is MeshInstance3D: a.append(n)
	for c in n.get_children(): a += _meshes(c)
	return a
