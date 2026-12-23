@tool
class_name RotProp
extends Node2D
## Unified deterministic procedural prop kit for rotted-civilization silhouettes.
## Single composable class covering all 8 PropKind variants with rot_sway shader.

enum PropKind {
	INK_CAP_MUSHROOM,
	SPINE_FERN,
	SPORE_BLADDER,
	OSSUARY_ARCH,
	BLOOMING_CARCASS,
	MOLAR_PITCHER,
	HANGING_TENDON,
	DEAD_LAMP,
}

const ROT_SWAY_SHADER: Shader = preload("res://shaders/rot_sway.gdshader")

const COL_VOID: Color = Color(0.020, 0.024, 0.027, 1.0)      # #050607
const COL_SILHOUETTE: Color = Color(0.0, 0.0, 0.0, 1.0)      # #000000
const COL_STONE: Color = Color(0.031, 0.035, 0.043, 1.0)     # #08090B
const COL_STONE_RIM: Color = Color(0.106, 0.125, 0.118, 1.0) # #1B201E
const COL_MIST_MID: Color = Color(0.173, 0.196, 0.188, 1.0)  # #2C3230
const COL_ROT_DIM: Color = Color("#22302B")
const COL_ROT_BRIGHT: Color = Color("#32423B")
const COL_GORE: Color = Color("#5E1D22")

@export var kind: PropKind = PropKind.INK_CAP_MUSHROOM:
	set(value):
		kind = value
		if is_inside_tree():
			rebuild()

@export var prop_seed: int = 1:
	set(value):
		prop_seed = value
		if is_inside_tree():
			rebuild()

@export var prop_scale: float = 1.0:
	set(value):
		prop_scale = maxf(value, 0.2)
		if is_inside_tree():
			rebuild()

@export var foreground_silhouette: bool = false:
	set(value):
		foreground_silhouette = value
		if is_inside_tree():
			rebuild()

@export var sway_amp: float = 4.0
@export var sway_speed: float = 1.05
@export var breath_amp: float = 0.03
@export var phase_offset: float = 0.0


func _ready() -> void:
	rebuild()


func rebuild() -> void:
	for child in get_children():
		if child.has_meta(&"rot_prop_part"):
			remove_child(child)
			child.queue_free()

	var rng := RandomNumberGenerator.new()
	rng.seed = int(prop_seed) * 1664525 + int(kind) * 1013904223 + 7

	var base_col: Color = COL_SILHOUETTE if foreground_silhouette else Color(0.058, 0.068, 0.066, 1.0)
	var rim_col: Color = COL_VOID if foreground_silhouette else Color(0.155, 0.180, 0.172, 1.0)
	var mat: ShaderMaterial = _create_sway_material(rng)

	match kind:
		PropKind.INK_CAP_MUSHROOM:
			_build_ink_cap(rng, base_col, rim_col, mat)
		PropKind.SPINE_FERN:
			_build_spine_fern(rng, base_col, rim_col, mat)
		PropKind.SPORE_BLADDER:
			_build_spore_bladder(rng, base_col, rim_col, mat)
		PropKind.OSSUARY_ARCH:
			_build_ossuary_arch(rng, base_col, rim_col, mat)
		PropKind.BLOOMING_CARCASS:
			_build_blooming_carcass(rng, base_col, rim_col, mat)
		PropKind.MOLAR_PITCHER:
			_build_molar_pitcher(rng, base_col, rim_col, mat)
		PropKind.HANGING_TENDON:
			_build_hanging_tendon(rng, COL_SILHOUETTE if foreground_silhouette else COL_VOID, mat)
		PropKind.DEAD_LAMP:
			_build_dead_lamp(rng, base_col, rim_col, mat)


func _create_sway_material(rng: RandomNumberGenerator) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = ROT_SWAY_SHADER
	var amp: float = sway_amp
	var spd: float = sway_speed
	var br: float = breath_amp
	var href: float = 110.0 * prop_scale

	match kind:
		PropKind.OSSUARY_ARCH:
			amp = 0.0
			br = 0.008
			href = 220.0 * prop_scale
		PropKind.DEAD_LAMP:
			amp = sway_amp * 0.35
			br = 0.005
			href = 190.0 * prop_scale
		PropKind.SPORE_BLADDER:
			amp = sway_amp * 0.65
			br = maxf(breath_amp, 0.065)
			href = 85.0 * prop_scale
		PropKind.HANGING_TENDON:
			amp = maxf(sway_amp, 6.0)
			spd = sway_speed * 0.85
			href = 160.0 * prop_scale
		PropKind.BLOOMING_CARCASS:
			amp = sway_amp * 0.4
			br = maxf(breath_amp, 0.045)
			href = 65.0 * prop_scale
		_:
			pass

	mat.set_shader_parameter(&"sway_amp", amp)
	mat.set_shader_parameter(&"sway_speed", spd)
	mat.set_shader_parameter(&"breath_amp", br)
	mat.set_shader_parameter(&"phase_offset", phase_offset + rng.randf_range(0.0, TAU))
	mat.set_shader_parameter(&"height_ref", href)
	return mat


func _add_poly(pts: PackedVector2Array, col: Color, mat: ShaderMaterial, _z_off: int = 0) -> Polygon2D:
	var scaled := PackedVector2Array()
	scaled.resize(pts.size())
	for i in range(pts.size()):
		scaled[i] = pts[i] * prop_scale
	var poly := Polygon2D.new()
	poly.polygon = scaled
	poly.color = col
	poly.material = mat
	poly.z_index = 0
	poly.set_meta(&"rot_prop_part", true)
	add_child(poly)
	return poly


func _build_ink_cap(rng: RandomNumberGenerator, base_col: Color, rim_col: Color, mat: ShaderMaterial) -> void:
	var lean: float = rng.randf_range(-16.0, 16.0)
	var h: float = rng.randf_range(96.0, 148.0)
	var cap_w: float = rng.randf_range(34.0, 52.0)

	# Gnarled stalk with swollen root bulb + faint moonlit stalk spine so cap never floats
	var stalk := PackedVector2Array([
		Vector2(-12.0, 2.0), Vector2(-9.0, -h * 0.35), Vector2(lean * 0.55 - 6.0, -h * 0.72),
		Vector2(lean - 5.0, -h + 14.0), Vector2(lean + 5.0, -h + 14.0),
		Vector2(lean * 0.55 + 7.0, -h * 0.7), Vector2(10.0, -h * 0.32), Vector2(13.0, 2.0),
	])
	_add_poly(stalk, base_col, mat, 0)
	var stalk_rim := PackedVector2Array([
		Vector2(-9.0, 0.0), Vector2(-6.5, -h * 0.35), Vector2(lean * 0.55 - 4.0, -h * 0.72),
		Vector2(lean - 3.0, -h + 18.0), Vector2(lean - 1.0, -h + 18.0),
		Vector2(lean * 0.55 - 1.5, -h * 0.72), Vector2(-4.0, -h * 0.35), Vector2(-5.5, 0.0),
	])
	_add_poly(stalk_rim, rim_col, mat, 0)

	# Sickly bioluminescent gill crescent peeking beneath the bell
	var gills := PackedVector2Array([
		Vector2(lean - cap_w * 0.76, -h + 24.0),
		Vector2(lean - cap_w * 0.35, -h + 14.0),
		Vector2(lean + cap_w * 0.35, -h + 14.0),
		Vector2(lean + cap_w * 0.76, -h + 24.0),
		Vector2(lean + cap_w * 0.45, -h + 30.0),
		Vector2(lean, -h + 25.0),
		Vector2(lean - cap_w * 0.45, -h + 30.0),
	])
	_add_poly(gills, COL_ROT_DIM, mat, 1)

	# Drooping ragged ink-cap dome with dripping tendrils
	var cap := PackedVector2Array([
		Vector2(lean - cap_w, -h + 28.0),
		Vector2(lean - cap_w * 0.92, -h + 2.0),
		Vector2(lean - cap_w * 0.45, -h - 20.0),
		Vector2(lean, -h - 26.0),
		Vector2(lean + cap_w * 0.48, -h - 19.0),
		Vector2(lean + cap_w * 0.94, -h + 4.0),
		Vector2(lean + cap_w, -h + 30.0),
		Vector2(lean + cap_w * 0.78, -h + 20.0),
		Vector2(lean + cap_w * 0.52, -h + 32.0),
		Vector2(lean + cap_w * 0.25, -h + 18.0),
		Vector2(lean - cap_w * 0.05, -h + 29.0),
		Vector2(lean - cap_w * 0.38, -h + 19.0),
		Vector2(lean - cap_w * 0.74, -h + 33.0),
	])
	_add_poly(cap, base_col, mat, 2)

	# Faint top cap rim
	var rim := PackedVector2Array([
		Vector2(lean - cap_w * 0.75, -h - 2.0),
		Vector2(lean - cap_w * 0.36, -h - 18.0),
		Vector2(lean, -h - 23.0),
		Vector2(lean + cap_w * 0.38, -h - 17.0),
		Vector2(lean + cap_w * 0.62, -h - 6.0),
		Vector2(lean + cap_w * 0.3, -h - 13.0),
		Vector2(lean, -h - 18.0),
		Vector2(lean - cap_w * 0.34, -h - 13.0),
	])
	_add_poly(rim, rim_col, mat, 3)


func _build_spine_fern(rng: RandomNumberGenerator, base_col: Color, rim_col: Color, mat: ShaderMaterial) -> void:
	var fronds: int = 3
	for f in range(fronds):
		var spread: float = (float(f) - 1.0) * rng.randf_range(24.0, 34.0)
		var h: float = rng.randf_range(68.0, 108.0) * (1.0 if f == 1 else 0.78)
		var pts := PackedVector2Array([Vector2(-3.0, 2.0)])
		var segs: int = 5
		for s in range(1, segs + 1):
			var t: float = float(s) / float(segs)
			var cx: float = spread * t * t
			var cy: float = -h * t
			var tooth: float = (1.0 - t * 0.55) * 14.0
			pts.append(Vector2(cx - tooth, cy + 5.0))
			pts.append(Vector2(cx - 2.5, cy - 2.0))
		pts.append(Vector2(spread, -h - 8.0))
		for s in range(segs, 0, -1):
			var t: float = float(s) / float(segs)
			var cx: float = spread * t * t
			var cy: float = -h * t
			var tooth: float = (1.0 - t * 0.55) * 14.0
			pts.append(Vector2(cx + 2.5, cy - 2.0))
			pts.append(Vector2(cx + tooth, cy + 5.0))
		pts.append(Vector2(3.0, 2.0))
		_add_poly(pts, base_col if f != 1 else rim_col.darkened(0.45), mat, f)

	# Tiny bioluminescent spore nodes at base
	var node_pts := PackedVector2Array([
		Vector2(-6.0, -6.0), Vector2(-2.0, -12.0), Vector2(3.0, -10.0), Vector2(5.0, -4.0), Vector2(-1.0, -2.0),
	])
	_add_poly(node_pts, COL_ROT_DIM, mat, 4)


func _build_spore_bladder(rng: RandomNumberGenerator, base_col: Color, rim_col: Color, mat: ShaderMaterial) -> void:
	var rx: float = rng.randf_range(28.0, 40.0)
	var ry: float = rng.randf_range(34.0, 48.0)
	var pts := PackedVector2Array()
	var steps: int = 12
	for i in range(steps):
		var a: float = (float(i) / float(steps)) * TAU
		var lump: float = 1.0 + 0.14 * sin(a * 3.0 + rng.randf_range(0.0, 2.0))
		pts.append(Vector2(cos(a) * rx * lump, -ry + sin(a) * ry * lump))
	_add_poly(pts, base_col, mat, 0)
	# Subtle outer rim crescent so swollen bladder silhouette reads cleanly in mist
	var rim_pts := PackedVector2Array()
	for i in range(6):
		var a: float = PI * 0.95 + (float(i) / 5.0) * PI * 1.1
		rim_pts.append(Vector2(cos(a) * rx * 0.96, -ry + sin(a) * ry * 0.96))
	for i in range(5, -1, -1):
		var a: float = PI * 0.95 + (float(i) / 5.0) * PI * 1.1
		rim_pts.append(Vector2(cos(a) * rx * 0.80, -ry + sin(a) * ry * 0.80))
	_add_poly(rim_pts, rim_col, mat, 0)

	# Bruised arterial weeping sac core (restrained #8F2424)
	var sac := PackedVector2Array([
		Vector2(-rx * 0.36, -ry * 0.92),
		Vector2(-rx * 0.10, -ry * 1.24),
		Vector2(rx * 0.28, -ry * 1.08),
		Vector2(rx * 0.24, -ry * 0.70),
		Vector2(-rx * 0.20, -ry * 0.66),
	])
	_add_poly(sac, COL_GORE.darkened(0.22), mat, 1)

	# Sickly green spore pore cluster
	var pore := PackedVector2Array([
		Vector2(-8.0, -ry * 1.05), Vector2(0.0, -ry * 1.18), Vector2(7.0, -ry * 0.98), Vector2(-2.0, -ry * 0.88),
	])
	_add_poly(pore, COL_ROT_DIM, mat, 2)

	# Anchoring root claws
	var roots := PackedVector2Array([
		Vector2(-rx * 0.95, 2.0), Vector2(-rx * 0.45, -14.0), Vector2(rx * 0.45, -14.0),
		Vector2(rx * 0.95, 2.0), Vector2(rx * 0.35, -3.0), Vector2(-rx * 0.35, -3.0),
	])
	_add_poly(roots, rim_col.darkened(0.35), mat, 3)


func _build_ossuary_arch(rng: RandomNumberGenerator, base_col: Color, rim_col: Color, mat: ShaderMaterial) -> void:
	var half_w: float = rng.randf_range(78.0, 102.0)
	var h: float = rng.randf_range(210.0, 265.0)
	var thick: float = 24.0

	# Left gothic bone-rib pillar curving to pointed apex
	var left_rib := PackedVector2Array([
		Vector2(-half_w - 8.0, 4.0),
		Vector2(-half_w - 4.0, -h * 0.62),
		Vector2(-half_w * 0.62, -h * 0.88),
		Vector2(0.0, -h),
		Vector2(0.0, -h + thick),
		Vector2(-half_w * 0.52, -h * 0.82 + thick * 0.6),
		Vector2(-half_w + thick, -h * 0.58),
		Vector2(-half_w + thick - 4.0, 4.0),
	])
	# Right gothic bone-rib pillar
	var right_rib := PackedVector2Array([
		Vector2(half_w + 8.0, 4.0),
		Vector2(half_w + 4.0, -h * 0.62),
		Vector2(half_w * 0.62, -h * 0.88),
		Vector2(0.0, -h),
		Vector2(0.0, -h + thick),
		Vector2(half_w * 0.52, -h * 0.82 + thick * 0.6),
		Vector2(half_w - thick, -h * 0.58),
		Vector2(half_w - thick + 4.0, 4.0),
	])
	_add_poly(left_rib, base_col, mat, 0)
	_add_poly(right_rib, base_col, mat, 0)

	# Fractured inner stone rim bevel
	var bevel := PackedVector2Array([
		Vector2(-half_w + thick - 2.0, -h * 0.58),
		Vector2(-half_w * 0.52, -h * 0.82 + thick * 0.6),
		Vector2(0.0, -h + thick),
		Vector2(half_w * 0.52, -h * 0.82 + thick * 0.6),
		Vector2(half_w - thick + 2.0, -h * 0.58),
		Vector2(half_w - thick - 2.0, -h * 0.58),
		Vector2(half_w * 0.48, -h * 0.8 + thick * 0.6),
		Vector2(0.0, -h + thick + 5.0),
		Vector2(-half_w * 0.48, -h * 0.8 + thick * 0.6),
		Vector2(-half_w + thick + 2.0, -h * 0.58),
	])
	_add_poly(bevel, rim_col, mat, 1)


func _build_blooming_carcass(rng: RandomNumberGenerator, base_col: Color, rim_col: Color, mat: ShaderMaterial) -> void:
	var w: float = rng.randf_range(44.0, 60.0)
	# Ribcage husk slumped on the floor
	var husk := PackedVector2Array([
		Vector2(-w, 2.0), Vector2(-w * 0.82, -24.0), Vector2(-w * 0.35, -36.0),
		Vector2(w * 0.18, -32.0), Vector2(w * 0.72, -18.0), Vector2(w, 2.0),
	])
	_add_poly(husk, base_col, mat, 0)

	# Exposed bruised gore cavity inside split ribs (#8F2424)
	var cavity := PackedVector2Array([
		Vector2(-w * 0.38, -6.0), Vector2(-w * 0.25, -24.0),
		Vector2(w * 0.12, -26.0), Vector2(w * 0.34, -10.0), Vector2(0.0, -4.0),
	])
	_add_poly(cavity, COL_GORE, mat, 1)

	# Pale curved bone rib shards
	for i in range(3):
		var rx: float = (-0.28 + float(i) * 0.24) * w
		var rib := PackedVector2Array([
			Vector2(rx - 3.0, -4.0), Vector2(rx - 6.0, -28.0),
			Vector2(rx + 2.0, -34.0), Vector2(rx - 1.0, -24.0), Vector2(rx + 2.0, -4.0),
		])
		_add_poly(rib, rim_col, mat, 2)

	# Sickly bioluminescent fungal blooms bursting out of the ribs
	for j in range(2):
		var fx: float = (-8.0 if j == 0 else 10.0) + rng.randf_range(-4.0, 4.0)
		var fh: float = 48.0 if j == 0 else 36.0
		var bloom := PackedVector2Array([
			Vector2(fx - 2.0, -18.0), Vector2(fx - 10.0, -fh),
			Vector2(fx, -fh - 10.0), Vector2(fx + 10.0, -fh), Vector2(fx + 2.0, -18.0),
		])
		_add_poly(bloom, COL_ROT_DIM, mat, 3)


func _build_molar_pitcher(rng: RandomNumberGenerator, base_col: Color, rim_col: Color, mat: ShaderMaterial) -> void:
	var h: float = rng.randf_range(76.0, 104.0)
	var tilt: float = rng.randf_range(-14.0, 14.0)
	# Bulbous tooth-like carnivore pitcher
	var body := PackedVector2Array([
		Vector2(-10.0, 2.0), Vector2(-24.0, -h * 0.35), Vector2(tilt - 20.0, -h * 0.82),
		Vector2(tilt - 26.0, -h), Vector2(tilt - 10.0, -h - 8.0),
		Vector2(tilt + 10.0, -h - 8.0), Vector2(tilt + 26.0, -h),
		Vector2(tilt + 20.0, -h * 0.8), Vector2(22.0, -h * 0.34), Vector2(10.0, 2.0),
	])
	_add_poly(body, base_col, mat, 0)
	var pitcher_rim := PackedVector2Array([
		Vector2(-9.0, 0.0), Vector2(-22.0, -h * 0.35), Vector2(tilt - 18.0, -h * 0.82),
		Vector2(tilt - 14.0, -h * 0.80), Vector2(-17.0, -h * 0.35), Vector2(-5.0, 0.0),
	])
	_add_poly(pitcher_rim, rim_col, mat, 0)

	# Interior arterial throat (#8F2424)
	var maw := PackedVector2Array([
		Vector2(tilt - 13.0, -h + 2.0), Vector2(tilt, -h - 4.0),
		Vector2(tilt + 13.0, -h + 2.0), Vector2(tilt + 5.0, -h + 16.0), Vector2(tilt - 5.0, -h + 16.0),
	])
	_add_poly(maw, COL_GORE.darkened(0.22), mat, 1)

	# Crooked bone-colored molar teeth ringing the lip
	for i in range(4):
		var tx: float = tilt - 14.0 + float(i) * 9.3
		var tooth := PackedVector2Array([
			Vector2(tx - 3.0, -h + 3.0), Vector2(tx, -h - 9.0), Vector2(tx + 3.0, -h + 3.0),
		])
		_add_poly(tooth, rim_col, mat, 2)

	# Dim rot fluid sheen
	var pool := PackedVector2Array([
		Vector2(tilt - 8.0, -h + 12.0), Vector2(tilt + 8.0, -h + 12.0),
		Vector2(tilt + 5.0, -h + 17.0), Vector2(tilt - 5.0, -h + 17.0),
	])
	_add_poly(pool, COL_ROT_DIM, mat, 3)


func _build_hanging_tendon(rng: RandomNumberGenerator, col: Color, mat: ShaderMaterial) -> void:
	var length: float = rng.randf_range(120.0, 220.0)
	var sway_x: float = rng.randf_range(-16.0, 16.0)
	var root_w: float = rng.randf_range(10.0, 18.0)

	# Pendulous ceiling tendon/root tapering down (y = 0 at ceiling anchor)
	var tendon := PackedVector2Array([
		Vector2(-root_w, -4.0),
		Vector2(-root_w * 0.55, length * 0.34),
		Vector2(sway_x * 0.5 - 4.0, length * 0.68),
		Vector2(sway_x, length),
		Vector2(sway_x * 0.5 + 3.0, length * 0.66),
		Vector2(root_w * 0.48, length * 0.32),
		Vector2(root_w, -4.0),
	])
	_add_poly(tendon, col, mat, 0)

	# Secondary thin fibrous offshoot
	var off := PackedVector2Array([
		Vector2(root_w * 0.4, -2.0),
		Vector2(root_w + 10.0, length * 0.28),
		Vector2(root_w + 16.0, length * 0.55),
		Vector2(root_w + 12.0, length * 0.28),
		Vector2(root_w * 0.85, -2.0),
	])
	_add_poly(off, col, mat, 0)


func _build_dead_lamp(rng: RandomNumberGenerator, base_col: Color, rim_col: Color, mat: ShaderMaterial) -> void:
	var h: float = rng.randf_range(165.0, 215.0)
	var tilt: float = rng.randf_range(-18.0, 18.0)
	var arm_dir: float = -1.0 if tilt < 0.0 else 1.0

	# Bent iron streetlamp post
	var pole := PackedVector2Array([
		Vector2(-8.0, 2.0), Vector2(-5.0, -24.0), Vector2(tilt * 0.5 - 3.0, -h * 0.55),
		Vector2(tilt - 3.0, -h), Vector2(tilt + arm_dir * 34.0, -h - 8.0),
		Vector2(tilt + arm_dir * 38.0, -h + 2.0), Vector2(tilt + 4.0, -h + 6.0),
		Vector2(tilt * 0.5 + 4.0, -h * 0.55), Vector2(6.0, -24.0), Vector2(9.0, 2.0),
	])
	_add_poly(pole, base_col, mat, 0)
	var pole_rim := PackedVector2Array([
		Vector2(-6.0, 0.0), Vector2(-3.5, -24.0), Vector2(tilt * 0.5 - 2.0, -h * 0.55),
		Vector2(tilt - 2.0, -h), Vector2(tilt, -h), Vector2(tilt * 0.5 + 0.5, -h * 0.55),
		Vector2(-1.0, -24.0), Vector2(-3.0, 0.0),
	])
	_add_poly(pole_rim, rim_col, mat, 0)

	# Broken iron lantern cage dangling off the crooked arm
	var lx: float = tilt + arm_dir * 34.0
	var ly: float = -h + 4.0
	var cage := PackedVector2Array([
		Vector2(lx - 2.0, ly - 4.0), Vector2(lx - 11.0, ly + 8.0),
		Vector2(lx - 8.0, ly + 26.0), Vector2(lx, ly + 32.0),
		Vector2(lx + 8.0, ly + 26.0), Vector2(lx + 11.0, ly + 8.0), Vector2(lx + 2.0, ly - 4.0),
	])
	_add_poly(cage, rim_col.darkened(0.35), mat, 1)

	# Dying spore flicker inside cracked lamp glass (#1B7A4B)
	var ember := PackedVector2Array([
		Vector2(lx - 4.0, ly + 12.0), Vector2(lx + 4.0, ly + 12.0),
		Vector2(lx + 3.0, ly + 22.0), Vector2(lx - 3.0, ly + 22.0),
	])
	_add_poly(ember, COL_ROT_DIM, mat, 2)
