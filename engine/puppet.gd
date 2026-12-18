extends Node2D
## A jointed puppet assembled at runtime from rig.json and a directory of part images.
##
## Every part is a plain Node2D whose origin is the joint with its parent; a joint angle is that
## node's rotation (radians inside, degrees in the API; 0 = rest pose, positive = clockwise on
## screen). Because the child node lives inside the parent node at the joint point, the two parts
## of a joint always share that point: the puppet cannot come apart.
##
## All geometry comes from the rig file (every puppet may have its own proportions); a part's box
## is only the canvas of its image. Puppet space (the local space of this node) is the assembled
## rest pose in the rig's sheet pixels. Position and scale of this node only place the puppet on
## the stage (scale = wanted height / rig.body_height), so the motion is the same at any
## on-screen size. The animator moves HANDLES, the joints follow:
##   body handle    position + lean of the root part
##   angle handles  a goal angle that the part follows on a spring
##   IK handles     a target for the END part's joint; the two bones are solved in ik.gd,
##                  or the chain is "free" and hangs and swings (springs.gd)
## Everything advances in step(): fixed 1/60 s, no randomness, no dependence on frame rate.

const IK := preload("res://ik.gd")
const Springs := preload("res://springs.gd")
const Rivet := preload("res://rivet.gd")
const Frames := preload("res://frames.gd")

const DT := 1.0 / 60.0
const POLE_DOWN := 2.4            # how steeply down the elbow line goes (its slope: 2.4 = 67 degrees)


class Part:
	var name: String
	var parent: Part              # null for the root
	var node: Node2D              # origin = the joint with the parent
	var sprite: Sprite2D
	var h3d = null               # a real 3D hand in place of the drawn glove (TADAM_HANDS_3D=1, trial)
	var over: Sprite2D            # a glove: the hand below its cuff, drawn OVER the sleeve (the cuff stays under it)
	var knob: Polygon2D           # a 3D hand that holds a thing is hidden; this oval of the glove peeps from the sleeve
	var knob_y := 0.0             # the knob's middle below the wrist, px (the thing is held there)
	var pivot: Vector2            # that joint in sheet coords (joint.at; origin for the root)
	var rest: Vector2             # that joint in puppet space in the rest pose
	var z := 0
	var lo := -PI                 # limits, radians
	var hi := PI
	var angle := 0.0              # joint angle, radians
	var rest_angle := 0.0         # its angle in the puppet's rest stance (rig "rest"), radians
	var skins: Dictionary = {}    # second drawings: variant name -> { texture, position }; "" = the first one
	var wear: Texture2D           # head only: what stays on over a recorded face (scarf, hat, hair), with a hole
	var back: Texture2D           # ... and the shadow inside that hole
	var hat: Texture2D            # head only: a hat worn on top of a recorded head (then nothing else is painted)
	var skin := ""                # the one shown now
	var frames: Array = []        # FRAMES of the first drawing (rig "frames", frames.gd): textures, [0] = that drawing
	var fspec: Dictionary = {}    # ... their order and speed
	var ftime := 0.0              # ... seconds played (times the speed)
	var fspeed := 1.0             # ... 1 = as the rig says, 0 = stands still
	var fnow := 0                 # ... the frame shown, from 0
	var vel := 0.0                # its velocity, rad/s
	var goal := 0.0               # angle the spring pulls to (angle handles)
	var home := Vector2.ZERO      # where its joint sits in the parent's frame, as drawn
	var shift := Vector2.ZERO     # ...moved by an action, puppet px in the parent's frame (a shoulder raised, the head drawn in)
	var squeeze := 1.0            # its drawing's width (a hand seen EDGE ON is the flat hand squeezed across)
	var rigid := false            # goes straight to its goal, no swing of its own (a skirt whose cloth does the swinging)
	var idle := 0.0               # share of the idle sway this part gets
	var center: Vector2           # middle of the painted pixels seen from the joint: the weight
	var painted: Rect2            # painted pixels of the image, in the part's own frame
	var edge_l := PackedFloat32Array()   # head only: per row of the image, its leftmost / rightmost painted x
	var edge_r := PackedFloat32Array()   # (part frame); row y of the image is at sprite.position.y + y
	var axis := 0.0               # direction of `center`
	var length := 100.0           # pendulum length, px
	var chain: Chain              # the IK chain this part belongs to, or null
	var slot := -1                # 0, 1 = the two bones, 2 = the end part
	var rot := 0.0                # total rotation in puppet space
	var xf := Transform2D.IDENTITY   # transform in puppet space
	var p1: Vector2               # joint position one and two steps ago (for its acceleration)
	var p2: Vector2
	var r1 := 0.0                 # parent rotation one and two steps ago
	var r2 := 0.0


class Chain:
	var a: Part                   # bone 1 (upper arm, thigh)
	var b: Part                   # bone 2 (forearm, shin)
	var end: Part                 # hand, foot
	var l1 := 0.0                 # bone lengths
	var l2 := 0.0
	var dir1 := 0.0               # rest direction of each bone in its own frame
	var dir2 := 0.0
	var target: Vector2           # puppet space, for the end part's joint
	var free := true              # not solved: hangs and swings
	var arm := false              # an arm (its root above the body's): its elbow rule is a wedge, a leg's a line
	var grab := 1.0               # 0..1, eases a caught limb into the IK pose
	var bend_mode := "out"        # "out" | "front" | "back" | "fixed"
	var pole: Vector2             # "out": the middle joint prefers this direction (puppet space)
	var side := 1.0               # the side the middle joint is on (bend sign)
	var wrong := 0                # steps in a row the middle joint has been on the side it should not be on
	var bend := 1.0               # the same, smoothed: passes through 0 (straight) when it flips
	var end_mode := "follow"      # "follow": end angle relative to bone 2; "level": in puppet space
	var end_angle := 0.0
	var sol_a := 0.0              # last IK solution, joint angles
	var sol_b := 0.0


@export var auto_step := false          ## step() from _physics_process; off when a stage drives it
@export var facing := 1                 ## -1 / +1, used by "front" / "back" bend modes
@export var idle_enabled := true
var idle_gain := 1.0                    ## 0..1: how much of the idle life shows now (a body that lies does not breathe itself up and down)
@export var idle_period := 3.6          ## seconds per breath
@export var idle_rise := 2.5            ## px the body lifts on a breath
@export var idle_angle := 1.2           ## degrees of sway on the angle-handle parts
@export var rivet_radius := 7.0
@export var gravity := 9000.0           ## px/s^2 in puppet space: a 140 px limb swings in about 0.8 s
@export var flip_time := 0.18           ## seconds an elbow takes to swing over to the other side
@export var flip_slack := 0.25          ## ...which it does at once this close to straight (share of reach)
@export var wrong_steps := 6            ## ...and, folded, after this many steps on the wrong side: never left there
@export var grab_time := 0.15           ## seconds a caught limb takes to reach the IK pose
@export var min_pendulum := 60.0        ## px, keeps short parts (hands, feet) from buzzing
@export var max_accel := 60000.0        ## px/s^2, cap on the joint acceleration fed to the springs
@export var max_spin := 30.0            ## rad/s, cap on any joint velocity

## Spring settings: stiffness, damping, gravity, inertia (see springs.gd).
var limp := Springs.Params.new(0.0, 2.2, 1.0, 0.8)        # bones of a free chain: pendulums
var limp_end := Springs.Params.new(60.0, 6.0, 1.0, 0.8)   # end part of a free chain: floppy
var held := Springs.Params.new(170.0, 9.0, 0.0, 0.35)     # everything else: wobbles, then settles

## HANDS made simple: "" (or "drawn" in a scene) = as painted (back, palm, fist, edge drawings); "one" = the painted hand only, the same in
## every pose; "stump" = the top third of the painted hand, rounded off (no fingers); "none" = no hand at all; "ball" = a round knob; "mitten" = a mitten with a thumb
## (these two drawn here); "glove" = THE SHARED GLOVES, the same drawings for every hero (_glove_hand). Drawn here, in the colour of the hero's own painted hand, ONE
## drawing for every pose: nothing is swapped, a fist and an open hand look the same, a thing held lies behind it.
static var hand_style := "glove"       # (the default since 26.11: the owner wants one pair of gloves on every hero, no stumps)
var rig: Dictionary = {}
var parts: Dictionary = {}       # name -> Part
var chains: Dictionary = {}      # handle name -> Chain
var order: Array[Part] = []      # parents before children, the root first
var root: Part
var body_pos := Vector2.ZERO     # body handle, puppet space
var body_lean := 0.0             # radians
var steps := 0                   # fixed steps since the last reset: the puppet's clock
var wrong_total := 0             # steps any held limb spent with its middle joint on the wrong side (a scene checks this)
var wrong_longest := 0           # the longest such run

var _idle_mix := 0.0
var _fist_last: Dictionary = {}        # "hand_r:fist_side" -> the drawing the turning rule chose last
var _fist_turns: Dictionary = {}       # hand -> its drawing ("fist" / "fist_side"): turns to the fingers' side once the forearm comes up
const FIST_UP := 0.35                  # a forearm this high (its sine up) shows the fist from the fingers, thumb over them...
const FIST_OUT := -0.85                # ...and so does one held out from the body, from this low (not across the body)
const CUFF_BAND := 0.42                # a glove's cuff band: this share of its width down from where it joins
const GLOVE_OVER_SLEEVE := false         # (27.11 trial, the owner: the whole glove over the sleeve, its round cuff seen, nothing hidden)
const HANG_SET := 0.3                 # a set's own hanging hand ("hang") shows from this low: hanging, on the hips (the owner, 28.11)
const HANG_EDGE := 0.8               # a forearm this far down (its sine) shows the hand edge on
var _skin_held: Dictionary = {}  # part name -> true: its drawing was chosen by hand, not by the automatic rule
var _rivets: Array[Node2D] = []
var _framed: Array[Part] = []    # the parts whose drawing is frames


# ----------------------------------------------------------------------------- building

## Builds the puppet. `handle_overrides` adds settings to rig.handles (same shape as in rig.json):
##   "bend": "out" | "front" | "back" | -1 | 1     how the middle joint of an IK chain folds
##   "end_mode": "follow" | "level"                what the end part's angle is relative to
## Arms drawn longer than a person's are shortened to the body's own measure (_arm_keep).
func load_rig(rig_path: String, skin_dir: String, handle_overrides: Dictionary = {}) -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(rig_path))
	if not (parsed is Dictionary and parsed.has("parts")):
		push_error("Puppet: cannot read rig '%s'" % rig_path)
		return false
	_clear()
	rig = parsed
	_cut_forearms.clear()
	if hand_style == "glove":
		for sd: String in ["l", "r"]:
			_bare_wrist(sd, skin_dir)
	_shorten_arms(_arm_keep())
	var defs: Dictionary = rig.get("handles", {})
	for h: String in handle_overrides:
		var def: Dictionary = defs.get(h, {})
		def.merge(handle_overrides[h], true)
		defs[h] = def
	rig["handles"] = defs
	for part_name: String in rig["parts"]:
		_build_part(part_name, skin_dir)
	# The rest stance: how this puppet stands when nothing moves it (arms a little away from the body).
	var stance: Dictionary = rig.get("rest", {})
	for part_name: String in stance:
		if parts.has(part_name):
			parts[part_name].rest_angle = deg_to_rad(stance[part_name])
	for h: String in defs:
		_build_handle(h, defs[h])
	reset_pose()
	return true


## The shared gloves are the ONLY hands: no bit of the hero's own wrist or hand may show between the sleeve and the
## glove. Along the forearm, from the elbow down, where its colour stops being the sleeve's (a pale wrist, a painted
## hand) the forearm is cut off, and the wrist joint goes to the sleeve's end: the glove's cuff goes into it there.
var _cut_forearms: Dictionary = {}     # "forearm_l" -> its image with the bare wrist cut off
const BARE_DIFF := 0.2                 # a colour this far from the sleeve's (RGB, 0..1) is not the sleeve


## The ELBOW: the upper arm's end past the elbow is cut round, a circle a little smaller than the forearm's top
## (the joint's radius) round the joint. The forearm lies over it, so a bent arm shows one round elbow, the
## forearm's; the upper arm's own end (wider) stuck out under it as a second knob (the owner, 05.12).
const ELBOW_KEEP := 0.9                # of the elbow joint's radius: how much of the upper arm's end stays

func _elbow_round(part_name: String, def: Dictionary, image: Image) -> Image:
	var ps: Dictionary = rig["parts"]
	var fa_name := "forearm_" + part_name.right(1)
	if not ps.has(fa_name) or not ps[fa_name].has("joint"):
		return image
	var fj: Dictionary = ps[fa_name]["joint"]
	var elbow: Vector2 = _v2(fj["parent_at"])
	var shoulder: Vector2 = _v2(def["joint"]["at"])
	var axis: Vector2 = elbow - shoulder
	var r: float = float(fj.get("radius", 0.0)) * ELBOW_KEEP
	if axis.length() < 8.0 or r < 4.0:
		return image
	var along: Vector2 = axis.normalized()
	var pad: float = rig.get("pad", 0.0)
	var o := Vector2(float(def["box"][0]) - pad, float(def["box"][1]) - pad)     # the image's (0, 0) on the sheet
	var img: Image = image.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var v: Vector2 = o + Vector2(x + 0.5, y + 0.5) - elbow
			if v.dot(along) <= 0.0:
				continue
			var keep: float = clampf(r - v.length() + 0.5, 0.0, 1.0)
			if keep < 1.0:
				var c: Color = img.get_pixel(x, y)
				c.a *= keep
				img.set_pixel(x, y, c)
	return img


func _bare_wrist(sd: String, skin_dir: String) -> void:
	var ps: Dictionary = rig["parts"]
	var fa_name := "forearm_" + sd
	if not (ps.has(fa_name) and ps.has("hand_" + sd)):
		return
	var img := _load_image(skin_dir.path_join(fa_name + ".png"))
	if img == null:
		return
	img.convert(Image.FORMAT_RGBA8)
	var fa: Dictionary = ps[fa_name]
	var pad: float = rig.get("pad", 0.0)
	var o := Vector2(float(fa["box"][0]) - pad, float(fa["box"][1]) - pad)     # the image's (0, 0) on the sheet
	var top: Vector2 = _v2(fa["joint"]["at"])
	var hj: Dictionary = ps["hand_" + sd]["joint"]
	var wrist: Vector2 = _v2(hj["parent_at"])
	var axis: Vector2 = wrist - top
	var length: float = axis.length()
	if length < 8.0:
		return
	var along: Vector2 = axis / length
	var across := Vector2(-along.y, along.x)
	var steps := 48
	var cols: Array = []                   # the mean colour across the forearm at each step (null: nothing painted)
	for i in steps + 1:
		var c: Variant = _slice_colour(img, top + along * (length * 1.1 * i / steps) - o, across)
		cols.append(c)
	var sleeve := Color(0, 0, 0, 0)
	var n := 0
	for i in range(int(steps * 0.25), int(steps * 0.6)):
		if cols[i] != null:
			sleeve += cols[i]
			n += 1
	if n == 0:
		return
	sleeve /= float(n)
	var end := -1                          # the first step, past the middle, that is no longer the sleeve
	for i in range(int(steps * 0.6), steps + 1):
		var c: Variant = cols[i]
		if c == null:
			break
		var d := Vector3((c as Color).r - sleeve.r, (c as Color).g - sleeve.g, (c as Color).b - sleeve.b).length()
		if d > BARE_DIFF:
			end = i
			break
	if end < 0:
		return
	var cut: float = length * 1.1 * end / steps
	if cut >= length * 1.05:
		return
	# everything past the cut line (across the forearm) goes; the wrist moves to the cut
	for y in img.get_height():
		for x in img.get_width():
			if (Vector2(x, y) + o - top).dot(along) > cut and img.get_pixel(x, y).a > 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	_cut_forearms[fa_name] = img
	var w: Vector2 = top + along * minf(cut, length)
	hj["parent_at"] = [w.x, w.y]


## The mean colour of what is painted on a line across a part at `c` (image px), or null if nothing is.
static func _slice_colour(img: Image, c: Vector2, across: Vector2) -> Variant:
	var sum := Color(0, 0, 0, 0)
	var n := 0
	for k in range(-40, 41):
		var q: Vector2 = c + across * float(k) * 1.5
		var x := int(q.x)
		var y := int(q.y)
		if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
			continue
		var px := img.get_pixel(x, y)
		if px.a > 0.6:
			sum += px
			n += 1
	if n < 4:
		return null
	return sum / float(n)


## Where a person's hands end: arms hanging straight down, the WRIST is at the crotch, a little below the hip joint
## (WRIST_BELOW of the thigh's length), and the fingertips at the middle of the thigh. How much of its drawn arm a hero
## keeps for that (1 = as drawn; never less than ARM_KEEP_MIN). Only ever shorter: a short arm stays as drawn.
const WRIST_BELOW := 0.15
const ARM_KEEP_MIN := 0.6


func _arm_keep() -> float:
	var ps: Dictionary = rig["parts"]
	for n: String in ["upper_arm_r", "forearm_r", "hand_r", "thigh_r", "shin_r"]:
		if not ps.has(n):
			return 1.0
	var at := func(n: String) -> Vector2:                # where a part's joint is on the assembled body (sheet px)
		var v := Vector2.ZERO
		var cur: String = n
		while ps[cur].get("parent") != null:
			var j: Dictionary = ps[cur]["joint"]
			v += _v2(j["parent_at"]) - _v2(ps[ps[cur]["parent"]]["joint"]["at"] if ps[ps[cur]["parent"]].get("parent") != null else ps[ps[cur]["parent"]]["origin"])
			cur = ps[cur]["parent"]
		return v
	var l1: float = (_v2(ps["forearm_r"]["joint"]["parent_at"]) - _v2(ps["upper_arm_r"]["joint"]["at"])).length()
	var l2: float = (_v2(ps["hand_r"]["joint"]["parent_at"]) - _v2(ps["forearm_r"]["joint"]["at"])).length()
	var thigh: float = (_v2(ps["shin_r"]["joint"]["parent_at"]) - _v2(ps["thigh_r"]["joint"]["at"])).length()
	var want: float = (at.call("thigh_r") as Vector2).y + WRIST_BELOW * thigh - (at.call("upper_arm_r") as Vector2).y
	if l1 + l2 <= 1.0 or want <= 0.0:
		return 1.0
	return clampf(want / (l1 + l2), ARM_KEEP_MIN, 1.0)


## A long arm made shorter, no drawing stretched: the elbow slides up the upper arm to `keep` of its length (the
## forearm over it). The WRIST stays: slid up the forearm too, it hid a third of a girl's glove under her sleeve (the
## owner, 17.12: «кисть сильно уходит под руку», a child with grown-up arms on short legs, keep 0.77) - such an arm
## is left a little longer than the rule. (Taking it all from the upper arm chopped a puffed sleeve flat: the elbow's
## round cut, _elbow_round, then went far up into it.)
func _shorten_arms(keep: float) -> void:
	if keep >= 0.999:
		return
	var ps: Dictionary = rig["parts"]
	for sd: String in ["l", "r"]:
		var ua := "upper_arm_" + sd
		var fa := "forearm_" + sd
		if not (ps.has(ua) and ps.has(fa)):
			continue
		var shoulder: Vector2 = _v2(ps[ua]["joint"]["at"])
		var ej: Dictionary = ps[fa]["joint"]
		var e: Vector2 = shoulder + (_v2(ej["parent_at"]) - shoulder) * keep
		ej["parent_at"] = [e.x, e.y]


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_unlink()
	parts.clear()
	chains.clear()
	order.clear()
	_rivets.clear()
	_framed.clear()
	root = null


## Parts and chains point at each other; cut that so they are freed with the puppet.
func _unlink() -> void:
	for p in order:
		p.chain = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_unlink()


func _build_part(part_name: String, skin_dir: String) -> Part:
	if parts.has(part_name):
		return parts[part_name]
	var def: Dictionary = rig["parts"][part_name]
	var p := Part.new()
	p.name = part_name
	p.z = int(def.get("z", 0))
	p.node = Node2D.new()
	p.node.name = part_name
	if def.get("parent") == null:
		root = p
		p.pivot = _v2(def["origin"])
		p.rest = p.pivot
		add_child(p.node)
	else:
		p.parent = _build_part(def["parent"], skin_dir)
		var joint: Dictionary = def["joint"]
		p.pivot = _v2(joint["at"])
		# Where the joint sits in the parent's frame: parent_at seen from the parent's own pivot.
		p.node.position = _v2(joint["parent_at"]) - p.parent.pivot
		p.home = p.node.position
		p.rest = p.parent.rest + p.node.position
		var limits: Array = def.get("limits", [-180.0, 180.0])
		p.lo = deg_to_rad(limits[0])
		p.hi = deg_to_rad(limits[1])
		p.parent.node.add_child(p.node)
	parts[part_name] = p
	order.append(p)

	# The image is the box grown by `pad`, so its pixel (0, 0) is sheet point (box.xy - pad).
	# Shift it so that the sheet point `pivot` lands on the node origin. The box is only the
	# canvas of the image: it may be much larger than the drawing and reach outside the sheet.
	var box: Array = def["box"]
	var pad: float = rig.get("pad", 0.0)
	p.sprite = Sprite2D.new()
	p.sprite.name = "skin"
	p.sprite.centered = false
	p.sprite.position = Vector2(box[0] - pad, box[1] - pad) - p.pivot
	p.sprite.z_index = p.z
	p.sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	p.sprite.self_modulate.a = leather
	p.node.add_child(p.sprite)

	# Secondary motion treats the part as a weight in the middle of what is painted (a uniform
	# rod of length L swings like a point weight at 2/3 L, i.e. 4/3 of the distance to its middle).
	p.painted = Rect2(p.sprite.position, Vector2(box[2] + 2.0 * pad, box[3] + 2.0 * pad))
	p.center = p.painted.get_center()
	var image: Image = _cut_forearms.get(part_name, null)
	if image == null:
		image = _load_image(skin_dir.path_join(part_name + ".png"))
	var simple: bool = hand_style != "" and part_name.begins_with("hand_")
	if image != null and simple and hand_style == "glove" and _glove_hand(p, def, image, part_name):
		return _finish_part(p, false)       # (no wooden pin at the wrist: the glove goes into the sleeve)
	if image != null and simple and hand_style in ["ball", "mitten"]:
		image = _simple_hand(image, -p.sprite.position, part_name)
	elif image != null and simple and hand_style == "stump":
		image = _stump_hand(image, -p.sprite.position)
	elif image != null and simple and hand_style == "none":
		image = Image.create(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)   # (the arm ends at the wrist)
	# hand_style "one": the painted hand as it is, the same drawing in every pose (no palm, fist, edge)
	if image != null and part_name.begins_with("upper_arm_"):
		image = _elbow_round(part_name, def, image)
	if image != null:
		var used := image.get_used_rect()
		p.painted = Rect2(p.sprite.position + Vector2(used.position), used.size)
		if part_name in ["head", "skirt"]:        # (a skirt: its silhouette is where a hand on the hip goes)
			_measure_edges(p, image)
		p.center = p.sprite.position + _paint_center(image)
		image.generate_mipmaps()
		p.sprite.texture = ImageTexture.create_from_image(image)
	if def.has("hat"):
		var hat_image := _load_image(skin_dir.path_join(part_name + ".hat.png"))
		if hat_image != null:
			hat_image.generate_mipmaps()
			p.hat = ImageTexture.create_from_image(hat_image)
	if def.has("face"):
		for layer: String in ["wear", "back"]:
			var extra := _load_image(skin_dir.path_join("%s.%s.png" % [part_name, layer]))
			if extra != null:
				extra.generate_mipmaps()
				p.set(layer, ImageTexture.create_from_image(extra))
	# Second drawings of this part (rig "variants"): an image of its own, pinned by its own point `at`.
	p.skins[""] = {"texture": p.sprite.texture, "position": p.sprite.position}
	var variants: Dictionary = {} if simple else def.get("variants", {})
	for v: String in variants:
		var other := _load_image(skin_dir.path_join("%s.%s.png" % [part_name, v]))
		if other != null:
			other.generate_mipmaps()
			p.skins[v] = {"texture": ImageTexture.create_from_image(other),
				"position": Vector2(-pad, -pad) - _v2(variants[v]["at"])}
	# FRAMES of the first drawing (rig "frames"): <part>.f2.png ... on the same canvas, shown in turn. Not for the
	# head (a face and a mouth are put into it) and not for hands (drawn here by `hand_style`).
	if def.has("frames") and image != null and part_name != "head" and not part_name.begins_with("hand_"):
		_load_frames(p, def["frames"], skin_dir.path_join(part_name), image.get_size())
	return _finish_part(p)


func _load_frames(p: Part, def: Variant, stem: String, size: Vector2i) -> void:
	var sp: Dictionary = Frames.spec(def)
	if sp.is_empty():
		return
	var texs: Array = [p.sprite.texture]
	for k in range(2, int(sp["count"]) + 1):
		var im := _load_image("%s.f%d.png" % [stem, k])
		if im == null or im.get_size() != size:
			# (half a round would look broken: the part stays one drawing)
			push_warning("Puppet: frame %d of '%s' is missing or not the size of the first one" % [k, p.name])
			return
		im.generate_mipmaps()
		texs.append(ImageTexture.create_from_image(im))
	p.frames = texs
	p.fspec = sp
	_framed.append(p)
	_show_frame(p)


func _finish_part(p: Part, pin := true) -> Part:
	p.axis = p.center.angle()
	p.length = maxf(p.center.length() * 4.0 / 3.0, min_pendulum)

	if p.parent != null and pin:
		var rivet := Rivet.new()
		rivet.name = "rivet"
		rivet.radius = rivet_radius
		if pin_style == "peg" and not (p.name in PEG_SKIP):
			# THE SHARED WOODEN PEG on every bend (shoulders, elbows, hips, knees, ankles, the waist), as big as the
			# joint: the same picture on every hero, so the hinge reads at once
			if _peg == null:
				var pim := _load_image(PEG_FILE)
				if pim != null:
					pim.generate_mipmaps()
					_peg = ImageTexture.create_from_image(pim)
			rivet.texture = _peg
			rivet.radius = PEG_K * float(rig.get("joint_radius", 30.0))      # (one size on every bend of a hero)
		elif pin_style == "knot" and p.name != "head":
			rivet.radius = KNOT_K * float(rig.get("joint_radius", 30.0))
			rivet.fill = Color("5a3a22")
			rivet.rim = Color("24160c")
			rivet.always = true
		rivet.z_index = maxi(p.z, p.parent.z)   # on top of both parts it joins, under whatever is in front
		p.node.add_child(rivet)
		_rivets.append(rivet)
	return p


## THE SHARED GLOVES (hand_style "glove", engine/hands/glove, tools/gen_gloves.py): one set of drawings for every
## hero - the back of the hand (the first drawing), "palm", "fist", "point", "edge" (and "fist_side", "fist_palm",
## "thumb", "shake", "pinch" where the set has them) - sized so that the glove is as
## long as the hero's own painted hand. Drawn for the hand on the right of the picture; hand_l is their mirror. The
## hand's helper points follow the gloves: "grip" from the fist (that is what holds), "tip" from the open hand.
## which set (a folder in engine/hands): scene "gloves": "piying_red" ("glove" = the black leather ones)
static var glove_set := "glove"
## The parts' pictures as read from their files (decoded, alpha edges fixed): file -> [modified time, Image]. A player
## builds the heroes anew for every shot (engine/player.gd); _load_image hands each build its own copy.
static var _parts_read: Dictionary = {}
## REAL 3D HANDS instead of the drawn gloves (28.11; hand3d.gd, the open WebXR hand model); TADAM_HANDS_3D=0 turns them off
static var hands_3d := OS.get_environment("TADAM_HANDS_3D") != "0"   # (28.11: the default - the owner: «лучшее что мы пробовали»)
const HAND3D := preload("res://hand3d.gd")
static var _gloves: Dictionary = {}
## PINS on the joints: "dot" = a small drawn disc (rivet_radius); "peg" = the shared wooden peg (engine/hands/peg.png)
## on every bend but the neck (the head sits on its stick) and the wrists (the glove goes into the sleeve)
## "knot" = the small dark knot of a shadow-theatre puppet (the thread that ties the leather pieces), shown always
static var pin_style := "dot"
const KNOT_K := 0.2               # the knot's radius: this share of the joint's
## LEATHER (scene "leather": 0.85): the skin's opacity. Below 1 the pieces are lit through like the dyed leather of a
## shadow theatre: where two overlap at a joint the overlap shows darker, and the screen's light comes through
static var leather := 1.0
const PEG_FILE := "res://hands/peg.png"
const PEG_K := 0.75               # the peg's radius: this share of the joint's
const PEG_SKIP := ["head", "hand_l", "hand_r"]
static var _peg: Texture2D = null
static var _glove_meta: Dictionary = {}
const GLOVE_FIT := 0.78           # the cuff's width: this share of the sleeve's at the wrist
const GLOVE_CENTRE := true          # a glove hangs from the middle of its sleeve's end (not the painted hand's place)
const HAND_OF_FOREARM := 1.05    # a 3D hand at most this long for its forearm (model metres vs puppet px, set by eye 28.11: the stout chief -17%, the lean detective -7%)
const GLOVE_SIZE := 0.85           # every glove this much smaller than the sleeve rule gives (the soft set's fat cuff)
const GLOVE_LEN := 1.75           # the glove's length (wrist to fingertips): at most this many sleeve widths


## How wide the forearm (the sleeve) is just above the wrist, sheet px; 0 when it cannot be measured.
func _width_at_wrist(p: Part) -> float:
	if p.parent == null or p.parent.sprite.texture == null:
		return 0.0
	var im: Image = p.parent.sprite.texture.get_image()
	if im == null:
		return 0.0
	var r: float = float(rig["parts"][p.name]["joint"].get("radius", 20.0))
	var w: Vector2 = p.node.position - p.parent.sprite.position - Vector2(0.0, 0.6 * r)
	var y := clampi(int(w.y), 0, im.get_height() - 1)
	var x0 := clampi(int(w.x), 0, im.get_width() - 1)
	if im.get_pixel(x0, y).a < 0.5:
		return 0.0
	var lo := x0
	while lo > 0 and im.get_pixel(lo - 1, y).a >= 0.5:
		lo -= 1
	var hi := x0
	while hi < im.get_width() - 1 and im.get_pixel(hi + 1, y).a >= 0.5:
		hi += 1
	return float(hi - lo + 1)


## A real 3D hand on the wrist (hand3d.gd): sized by the sleeve like the gloves, hung from the middle of the sleeve's
## end, under the forearm; every look is a pose of the same model (no drawings).
func _hand_3d(p: Part, part_name: String, own: Image = null) -> bool:
	var sleeve := _width_at_wrist(p)
	if sleeve <= 4.0:
		sleeve = 40.0
	if GLOVE_CENTRE:
		var dx := _sleeve_middle_dx(p)
		p.home.x += dx
		p.node.position.x += dx
	var k: float = GLOVE_FIT * sleeve / (HAND3D.WRIST_W * HAND3D.PPM) * GLOVE_SIZE
	# and never longer than HAND_OF_FOREARM of the forearm (the owner, 28.11: a short stout hero with wide sleeves
	# got long fingers down to his knees)
	var fore: float = (p.node.position as Vector2).length()
	if p.parent != null and fore > 1.0:
		var k_len: float = HAND_OF_FOREARM * fore / (0.18 * HAND3D.PPM)
		if OS.get_environment("TADAM_HAND_DEBUG") == "1":
			print("HAND3D %s sleeve k=%.3f length k=%.3f fore=%.0f" % [part_name, k, k_len, fore])
		k = minf(k, k_len)
	# hand_r is on the right of the picture: the hero's LEFT hand (it faces us)
	var h = HAND3D.new(part_name.ends_with("_r"), k)
	var tint: Variant = _glove_tint(p, own)          # (the gloves' colour: rig.json "gloves_colour")
	if tint != null:
		h.set_colour(tint)
	p.node.add_child(h)
	p.h3d = h
	if p.parent != null:
		p.z = p.parent.z - 1
		p.sprite.z_index = p.z
	var tex: Texture2D = h.texture()
	var pos: Vector2 = -h.wrist_px()
	p.skins.clear()
	for look: String in HAND3D.LOOKS:
		p.skins[look] = {"texture": tex, "position": pos}
	p.skin = ""
	p.sprite.texture = tex
	p.sprite.position = pos
	# holding a thing, the hand is hidden and only this oval of the glove peeps from under the sleeve, the thing over
	# it (the owner, 30.11, liked it over any fist round the thing): a quarter wider than the wrist, a bit flatter
	var rx: float = 0.5 * HAND3D.WRIST_W * HAND3D.PPM * k * 1.25
	var ry: float = rx * 0.85
	p.knob_y = ry * 1.5
	var pts := PackedVector2Array()
	for i in 32:
		var a := TAU * float(i) / 32.0
		pts.append(Vector2(cos(a) * rx, p.knob_y + sin(a) * ry))
	p.knob = Polygon2D.new()
	p.knob.name = "knob"
	p.knob.polygon = pts
	p.knob.color = Color(0.17, 0.17, 0.19) if tint == null else (tint as Color).darkened(0.15)   # the glove as the 3D hand reads on screen
	p.knob.antialiased = true
	p.knob.z_index = p.z
	p.knob.visible = false
	p.node.add_child(p.knob)
	# the helper points: what holds (the middle of the palm) and the fingertips
	var palm_y: float = 0.09 * HAND3D.PPM * k
	var tip_y: float = 0.18 * HAND3D.PPM * k
	# the hand's own box and weight, about the wrist (the picture is a square around the wrist, room for a hand
	# turned any way: its middle is the wrist, and the dots, the swing and the floor took the wrist for the hand)
	p.painted = Rect2(Vector2(-0.09, -0.016) * HAND3D.PPM * k, Vector2(0.18, 0.22) * HAND3D.PPM * k)
	p.center = Vector2(0.0, palm_y)
	rig["parts"][part_name]["grip"] = [p.pivot.x, p.pivot.y + palm_y]
	rig["parts"][part_name]["tip"] = [p.pivot.x, p.pivot.y + tip_y]
	return true


## How far the middle of the sleeve, just above the wrist, is from the wrist across the forearm (sheet px, + to the
## right of the forearm's image); 0 when it cannot be measured. A glove hangs from the MIDDLE of the sleeve's end,
## not from where the painted hand was (often its inner edge: the owner, 28.11 - «руки заткнуты за пояс»).
func _sleeve_middle_dx(p: Part) -> float:
	if p.parent == null or p.parent.sprite.texture == null:
		return 0.0
	var im: Image = p.parent.sprite.texture.get_image()
	if im == null:
		return 0.0
	var r: float = float(rig["parts"][p.name]["joint"].get("radius", 20.0))
	var w: Vector2 = p.node.position - p.parent.sprite.position - Vector2(0.0, 0.6 * r)
	var y := clampi(int(w.y), 0, im.get_height() - 1)
	var x0 := clampi(int(w.x), 0, im.get_width() - 1)
	if im.get_pixel(x0, y).a < 0.5:
		return 0.0
	var lo := x0
	while lo > 0 and im.get_pixel(lo - 1, y).a >= 0.5:
		lo -= 1
	var hi := x0
	while hi < im.get_width() - 1 and im.get_pixel(hi + 1, y).a >= 0.5:
		hi += 1
	return (float(lo + hi) * 0.5) - float(x0)


## THE GLOVES' COLOUR, the hero's own choice (the owner, 17.12: «как цвет кожи или как текстуры руки или черный"):
## rig.json "gloves_colour": "black" (as drawn, the default) | "skin" (the colour of the hero's own painted hand) |
## "sleeve" (the colour of the forearm just above the wrist: fur, a sleeve, a bare arm). The glove keeps its own
## shading and outline, only its colour changes (_tint_glove).
func _glove_tint(p: Part, own: Image) -> Variant:
	var mode := str(rig.get("gloves_colour", "black"))
	if mode == "skin" and own != null:
		return _mean_colour(own, Rect2i(), 0.3)
	if mode == "sleeve" and p.parent != null and p.parent.sprite.texture != null:
		var im: Image = p.parent.sprite.texture.get_image()
		if im == null:
			return null
		var r: float = float(rig["parts"][p.name]["joint"].get("radius", 20.0))
		var w: Vector2 = p.node.position - p.parent.sprite.position      # the wrist in the forearm's image
		return _mean_colour(im, Rect2i(int(w.x - 2.0 * r), int(w.y - 4.0 * r), int(4.0 * r), int(4.0 * r)), 0.12)
	return null


## The mean colour of what is painted (alpha over 0.6, lighter than `min_lum`: not the ink outline) in `box` of the
## image (the whole image when the box is empty); null when too little is there.
static func _mean_colour(img: Image, box: Rect2i, min_lum: float) -> Variant:
	var im := img
	if im.is_compressed():
		im = img.duplicate()
		im.decompress()
	var r := Rect2i(Vector2i.ZERO, im.get_size())
	if box.size.x > 0 and box.size.y > 0:
		r = r.intersection(box)
	var sum := Color(0, 0, 0, 0)
	var n := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := im.get_pixel(x, y)
			if c.a > 0.6 and c.get_luminance() >= min_lum:
				sum += c
				n += 1
	if n < 10:
		return null
	var m: Color = sum / float(n)
	m.a = 1.0
	return m


## A glove drawing in another colour: its lightness, measured against its own fill (the median) and its outline (the
## darkest), becomes the colour's - the fill is the colour, the outline a dark shade of it, a highlight lighter.
static func _tint_glove(im: Image, c: Color) -> void:
	im.convert(Image.FORMAT_RGBA8)
	var ls := PackedFloat32Array()
	for y in im.get_height():
		for x in im.get_width():
			var px := im.get_pixel(x, y)
			if px.a > 0.5:
				ls.append(px.get_luminance())
	if ls.size() < 10:
		return
	ls.sort()
	var lo: float = ls[int(ls.size() * 0.03)]
	var fill: float = ls[int(ls.size() * 0.5)]
	var span: float = maxf(fill - lo, 0.02)
	var ink := Color(c.r * 0.22, c.g * 0.22, c.b * 0.22)
	for y in im.get_height():
		for x in im.get_width():
			var px := im.get_pixel(x, y)
			if px.a <= 0.0:
				continue
			var f: float = (px.get_luminance() - lo) / span
			var out: Color = ink.lerp(c, clampf(f, 0.0, 1.0)) if f < 1.0 else c.lerp(Color.WHITE, clampf((f - 1.0) * 0.5, 0.0, 0.45))
			out.a = px.a
			im.set_pixel(x, y, out)


func _glove_hand(p: Part, def: Dictionary, own: Image, part_name: String) -> bool:
	if hands_3d:
		return _hand_3d(p, part_name, own)
	if _gloves.is_empty():
		var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://hands".path_join(glove_set).path_join("hands.json")))
		if not (meta is Dictionary):
			return false
		_glove_meta = meta
		for look: String in meta:
			var im := _load_image("res://hands".path_join(glove_set).path_join(look + ".png"))
			if im != null:
				_gloves[look] = {"image": im, "at": _v2(meta[look]["at"]), "grip": _v2(meta[look]["grip"]), "tip": _v2(meta[look]["tip"]),
					"scale": float(meta[look].get("scale", 1.0))}     # (a drawing that reads longer than it is: the hand edge on)
	if not _gloves.has("back"):
		return false
	# the hero's own hand: from the wrist to the fingertips (the rig's "tip", or the painted hand's lowest point)
	var used := own.get_used_rect()
	var own_len: float = (_v2(def["tip"]) - p.pivot).length() if def.has("tip") else float(used.end.y) + p.sprite.position.y
	var back: Dictionary = _gloves["back"]
	var k: float = maxf(own_len, 10.0) / maxf((back["tip"] as Vector2).y - (back["at"] as Vector2).y, 1.0)
	# better: the cuff as wide as the sleeve (or the bare arm) at the wrist, so that it goes INTO it
	var sleeve := _width_at_wrist(p)
	if sleeve > 4.0 and GLOVE_CENTRE:
		var dx := _sleeve_middle_dx(p)
		p.home.x += dx
		p.node.position.x += dx
	if sleeve > 4.0:
		k = GLOVE_FIT * sleeve / float(_glove_meta["back"]["cuff"])
		# ...but never longer than GLOVE_LEN sleeve widths, wrist to fingertips: a set drawn with long fingers is made
		# smaller as a whole (the cuff then goes deeper into the sleeve) - long hands read as a monkey's
		var glove_len: float = (back["tip"] as Vector2).y - (back["at"] as Vector2).y
		k = minf(k, GLOVE_LEN * sleeve / maxf(glove_len, 1.0))
	# the set's own size on every hero (the soft gloves read big: the owner, 27.11)
	k *= GLOVE_SIZE
	# the sleeve comes down OVER the cuff: the hand under its forearm (still over the body)
	if p.parent != null:
		p.z = p.parent.z - 1
		p.sprite.z_index = p.z
	var mirror: bool = part_name.ends_with("_l")
	var tint: Variant = _glove_tint(p, own)
	p.skins.clear()
	for look: String in _gloves:
		var g: Dictionary = _gloves[look]
		var kl: float = k * float(g.get("scale", 1.0))
		var im: Image = (g["image"] as Image).duplicate()
		im.resize(maxi(int(im.get_width() * kl), 2), maxi(int(im.get_height() * kl), 2), Image.INTERPOLATE_LANCZOS)
		if tint != null:
			_tint_glove(im, tint)
		var at: Vector2 = g["at"]
		if mirror:
			im.flip_x()
			at.x = float((g["image"] as Image).get_width()) - at.x
		# the cuff goes into the sleeve, the hand stays in front of it: a sleeve's end never cuts a thumb or a finger
		# (the hand bent in the wrist swings past the sleeve's edge). Split under the cuff's band.
		var cut_y: int = 1 if GLOVE_OVER_SLEEVE else clampi(int((at.y + CUFF_BAND * float(_glove_meta[look].get("cuff", 160.0))) * kl), 1, im.get_height() - 1)
		var low := im.duplicate() as Image
		low.fill_rect(Rect2i(0, 0, im.get_width(), cut_y), Color(0, 0, 0, 0))
		im.fill_rect(Rect2i(0, cut_y, im.get_width(), im.get_height() - cut_y), Color(0, 0, 0, 0))
		im.generate_mipmaps()
		low.generate_mipmaps()
		var skin := "" if look == "back" else look
		p.skins[skin] = {"texture": ImageTexture.create_from_image(im), "over": ImageTexture.create_from_image(low), "position": -at * kl}
		if look == "back":
			p.sprite.texture = p.skins[""]["texture"]
			p.sprite.position = p.skins[""]["position"]
			if p.over == null:
				p.over = Sprite2D.new()
				p.over.name = "over"
				p.over.centered = false
				p.over.texture_filter = p.sprite.texture_filter
				p.over.self_modulate = p.sprite.self_modulate
				p.node.add_child(p.over)
			p.over.z_index = p.parent.z + 1 if p.parent != null else p.z + 1
			p.over.texture = p.skins[""]["over"]
			p.over.position = p.sprite.position
			var u := im.get_used_rect()
			p.painted = Rect2(p.sprite.position + Vector2(u.position), u.size)
			p.center = p.sprite.position + _paint_center(im)
	# the helper points in the rig follow the gloves (sheet px: from the joint)
	for key: String in ["grip", "tip"]:
		var held: String = "fist_side" if _gloves.has("fist_side") else "fist"     # (what a hand holds with)
		var g: Dictionary = _gloves[held if key == "grip" and _gloves.has(held) else "back"]
		var off: Vector2 = ((g[key] as Vector2) - (g["at"] as Vector2)) * k * float(g.get("scale", 1.0))
		if mirror:
			off.x = -off.x
		rig["parts"][part_name][key] = [p.pivot.x + off.x, p.pivot.y + off.y]
	return true


## Reads a part image from a file on disk or from inside the app. Inside the app the same PNG is stored as
## "<name>.png.bin", so that Godot does not convert it on export (see tools/bundle_puppets.py).
func _load_image(path: String) -> Image:
	var file := path if FileAccess.file_exists(path) else path + ".bin"
	if not FileAccess.file_exists(file):
		push_warning("Puppet: no image '%s'" % path)
		return null
	# (read once a run: a player builds every hero anew for every shot; each build gets a copy, it may paint on it)
	file = file.simplify_path()
	var when := FileAccess.get_modified_time(file)
	var have: Variant = _parts_read.get(file)
	if have is Array and int(have[0]) == when:
		return (have[1] as Image).duplicate() as Image
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes(file)) != OK or image.is_empty():
		return null
	image.convert(Image.FORMAT_RGBA8)
	image.fix_alpha_edges()      # no dark fringe when the part is rotated or scaled
	_parts_read[file] = [when, image.duplicate()]
	return image


## Middle of the painted pixels (alpha-weighted), in image pixels. Measured on a copy shrunk
## 8 times: plenty for a weight estimate and only a few thousand pixels to visit.
## The silhouette of a part row by row: where a hand at the side of the head should be.
static func _measure_edges(p: Part, image: Image) -> void:
	var im := image.duplicate() as Image
	im.convert(Image.FORMAT_RGBA8)
	var w := im.get_width()
	var h := im.get_height()
	var data := im.get_data()
	p.edge_l.resize(h)
	p.edge_r.resize(h)
	for y in h:
		var row := y * w * 4
		var l := -1
		var r := -1
		for x in w:
			if data[row + x * 4 + 3] > 128:
				l = x
				break
		for x in range(w - 1, -1, -1):
			if data[row + x * 4 + 3] > 128:
				r = x
				break
		p.edge_l[y] = p.sprite.position.x + (l if l >= 0 else w * 0.5)
		p.edge_r[y] = p.sprite.position.x + (r if r >= 0 else w * 0.5)


static func _paint_center(image: Image) -> Vector2:
	var small: Image = image.duplicate()
	var k := 1.0
	while k < 8.0 and mini(small.get_width(), small.get_height()) >= 16:
		small.shrink_x2()
		k *= 2.0
	var sum := Vector2.ZERO
	var weight := 0.0
	for y in small.get_height():
		for x in small.get_width():
			var a: float = small.get_pixel(x, y).a
			sum += Vector2(x + 0.5, y + 0.5) * a
			weight += a
	if weight <= 0.0:
		return Vector2(image.get_size()) * 0.5
	return sum / weight * k


func _build_handle(handle: String, def: Dictionary) -> void:
	if not def.has("ik"):
		var p: Part = parts.get(def.get("part", ""))
		if p != null and p != root:
			p.idle = 1.0 if p.parent == root else -0.6   # the upper part sways back a little
		return
	var bones: Array = def["ik"]
	var c := Chain.new()
	c.a = parts.get(bones[0])
	c.b = parts.get(bones[1]) if bones.size() == 2 else null
	c.end = parts.get(def.get("end", ""))
	if c.a == null or c.b == null or c.end == null or c.b.parent != c.a or c.end.parent != c.b:
		push_error("Puppet: handle '%s' is not a chain of two bones and an end part" % handle)
		return
	# A child node's position is its joint in the parent's frame, i.e. the bone vector.
	c.l1 = c.b.node.position.length()
	c.dir1 = c.b.node.position.angle()
	c.l2 = c.end.node.position.length()
	c.dir2 = c.end.node.position.angle()
	if c.l1 < 1.0 or c.l2 < 1.0:
		push_error("Puppet: handle '%s' has a bone of zero length" % handle)
		return
	var bend: Variant = def.get("bend", "out")
	if bend is String:
		c.bend_mode = bend
	else:
		c.bend_mode = "fixed"
		c.side = signf(float(bend))
	# "out": the middle joint hangs down like on a real rod puppet, leaning a little (10 deg)
	# away from the body's middle line - so an arm folded along the body puts its elbow outward.
	# Where the middle joint belongs: OUTWARD from the body, a little down. An elbow or a knee that folds
	# inward, across the body, is the one thing a limb never does.
	# ARMS (a chain whose root is above the body's root): the ray an elbow changes sides on goes out from the shoulder
	# and steeply DOWN (67 degrees under the level). A hand above it has its elbow under the shoulder-to-hand line,
	# hanging, as an arm does: held out, spread low, raised. Only an arm hanging almost straight down (at rest) has
	# its elbow on the outer side, and it gets there while nearly straight, unseen. (It used to be 17 degrees under
	# the level: every hand held out and a little down had its elbow ABOVE it, the forearm hanging from it: an arm
	# turned inside out.) The other edge of that zone is far inside above the head (IK.side_wedge).
	# LEGS keep the old line: a knee belongs outward.
	c.arm = c.a.rest.y < root.rest.y
	c.pole = Vector2(-1.0 if c.a.rest.x < root.rest.x else 1.0, POLE_DOWN if c.arm else 0.3)
	c.end_mode = def.get("end_mode", "follow")
	for i in 3:
		var p: Part = [c.a, c.b, c.end][i]
		p.chain = c
		p.slot = i
	chains[handle] = c


static func _v2(a: Array) -> Vector2:
	return Vector2(a[0], a[1])


# ----------------------------------------------------------------------------- pose (FK)

## Forward kinematics: sets one joint angle directly, clamped to the part's limits.
## (A held IK chain or a spring goal takes over again on the next step.)
func set_angle(part: String, degrees: float) -> void:
	var p: Part = parts.get(part)
	if p == null:
		return
	if p == root:
		body_lean = deg_to_rad(degrees)
	p.angle = clampf(deg_to_rad(degrees), p.lo, p.hi)
	p.goal = p.angle
	p.vel = 0.0
	_pose(false)


func get_angle(part: String) -> float:
	var p: Part = parts.get(part)
	return rad_to_deg(p.angle) if p != null else 0.0


## Rest pose: all joint angles 0, the body at the rig's origin, every target on its rest point.
func reset_pose() -> void:
	steps = 0
	_idle_mix = 0.0
	body_pos = root.pivot
	body_lean = 0.0
	for p in order:
		p.angle = p.rest_angle
		p.vel = 0.0
		p.goal = p.rest_angle
	_pose(true)
	for c: Chain in chains.values():
		c.target = c.end.xf.origin          # where the end joint is in the rest stance
		c.end_angle = 0.0
		c.grab = 1.0
		c.side = _pick_side(c, c.end.xf.origin - c.a.xf.origin, Transform2D.IDENTITY)
		c.bend = c.side


## Pushes the angles to the nodes and refreshes the puppet-space transforms.
## `still` also forgets the motion history, so a teleport does not throw the limbs.
func _pose(still: bool) -> void:
	root.angle = body_lean
	for p in order:
		var par := p.parent
		if par == null:
			p.node.position = body_pos
			p.rot = p.angle
			p.xf = Transform2D(p.angle, body_pos)
		else:
			p.rot = par.rot + p.angle
			p.xf = par.xf * Transform2D(p.angle, p.node.position)
			if still:
				p.p1 = par.xf * p.node.position
				p.p2 = p.p1
				p.r1 = par.rot
				p.r2 = par.rot
		p.node.rotation = p.angle


# ----------------------------------------------------------------------------- handles

## "body", "angle" or "ik"; "" if the rig has no such handle.
func handle_kind(handle: String) -> String:
	if chains.has(handle):
		return "ik"
	var def: Dictionary = rig.get("handles", {}).get(handle, {})
	var p: Part = parts.get(def.get("part", ""))
	if p == null:
		return ""
	return "body" if p == root else "angle"


## Body handle: world position of the root joint and the lean of the root part.
func set_body(global_pos: Vector2, lean_degrees: float) -> void:
	body_pos = to_local(global_pos)
	body_lean = deg_to_rad(lean_degrees)


func body_position() -> Vector2:
	return to_global(body_pos)


## Angle handle (chest, head): the part follows this angle on its spring.
func set_handle_angle(handle: String, degrees: float) -> void:
	var p := _handle_part(handle)
	if p != null:
		p.goal = clampf(deg_to_rad(degrees), p.lo, p.hi)


func get_handle_angle(handle: String) -> float:
	var p := _handle_part(handle)
	return rad_to_deg(p.goal) if p != null else 0.0


## Angle handle, the other way round: the angle at which the part points at a world position.
func angle_toward(handle: String, global_pos: Vector2) -> float:
	var p := _handle_part(handle)
	if p == null or p.parent == null:
		return 0.0
	var dir: float = (global_pos - p.node.global_position).angle()
	return rad_to_deg(wrapf(dir - p.axis - p.parent.node.global_rotation, -PI, PI))


## IK handle: a world target for the END part's joint (wrist, ankle). Catches a free chain.
func set_target(handle: String, global_pos: Vector2) -> void:
	var c: Chain = chains.get(handle)
	if c == null:
		return
	if c.free:
		_catch(c)
	c.target = to_local(global_pos)


## Free = not solved by IK: the chain hangs and swings. Un-freeing holds it where it is now.
func set_free(handle: String, free: bool) -> void:
	var c: Chain = chains.get(handle)
	if c == null or c.free == free:
		return
	if free:
		c.free = true
	else:
		_catch(c)
		c.target = c.end.xf.origin


## A free chain becomes held: ease into the IK pose and keep the middle joint on the side
## it happens to hang on.
func _catch(c: Chain) -> void:
	c.free = false
	c.grab = 0.0
	var bend_now: float = c.b.angle + c.dir2 - c.dir1
	if absf(bend_now) > 0.2:
		c.side = signf(bend_now)
		c.bend = c.side


func is_free(handle: String) -> bool:
	var c: Chain = chains.get(handle)
	return c == null or c.free


## Angle of the end part (hand, foot) in degrees: relative to bone 2 in "follow" mode,
## relative to the stage in "level" mode (0 = as in the rest pose, i.e. a foot flat on the floor).
func set_end_angle(handle: String, degrees: float) -> void:
	var c: Chain = chains.get(handle)
	if c != null:
		c.end_angle = deg_to_rad(degrees)


## Overrides how a chain folds: "out", "front", "back", or a fixed sign -1 / +1.
## A fixed sign is obeyed at once (the joint swings over through straight, wherever the limb is).
func set_bend(handle: String, bend: Variant) -> void:
	var c: Chain = chains.get(handle)
	if c == null:
		return
	if bend is String:
		c.bend_mode = bend
	else:
		c.bend_mode = "fixed"
		c.side = signf(float(bend))


## Where a handle is right now, in world coords: the root joint, the centre of an angle part,
## or the end part's joint of a chain (the actual one, not the target).
func handle_position(handle: String) -> Vector2:
	var c: Chain = chains.get(handle)
	if c != null:
		return c.end.node.global_position
	var p := _handle_part(handle)
	if p == null:
		return global_position
	return p.node.global_position if p == root else p.node.to_global(p.center)


func target_position(handle: String) -> Vector2:
	var c: Chain = chains.get(handle)
	return to_global(c.target) if c != null else handle_position(handle)


## World position of a part's joint with its parent.
func joint_position(part: String) -> Vector2:
	var p: Part = parts.get(part)
	return p.node.global_position if p != null else global_position


## World position of a helper point of a part: "grip", "tip", "sole", "face.center"...
func point(part: String, key: String) -> Vector2:
	var p: Part = parts.get(part)
	return p.node.to_global(point_offset(part, key)) if p != null else global_position


## The same helper point seen from the part's own joint, in sheet px, for the part at angle 0.
func point_offset(part: String, key: String) -> Vector2:
	var p: Part = parts.get(part)
	if p == null:
		return Vector2.ZERO
	var value: Variant = rig["parts"][part]
	for k in key.split("."):
		value = value.get(k) if value is Dictionary else null
	return _v2(value) - p.pivot if value is Array else Vector2.ZERO


## What is actually painted, as a rectangle in puppet space for the REST pose. Use it (not the
## boxes of the rig, which are only canvases) to frame the puppet.
func painted_rect() -> Rect2:
	var rect := Rect2(root.rest, Vector2.ZERO)
	for p in order:
		rect = rect.merge(Rect2(p.rest + p.painted.position, p.painted.size))
	return rect


func set_rivets_visible(on: bool) -> void:
	for r in _rivets:
		r.visible = on or r.get("texture") != null or r.get("always")   # (pegs and knots are part of the look)


func _handle_part(handle: String) -> Part:
	var def: Dictionary = rig.get("handles", {}).get(handle, {})
	return parts.get(def.get("part", ""))


# ----------------------------------------------------------------------------- simulation

func _physics_process(_delta: float) -> void:
	if auto_step:
		step()


## One fixed step of 1/60 s: body -> every joint, parents first.
func step() -> void:
	if root == null:
		return
	steps += 1
	# Idle layer: a breath lifts the body a little and sways the angle-handle parts.
	_idle_mix = move_toward(_idle_mix, idle_gain if idle_enabled else 0.0, DT / 0.5)
	var phase: float = TAU * steps * DT / idle_period
	var breath: float = _idle_mix * 0.5 * (1.0 - cos(phase))
	var sway: float = _idle_mix * deg_to_rad(idle_angle) * sin(phase)

	var pos := body_pos + Vector2(0.0, -idle_rise * breath)
	root.angle = body_lean
	root.rot = body_lean
	root.xf = Transform2D(body_lean, pos)
	root.node.position = pos
	root.node.rotation = body_lean
	for i in range(1, order.size()):
		_step_part(order[i], sway)
	_auto_skins()
	for hp: Part in parts.values():
		if hp.h3d != null:
			hp.h3d.set_screen_rot(hp.node.global_rotation)
	for p: Part in _framed:
		p.ftime += DT * p.fspeed
		_show_frame(p)


## A hand with no fingers, in the painted hand's own colour (`hand_style`): it hangs from the wrist `wrist` (image
## px) the way the painted hand did, as wide as it was.
func _simple_hand(src: Image, wrist: Vector2, part_name: String) -> Image:
	src.convert(Image.FORMAT_RGBA8)
	var used := src.get_used_rect()
	var cols: Array = []
	for y in range(used.position.y, used.end.y, 2):
		for x in range(used.position.x, used.end.x, 2):
			var c := src.get_pixel(x, y)
			if c.a > 0.9:
				cols.append(c)
	if cols.is_empty():
		return src
	# the median colour, channel by channel (the ink of the outline and the highlights do not count)
	var med := Color(0, 0, 0, 1)
	for ch in 3:
		var vals: Array = cols.map(func(c: Color) -> float: return c[ch])
		vals.sort()
		med[ch] = vals[vals.size() / 2]
	var mid: Vector2 = Vector2(used.get_center())
	var d: Vector2 = (mid - wrist).normalized() if mid.distance_to(wrist) > 1.0 else Vector2(0, 1)
	var long: float = maxf(used.size.x, used.size.y)
	var wide: float = minf(used.size.x, used.size.y)
	var out := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	var side: float = 1.0 if part_name.ends_with("l") else -1.0       # the thumb towards the body (seen from the front)
	var n := Vector2(-d.y, d.x) * side
	for y in src.get_height():
		for x in src.get_width():
			var q := Vector2(x + 0.5, y + 0.5)
			var dist: float
			if hand_style == "mitten":
				var r: float = wide * 0.46
				var a: Vector2 = wrist + d * r * 0.8
				var b: Vector2 = wrist + d * maxf(long * 0.72 - r, r * 0.9)
				var t: float = clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 1e-6), 0.0, 1.0)
				dist = q.distance_to(a + (b - a) * t) - r
				var thumb: Vector2 = wrist + d * r * 1.1 + n * r * 0.95
				dist = minf(dist, q.distance_to(thumb) - r * 0.42)
			else:
				var rb: float = wide * 0.5
				dist = q.distance_to(wrist + d * rb * 0.9) - rb
			var alpha: float = clampf(0.5 - dist, 0.0, 1.0)
			if alpha > 0.0:
				out.set_pixel(x, y, Color(med.r, med.g, med.b, alpha))
	return out


## A STUMP: the top of the hero's own painted hand, from the wrist about a third of its length, the end rounded off.
## Its colours, texture and ink stay the hero's; no fingers. (A sleeve with nothing out of it, where the painted
## forearm is all sleeve, gets its wrist this way too.)
func _stump_hand(src: Image, wrist: Vector2) -> Image:
	src.convert(Image.FORMAT_RGBA8)
	var used := src.get_used_rect()
	var mid: Vector2 = Vector2(used.get_center())
	var d: Vector2 = (mid - wrist).normalized() if mid.distance_to(wrist) > 1.0 else Vector2(0, 1)
	var long: float = maxf(used.size.x, used.size.y)
	var wide: float = minf(used.size.x, used.size.y)
	var r: float = wide * 0.42
	var cut: float = maxf(long * 0.3, r * 1.35)
	var cap: Vector2 = wrist + d * (cut - r)
	var out := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	for y in src.get_height():
		for x in src.get_width():
			var c := src.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var q := Vector2(x + 0.5, y + 0.5)
			var along: float = (q - wrist).dot(d)
			var keep := 1.0
			if along > cut - r:
				keep = clampf(r + 0.5 - q.distance_to(cap), 0.0, 1.0)     # the rounded end
			if keep > 0.0:
				out.set_pixel(x, y, Color(c.r, c.g, c.b, c.a * keep))
	return out


## Shows the drawing `variant` of a part ("" = the first one). With `hold` the automatic choice leaves it alone
## until set_skin(part, "", false) or release_skin(part).
func set_skin(part: String, variant: String, hold := true) -> void:
	var p: Part = parts.get(part)
	if p == null or not p.skins.has(variant):
		return
	if hold:
		_skin_held[part] = true
		if variant == "fist" and p.skins.has("fist_palm"):
			_fist_turns[part] = "fist"
		else:
			_fist_turns.erase(part)
	_show_skin(p, variant)
	_turn_one(part)          # (a turning fist turns at once, before the frame is drawn: not the pose's side for a frame)


func _show_skin(p: Part, variant: String) -> void:
	if p.skin != variant:
		p.skin = variant
		if p.h3d != null:
			# the pinky edge is the hand SEEN FROM BEHIND (palm to the thigh); seen from the front it is a hand turned
			# inside out (the owner, 28.11): there the thumb edge
			var v3: String = "edge" if variant == "edge_back" and rig.get("view", "front") != "back" else variant
			p.h3d.set_pose(v3)
		p.sprite.texture = p.skins[variant]["texture"]
		p.sprite.position = p.skins[variant]["position"]
		if p.over != null:
			p.over.texture = p.skins[variant].get("over", null)
		_apply_squeeze(p)


## Squeezes a part's drawing across (1 = as drawn), about its joint: a flat hand at 0.4 of its width reads as a
## hand turned edge on (clapping, pressed to the side of a box). No drawing of its own is needed.
## Moves a part's joint on its parent (puppet px, in the parent's frame): a shoulder raised in a shrug, the head
## drawn into the collar or stretched up. Zero puts it back where it is drawn.
func set_shift(part: String, v: Vector2) -> void:
	if parts.has(part):
		(parts[part] as Part).shift = v


func set_squeeze(part: String, k: float) -> void:
	var p: Part = parts.get(part)
	if p == null or is_equal_approx(p.squeeze, k):
		return
	p.squeeze = k
	_apply_squeeze(p)


func _apply_squeeze(p: Part) -> void:
	p.sprite.scale.x = p.squeeze
	p.sprite.position.x = (p.skins[p.skin]["position"] as Vector2).x * p.squeeze
	if p.over != null:
		p.over.scale.x = p.squeeze
		p.over.position = Vector2(p.sprite.position.x, (p.skins[p.skin]["position"] as Vector2).y)


## The drawing of a hand holding something: the fist seen from the thumb, round the handle (a set without it:
## the fist with the knuckles to us).
func grip_skin(part: String) -> String:
	var p: Part = parts.get(part)
	return "fist_side" if p != null and p.skins.has("fist_side") else "fist"


## Which fist drawing a fist of `base` shows with its forearm `fup` high (sine up), `out` from the body or not; the
## borders lean toward what is shown now (`cur`), so it does not flicker.
static func _fist_want(base: String, fup: float, out: bool, cur: String, high := true) -> String:
	var up: bool = fup > (FIST_UP - 0.12 if cur == "fist_palm" else FIST_UP)
	var outward: bool = out and fup > (FIST_OUT - 0.06 if cur == "fist_palm" else FIST_OUT)
	var across: bool = not out and fup > (-0.75 if cur == "fist" else -0.65)
	match base:
		"fist":
			# a fist brought up IN FRONT of the body (to the chin, the chest: the forearm up, the hand toward the
			# middle) keeps its knuckles to us - it flipped as it was raised higher (the owner, 05.12: «он не должен
			# переворачиваться»). The fingers' side only out from the body, or with the arm raised over the shoulder.
			return "fist_palm" if (up and (out or high)) or outward else "fist"
		"fist_side":     # (the forearm up with the elbow low - «сдаюсь», at the shoulders: the back of the fist to us)
			return ("fist_palm" if high else "fist") if up else ("fist" if across else "fist_side")
		"fist_palm":    # (a hanging arm cannot show the fingers' side of its fist - «как вены показывают», the owner,
						# 28.11: it hangs thumb forward, from the side)
			if not out and fup < 0.0 and fup > -0.9:
				return "fist"           # (on the hip, the forearm down and in: the knuckles - the owner, 28.11: «100% не вывернуть»)
			if fup < (-0.55 if cur == "fist_side" else -0.6):
				return "fist_side"
			return "fist" if across and not up else "fist_palm"
		"back":         # (the back of a HANGING hand is not how a hand hangs: it shows the set's hanging hand, as
						# «авто» does - the owner, 28.11)
			# (a border with room, as the others: a forearm brought to the hip ended right at -0.6 on a hero standing deep
			#  in the room and the hand flipped from the hanging drawing to the glove and back - «рука крутится туда-сюда»,
			#  the owner 12.12)
			return "hang" if fup < (-0.45 if cur == "hang" else -0.6) else ""
		"palm":         # (the palm to us with the forearm ACROSS the body - folded arms, on the hip - a person cannot
						# do: the owner, 27.11. The back of the hand there.)
			return "" if across and not up else "palm"
		"thumb":        # (a thumb up on a hanging arm is the back of the hand, the thumb out: the owner's photo)
			return "thumb_back" if fup < (-0.45 if cur == "thumb_back" else -0.55) else "thumb"
	return base


## One turning fist: the drawing its forearm asks for now.
func _turn_one(name: String) -> void:
	var fc: Chain = chains.get(name)
	var fp: Part = parts.get(name)
	if fc == null or fp == null or not _skin_held.has(name) or not _fist_turns.has(name):
		return
	var fa: Vector2 = fc.end.xf.origin - fc.b.xf.origin
	if fa.length() < 1.0:
		return
	var fup: float = -fa.y / fa.length()
	var away: float = signf(fc.a.xf.origin.x - root.xf.origin.x)       # (this arm's outward side)
	# (out from the body or across it: the border leans to what is shown, a forearm standing straight up does not flip
	# the fist back and forth as the hero breathes)
	var out: bool = fa.x * away / fa.length() > (-0.1 if str(_fist_last.get(name + ":" + str(_fist_turns[name]), fp.skin)) == "fist_palm" else 0.12)
	var ua: Vector2 = fc.b.xf.origin - fc.a.xf.origin                 # (the upper arm: raised over the shoulder or not)
	var high: bool = ua.length() > 1.0 and -ua.y / ua.length() > 0.5
	# the border leans toward what the RULE chose last time (fp.skin is reset to the pose's side every step a pose
	# is applied: leaning to it, the fist flipped every step at the border as the hero breathed - the owner, 28.11)
	var key: String = name + ":" + str(_fist_turns[name])
	var want: String = _fist_want(_fist_turns[name], fup, out, str(_fist_last.get(key, fp.skin)), high)
	_fist_last[key] = want
	if fp.skin != want and fp.skins.has(want):
		_show_skin(fp, want)


## A fist from the thumb's side or the fingers' side asked for by a pose (not one round a handle) turns by the same
## rule; this one marks it.
func turn_fist(part: String, base: String) -> void:
	var other: String = {"thumb": "thumb_back", "palm": "", "back": "hang"}.get(base, "fist_palm")
	if parts.has(part) and (parts[part] as Part).skins.has(other):
		_fist_turns[part] = base
		_turn_one(part)      # (at once: set from the pose between two steps, the fist showed the pose's own side
							 # for a frame and flickered while the arm was dragged - the owner, 28.11)


## A fist from the thumb's side asked for by a pose (not one round a handle): raised over the shoulder a person
## cannot show it so (the owner, 27.11), it turns to the fingers' side there.
func turn_side_fist(part: String) -> void:
	if parts.has(part) and (parts[part] as Part).skins.has("fist_palm"):
		_fist_turns[part] = "fist_side"
		_turn_one(part)


## A fist that stays knuckles to us wherever the arm goes (a boxer's guard): it never turns to the fingers' side.
func keep_knuckles(part: String) -> void:
	_fist_turns.erase(part)
	if parts.has(part):
		_show_skin(parts[part], "fist")


func release_skin(part: String) -> void:
	_skin_held.erase(part)
	_fist_turns.erase(part)


# ----------------------------------------------------------------------------- frames

## The frame of a part's first drawing that its time asks for. While the part shows another drawing (a variant)
## the frames go on unseen: it comes back to the frame of that moment.
func _show_frame(p: Part) -> void:
	var i: int = Frames.at(p.fspec, p.ftime)
	if i == p.fnow:
		return
	p.fnow = i
	p.skins[""]["texture"] = p.frames[i]
	if p.skin == "":
		p.sprite.texture = p.frames[i]


## The parts whose drawing is frames (rig "frames"), parents first.
func framed_parts() -> Array[String]:
	var out: Array[String] = []
	for p: Part in _framed:
		out.append(p.name)
	return out


## The frame a part shows now, from 1 (0: its drawing is one picture).
func frame_of(part: String) -> int:
	var p: Part = parts.get(part)
	return 0 if p == null or p.frames.is_empty() else p.fnow + 1


## How fast a part's frames go: 1 = as its rig says, 0 = they stand still, 2 = twice as fast.
func set_frames_speed(part: String, k: float) -> void:
	var p: Part = parts.get(part)
	if p != null and not p.frames.is_empty():
		p.fspeed = clampf(k, 0.0, 8.0)


## The frames' clock of every part another puppet of the same hero has too (a turn puts in the drawing of another
## view: its frames go on from where the old view's were, at the same speed).
func take_frames(from: Variant) -> void:
	if from == null or from == self:
		return
	for q: Part in _framed:
		var o: Part = from.parts.get(q.name)
		if o != null and not o.frames.is_empty():
			q.ftime = o.ftime
			q.fspeed = o.fspeed
			_show_frame(q)


## A part's frames from the first one again (a "once" round plays once more).
func restart_frames(part: String) -> void:
	var p: Part = parts.get(part)
	if p != null and not p.frames.is_empty():
		p.ftime = 0.0
		_show_frame(p)


## The automatic choice of drawings. A hand held clearly higher than its elbow shows its palm; a hand hanging
## down at the side is turned EDGE ON, the palm to the leg and the thumb to us, as people stand (a set with that
## drawing); in between, the back of the hand. Two thresholds at each border, so it does not flicker.
func _auto_skins() -> void:
	# a fist goes the way a wrist can (the owner's photos and checks, 27.11): held UP or OUT from the body it is seen
	# from the fingers, the thumb over them; ACROSS the body (folded arms, on the hip) from the knuckles; hanging,
	# the drawing the pose chose.
	for name: String in _fist_turns:
		_turn_one(name)
	for c: Chain in chains.values():
		var hand := c.end
		if _skin_held.has(hand.name) or not (hand.skins.has("palm") or hand.skins.has("edge")):
			continue
		var arm: Vector2 = hand.xf.origin - c.b.xf.origin      # elbow -> wrist, puppet space
		if arm.length() < 1.0:
			continue
		var up: float = -arm.y / arm.length()
		var from_back: bool = rig.get("view", "front") == "back"     # (seen from behind: what the front shows is turned)
		if up > 0.35 and hand.skins.has("palm"):
			set_skin(hand.name, "" if from_back else "palm", false)  # (a raised hand from behind: its back)
		elif up < -HANG_EDGE and from_back and hand.skins.has("edge_back"):
			set_skin(hand.name, "edge_back", false)                  # (hanging, from behind: edge on, the little finger to us)
		elif up < (-HANG_SET + 0.1 if hand.skin in ["hang", "hang_out"] else -HANG_SET) and hand.skins.has("hang") and rig.get("view", "front") == "front":
			# (a set's own hanging hand: the owner, 28.11) - at the side the palm to the thigh; held out from the
			# body the palm forward («ладошками вперёд»), where the set has that
			var outward: float = signf(c.a.xf.origin.x - root.xf.origin.x) * arm.x / arm.length()
			var spread: bool = hand.skins.has("hang_out") and outward > (0.25 if hand.skin == "hang_out" else 0.35)
			set_skin(hand.name, "hang_out" if spread else "hang", false)
		elif up < -HANG_EDGE and hand.skins.has("edge") and rig.get("view", "front") != "side":     # (in profile: its back)
			set_skin(hand.name, "edge", false)
		elif up <= 0.35 and up >= -HANG_SET and hand.skins.has("level") and rig.get("view", "front") == "front":
			set_skin(hand.name, "level", false)                      # (a set's own hand for an arm held out level: the owner, 28.11)
		elif up < 0.15 and (hand.skin != "edge" or up > -HANG_EDGE + 0.12):
			set_skin(hand.name, "", false)


func _step_part(p: Part, sway: float) -> void:
	var par := p.parent
	p.node.position = p.home + p.shift
	# How the joint and the parent moved: accelerations by finite differences over the last steps.
	var joint: Vector2 = par.xf * p.node.position
	var acc: Vector2 = ((joint - p.p1 * 2.0 + p.p2) / (DT * DT)).limit_length(max_accel)
	var rot_acc: float = (par.rot - p.r1 * 2.0 + p.r2) / (DT * DT)
	p.p2 = p.p1
	p.p1 = joint
	p.r2 = p.r1
	p.r1 = par.rot

	var c := p.chain
	if c != null and not c.free:
		# Held chain: the joints go where the IK solution says.
		if p.slot == 0:
			_solve(c, par.xf, joint)
		var want: float = c.sol_a
		if p.slot == 1:
			want = c.sol_b
		elif p.slot == 2:
			want = c.end_angle if c.end_mode == "follow" else _nearest(c.end_angle - par.rot, p)
		var before: float = p.angle
		p.angle += (want - p.angle) * c.grab
		p.vel = wrapf(p.angle - before, -PI, PI) / DT   # so a released limb keeps its swing
	else:
		# Free chain: pendulum. Anything else: a spring to its goal that the body's motion shakes.
		var prm: Springs.Params = held
		var pull := Vector2(0.0, gravity)
		if c != null:
			prm = limp_end if p.slot == 2 else limp
			# A free limb hangs the way the rest stance holds it, not straight down: "down" is turned by the
			# rest angle of the chain's first bone, so a let-go arm settles a little away from the body.
			pull = pull.rotated(c.a.rest_angle)
		if p.rigid:
			p.angle = p.goal
			p.vel = 0.0
		else:
			var s: Vector2 = Springs.step(p.angle, p.vel, p.goal + sway * p.idle, prm,
					par.rot + p.angle + p.axis, p.length, acc, rot_acc, pull, DT)
			p.angle = s.x
			p.vel = s.y

	# Limits always hold; a part that hits its stop loses most of its speed.
	if p.angle < p.lo or p.angle > p.hi:
		p.angle = clampf(p.angle, p.lo, p.hi)
		p.vel *= -0.2
	p.vel = clampf(p.vel, -max_spin, max_spin)
	p.node.rotation = p.angle
	p.rot = par.rot + p.angle
	p.xf = par.xf * Transform2D(p.angle, p.node.position)


## Two-bone IK for a held chain. `parent_xf` is the frame the first bone hangs in,
## `shoulder` the chain's root joint in puppet space.
func _solve(c: Chain, parent_xf: Transform2D, shoulder: Vector2) -> void:
	c.grab = minf(c.grab + DT / grab_time, 1.0)
	# Target relative to the root joint, in the parent's frame (where bone 1's angle is measured).
	var t: Vector2 = parent_xf.basis_xform_inv(c.target - shoulder)
	# Like a real hinge, the middle joint can get to the other side only through "straight".
	# That throws the end past its target by (l1 + l2 - d), so it is done only while that is
	# small; a folded limb keeps its side until it is stretched out again.
	var reach: float = c.l1 + c.l2
	var wish: float = _pick_side(c, t, parent_xf)
	if wish == c.side:
		c.wrong = 0
	else:
		# Nearly straight, the joint swings over at once. Folded, it is given a moment (the hand may be on its
		# way through), and then it swings over all the same: a joint is never LEFT on the wrong side, whatever
		# moved the hand there. Hands that travel on arcs around the shoulder never get this far.
		if reach - t.length() <= flip_slack * reach:      # nearly straight: over at once, as meant
			c.side = wish
			c.wrong = 0
		else:
			c.wrong += 1
			wrong_total += 1
			wrong_longest = maxi(wrong_longest, c.wrong)
			if c.wrong > wrong_steps:
				c.side = wish
				c.wrong = 0
	c.bend = move_toward(c.bend, c.side, 2.0 * DT / flip_time)
	# bend = angle between the bone directions; the joint angle differs by the rest angle between them.
	var twist: float = c.dir2 - c.dir1
	var s: Vector2 = IK.solve(t, c.l1, c.l2, c.bend, c.b.lo + twist, c.b.hi + twist)
	c.sol_a = _nearest(s.x - c.dir1, c.a)
	c.sol_b = clampf(s.y - twist, c.b.lo, c.b.hi)


## Which way the middle joint should fold for a target `t` (relative to the chain's root
## joint, in the frame `parent_xf` of the chain's parent).
func _pick_side(c: Chain, t: Vector2, parent_xf: Transform2D) -> float:
	var rest_aim: Vector2 = c.end.rest - c.a.rest
	match c.bend_mode:
		"out":    # re-picked while moving: the outer of the two places the joint could be
			if c.arm:
				return IK.side_wedge(t, parent_xf.basis_xform_inv(c.pole), c.side, signf(c.pole.x))
			return IK.side_toward(t, parent_xf.basis_xform_inv(c.pole), c.side, 0.12)
		"down":   # ...the lower of them: a hand at its own chin, chest or face has its elbow down, not up like a wing
			return IK.side_toward(t, parent_xf.basis_xform_inv(Vector2(0.0, 1.0)), c.side, 0.12)
		"front":  # the middle joint points where the puppet faces (decided on the rest pose)
			return IK.side_toward(rest_aim, Vector2(facing, 0.0), c.side)
		"back":   # ...or the opposite way
			return IK.side_toward(rest_aim, Vector2(-facing, 0.0), c.side)
	return c.side


## The same direction as `angle` (any multiple of 360 deg away) that is closest to where the
## part is now and inside its limits. Keeps joints from spinning the long way round.
func _nearest(angle: float, p: Part) -> float:
	var a: float = p.angle + wrapf(angle - p.angle, -PI, PI)
	if a > p.hi and a - TAU >= p.lo:
		a -= TAU
	elif a < p.lo and a + TAU <= p.hi:
		a += TAU
	return clampf(a, p.lo, p.hi)
