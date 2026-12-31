class_name PixelBackdrop
extends Node2D
## Renders a 3-plane Hollow Knight x Limbo high-density pixel-retro environment:
## Far dithered Limbo mist + fossil spirals, Midground gothic bunker arches/chains/lanterns,
## Pitch-black jagged foreground framing silhouettes, and drifting cyan dust spores.
## Upgraded to 3.7x pixels per unit area (sqrt(3.7) linear pixel density).

const DENSITY_AREA_MULT: float = 3.7
const DENSITY_LINEAR: float = 1.9235384
const PIXEL_SCALE: float = 4.0 / DENSITY_LINEAR
const LANTERN_TEX: Texture2D = preload("res://assets/props/hanging_lantern.png")
const INTERIOR_DEPTH_SHADER: Shader = preload("res://shaders/bunker_interior_depth.gdshader")

@export var room_size: Vector2 = Vector2(1440.0, 800.0)
@export var theme: StringName = &"crypt"
@export var mist_centers: PackedVector2Array = PackedVector2Array()
@export var lantern_positions: PackedVector2Array = PackedVector2Array()
@export var tiled_bg_texture: Texture2D = null

var _lantern_lights: Array[PointLight2D] = []
var _sconce_halos: Array[Sprite2D] = []
var _flicker_time: float = 0.0


func _ready() -> void:
	if theme in [&"oxblood_prison", &"oxblood_cistern", &"oxblood_lab", &"oxblood_burrow", &"lake_water", &"forest_earth", &"ice_glacier", &"blood_moon_sky"]:
		_build_oxblood_prison_layers()
		return
	_build_far_layer()
	_build_mid_layer()
	_build_lanterns()
	_build_spores()
	_build_foreground_frame()


func _process(delta: float) -> void:
	_flicker_time += delta * 4.2
	for i in range(_lantern_lights.size()):
		var lgt: PointLight2D = _lantern_lights[i]
		if lgt != null:
			lgt.energy = 0.58 + 0.14 * sin(_flicker_time + float(i) * 2.1)
	for i in range(_sconce_halos.size()):
		var halo: Sprite2D = _sconce_halos[i]
		if halo != null:
			var c: Color = halo.modulate
			c.a = 0.21 + 0.045 * sin(_flicker_time + float(i) * 2.1)
			halo.modulate = c


func _build_oxblood_prison_layers() -> void:
	var c_void := Color(0.016, 0.012, 0.020, 1.0)    # #040305
	var c_deep := Color(0.047, 0.024, 0.035, 1.0)    # #0C0609
	var c_mid := Color(0.090, 0.039, 0.059, 1.0)     # #170A0F
	var c_edge := Color(0.149, 0.067, 0.094, 1.0)    # #261118
	match theme:
		&"lake_water":
			c_deep = Color(0.031, 0.043, 0.047, 1.0)
			c_mid = Color(0.055, 0.082, 0.078, 1.0)
			c_edge = Color(0.106, 0.145, 0.133, 1.0)
		&"forest_earth":
			c_deep = Color(0.043, 0.035, 0.024, 1.0)
			c_mid = Color(0.082, 0.055, 0.047, 1.0)
			c_edge = Color(0.145, 0.118, 0.078, 1.0)
		&"ice_glacier":
			c_deep = Color(0.035, 0.047, 0.059, 1.0)
			c_mid = Color(0.067, 0.086, 0.102, 1.0)
			c_edge = Color(0.125, 0.165, 0.176, 1.0)
		&"blood_moon_sky":
			c_deep = Color(0.055, 0.016, 0.024, 1.0)
			c_mid = Color(0.118, 0.027, 0.039, 1.0)
			c_edge = Color(0.208, 0.047, 0.063, 1.0)
		_:
			pass

	var backing := ColorRect.new()
	backing.name = &"OxbloodVoidBacking"
	backing.color = c_void
	backing.position = Vector2.ZERO
	backing.size = room_size
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backing.z_index = -10
	add_child(backing)

	if tiled_bg_texture != null:
		var tw: int = maxi(1, tiled_bg_texture.get_width())
		var th: int = maxi(1, tiled_bg_texture.get_height())
		var total_w: int = int(ceilf(room_size.x))
		var total_h: int = int(ceilf(room_size.y))
		var idx: int = 0
		var row: int = 0
		while row * th < total_h:
			if theme == &"blood_moon_sky" and row > 0:
				break
			var rh: float = minf(float(th), float(total_h - row * th))
			var col: int = 0
			while col * tw < total_w:
				var rw: float = minf(float(tw), float(total_w - col * tw))
				var tile := Sprite2D.new()
				tile.name = StringName("OxbloodWallTile_%d" % idx)
				tile.texture = tiled_bg_texture
				tile.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				tile.centered = false
				tile.region_enabled = true
				tile.region_rect = Rect2(0.0, 0.0, rw, rh)
				tile.z_index = -9
				tile.position = Vector2(float(col * tw), float(row * th))
				add_child(tile)
				idx += 1
				col += 1
			row += 1

	var iw: int = maxi(64, int(roundf(room_size.x / PIXEL_SCALE)))
	var ih: int = maxi(64, int(roundf(room_size.y / PIXEL_SCALE)))
	var sx: float = room_size.x / float(iw)
	var sy: float = room_size.y / float(ih)
	var inv_lin: float = 1.0 / DENSITY_LINEAR

	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var top_cap: int = mini(int(roundf(22.0 * DENSITY_LINEAR)), int(float(ih) * 0.16))
	var stub_cap: int = int(float(ih) * 0.16)
	var edge_span: int = maxi(1, int(float(iw) * 0.22))
	var lip_top: int = maxi(0, ih - int(roundf(18.0 * DENSITY_LINEAR)))
	var mid_band: int = maxi(3, int(roundf(3.0 * DENSITY_LINEAR)))
	var rebar_p1: int = maxi(40, int(roundf(47.0 * DENSITY_LINEAR)))
	var rebar_p2: int = maxi(60, int(roundf(73.0 * DENSITY_LINEAR)))

	for px in range(iw):
		var edge_dist: int = mini(px, iw - 1 - px)
		var edge_t: float = clampf(1.0 - float(edge_dist) / float(edge_span), 0.0, 1.0)
		var nx: float = float(px) * (0.21 * inv_lin)
		var jag: float = (
			sin(nx) * 0.42
			+ sin(nx * 2.7 + 1.3) * 0.32
			+ cos(nx * 5.1) * 0.18
			+ sin(nx * 9.3 + 0.7) * 0.08
		)
		var mid_hang: float = (6.0 + (jag * 0.5 + 0.5) * 6.0) * DENSITY_LINEAR
		var edge_hang: float = (12.0 + (jag * 0.5 + 0.5) * 10.0) * DENSITY_LINEAR
		var top_hang: int = clampi(int(roundf(lerpf(mid_hang, edge_hang, edge_t))), 0, top_cap)

		for py in range(mini(ih, top_hang)):
			var col: Color = c_void
			if py >= top_hang - 1:
				col = c_edge if (px % 5) != 0 else c_mid
			elif py == top_hang - 2:
				col = c_mid if (px % 3) != 0 else c_edge
			elif py >= top_hang - mid_band:
				col = c_mid
			elif py >= int(float(top_hang) * 0.45):
				col = c_deep
			img.set_pixel(px, py, col)

		# Sparse corroded rebar stubs hanging from lintels inside top ~16%
		if (px % rebar_p1) == 19 or (px % rebar_p2) == 9:
			var stub_len: int = int(roundf(float(3 + ((px * 11) % 4)) * DENSITY_LINEAR))
			var stub_end: int = mini(stub_cap, top_hang + stub_len)
			for py in range(top_hang, stub_end):
				var scol: Color = c_edge if py >= stub_end - 2 else c_mid
				img.set_pixel(px, py, scol)

		# Foreground lip strictly below walkable floor line (y = room_size.y - 72 .. room_size.y)
		for py in range(lip_top, ih):
			var lcol: Color = c_deep if (py == lip_top and (px % 4) != 0) or (py == lip_top + 1 and (px % 6) == 0) else c_void
			img.set_pixel(px, py, lcol)

	var lintel := Sprite2D.new()
	lintel.name = &"OxbloodForegroundLintel"
	lintel.texture = ImageTexture.create_from_image(img)
	lintel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	lintel.centered = false
	lintel.scale = Vector2(sx, sy)
	lintel.z_index = 6
	add_child(lintel)

	_build_interior_depth_layer()
	_build_biome_atmospheric_motes()
	_build_oxblood_sconce_lights()


func _build_interior_depth_layer() -> void:
	# Pillar 1B: 1-Quad 2D Depth-Parallax Recessed Architectural Chambers (skipped on open sky)
	if theme == &"blood_moon_sky":
		return
	var depth_rect := ColorRect.new()
	depth_rect.name = &"InteriorDepthParallax"
	depth_rect.position = Vector2.ZERO
	depth_rect.size = room_size
	depth_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	depth_rect.z_index = -8
	var mat := ShaderMaterial.new()
	mat.shader = INTERIOR_DEPTH_SHADER
	mat.set_shader_parameter(&"rect_size", room_size)
	var cols: float = clampf(roundf(room_size.x / 240.0), 4.0, 14.0)
	var rows: float = clampf(roundf(room_size.y / 280.0), 2.0, 5.0)
	mat.set_shader_parameter(&"cell_grid", Vector2(cols, rows))

	var wall_col := Color(0.11, 0.048, 0.070, 1.0)
	var warm_col := Color(0.29, 0.125, 0.161, 1.0)
	var cold_col := Color(0.196, 0.259, 0.231, 1.0)
	var alpha_val: float = 0.24
	var lit_prob: float = 0.24
	match theme:
		&"oxblood_lab":
			wall_col = Color(0.095, 0.055, 0.078, 1.0)
			cold_col = Color(0.22, 0.42, 0.38, 1.0)
			alpha_val = 0.26
			lit_prob = 0.28
		&"lake_water":
			wall_col = Color(0.05, 0.075, 0.082, 1.0)
			warm_col = Color(0.14, 0.28, 0.28, 1.0)
			cold_col = Color(0.20, 0.42, 0.44, 1.0)
			alpha_val = 0.22
		&"forest_earth":
			wall_col = Color(0.075, 0.060, 0.045, 1.0)
			warm_col = Color(0.22, 0.18, 0.12, 1.0)
			cold_col = Color(0.18, 0.28, 0.20, 1.0)
			alpha_val = 0.18
			lit_prob = 0.16
		&"ice_glacier":
			wall_col = Color(0.055, 0.075, 0.095, 1.0)
			warm_col = Color(0.24, 0.34, 0.40, 1.0)
			cold_col = Color(0.36, 0.52, 0.58, 1.0)
			alpha_val = 0.20
			lit_prob = 0.20
		_:
			pass
	mat.set_shader_parameter(&"recess_wall_color", wall_col)
	mat.set_shader_parameter(&"slit_warm_color", warm_col)
	mat.set_shader_parameter(&"slit_cold_color", cold_col)
	mat.set_shader_parameter(&"layer_alpha", alpha_val)
	mat.set_shader_parameter(&"lit_probability", lit_prob)
	depth_rect.material = mat
	add_child(depth_rect)


func _build_biome_atmospheric_motes() -> void:
	# Restrained biome-specific floating dust/ash/rime/cinder motes locked to Visual Bible 02
	var particles := CPUParticles2D.new()
	particles.name = &"BiomeAtmosphereMotes"
	particles.position = room_size * 0.5
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	particles.emission_rect_extents = room_size * 0.48
	particles.amount = clampi(int(room_size.x * room_size.y / 46000.0), 16, 40)
	particles.lifetime = 8.5
	particles.preprocess = 4.5
	particles.spread = 160.0
	particles.scale_amount_min = 1.5
	particles.scale_amount_max = 2.6
	particles.z_index = 2

	match theme:
		&"ice_glacier":
			particles.gravity = Vector2(22.0, 10.0)
			particles.initial_velocity_min = 12.0
			particles.initial_velocity_max = 32.0
			particles.direction = Vector2(1.0, 0.35)
			particles.color = Color(0.62, 0.78, 0.84, 0.34)
		&"blood_moon_sky":
			particles.gravity = Vector2(-24.0, -5.0)
			particles.initial_velocity_min = 10.0
			particles.initial_velocity_max = 26.0
			particles.direction = Vector2(-1.0, -0.2)
			particles.color = Color(0.65, 0.24, 0.26, 0.36)
		&"forest_earth":
			particles.gravity = Vector2(8.0, -9.0)
			particles.initial_velocity_min = 4.0
			particles.initial_velocity_max = 14.0
			particles.direction = Vector2(0.3, -1.0)
			particles.color = Color(0.32, 0.48, 0.36, 0.34)
		&"lake_water":
			particles.gravity = Vector2(10.0, -6.0)
			particles.initial_velocity_min = 5.0
			particles.initial_velocity_max = 14.0
			particles.direction = Vector2(0.4, -0.8)
			particles.color = Color(0.32, 0.62, 0.64, 0.30)
		_:
			particles.gravity = Vector2(5.0, -6.0)
			particles.initial_velocity_min = 3.0
			particles.initial_velocity_max = 11.0
			particles.direction = Vector2(0.2, -1.0)
			particles.color = Color(0.490, 0.522, 0.482, 0.26) # #7D857B sparse cold dust
	add_child(particles)


func _build_oxblood_sconce_lights() -> void:
	# Zero-pass unshaded additive radial glow halos at authored lantern_positions
	# (avoids per-PointLight2D full-scene lighting pass overhead on Intel UHD Gen12)
	if lantern_positions.is_empty() or theme == &"blood_moon_sky":
		return
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.72), Color(1.0, 1.0, 1.0, 0.0)])
	var ltex := GradientTexture2D.new()
	ltex.gradient = grad
	ltex.width = 128
	ltex.height = 128
	ltex.fill = GradientTexture2D.FILL_RADIAL
	ltex.fill_from = Vector2(0.5, 0.5)
	ltex.fill_to = Vector2(0.5, 0.0)

	var sconce_col := Color(0.28, 0.46, 0.42, 0.22)
	match theme:
		&"oxblood_lab":
			sconce_col = Color(0.24, 0.58, 0.54, 0.24)
		&"lake_water":
			sconce_col = Color(0.24, 0.62, 0.68, 0.22)
		&"ice_glacier":
			sconce_col = Color(0.46, 0.72, 0.84, 0.22)
		&"forest_earth":
			sconce_col = Color(0.34, 0.52, 0.36, 0.22)
		_:
			pass

	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	add_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED

	var cap: int = mini(lantern_positions.size(), 4)
	for i: int in range(cap):
		var halo := Sprite2D.new()
		halo.name = StringName("SconceCatchlight_%d" % i)
		halo.position = lantern_positions[i]
		halo.texture = ltex
		halo.scale = Vector2(2.6, 2.6)
		halo.modulate = sconce_col
		halo.material = add_mat
		halo.z_index = -5
		add_child(halo)
		_sconce_halos.append(halo)


func _build_far_layer() -> void:
	var iw: int = maxi(64, int(roundf(room_size.x / PIXEL_SCALE)))
	var ih: int = maxi(64, int(roundf(room_size.y / PIXEL_SCALE)))
	var sx_scale: float = room_size.x / float(iw)
	var sy_scale: float = room_size.y / float(ih)
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)

	var void_col := Color(0.014, 0.018, 0.028, 1.0)
	var deep_col := Color(0.032, 0.044, 0.064, 1.0)
	var mist_col := Color(0.115, 0.155, 0.205, 1.0)
	var spire_col := Color(0.022, 0.028, 0.040, 1.0)
	if theme == &"storage" or theme == &"arena":
		mist_col = Color(0.090, 0.165, 0.175, 1.0)
	elif theme == &"shaft":
		mist_col = Color(0.105, 0.145, 0.195, 1.0)

	var mists: PackedVector2Array = mist_centers
	if mists.is_empty():
		mists = PackedVector2Array([
			Vector2(room_size.x * 0.28, room_size.y * 0.42),
			Vector2(room_size.x * 0.72, room_size.y * 0.48),
		])

	# Convert mist centers to art-pixel coords
	var mist_px: Array[Vector2] = []
	for mc in mists:
		mist_px.append(Vector2(mc.x / sx_scale, mc.y / sy_scale))
	var mist_rad: float = minf(float(iw), float(ih)) * 0.52
	var rib_period: int = int(roundf((44.0 if theme == &"shaft" else 56.0) * DENSITY_LINEAR))
	var rib_w: int = maxi(5, int(roundf(5.0 * DENSITY_LINEAR)))

	for py in range(ih):
		var vy: float = float(py) / float(ih)
		for px in range(iw):
			var base: Color = void_col.lerp(deep_col, clampf(vy * 0.9, 0.0, 1.0))

			# Limbo radial mist glow pockets
			var m_val: float = 0.0
			for mpt in mist_px:
				var d: float = Vector2(float(px) - mpt.x, (float(py) - mpt.y) * 1.15).length()
				var fall: float = clampf(1.0 - d / mist_rad, 0.0, 1.0)
				m_val = maxf(m_val, fall * fall)

			# Fine ordered 4x4 Bayer dithered mist quantization at 3.7x pixel density
			var bayer: float = _bayer4(px, py)
			var q_m: float = floorf(m_val * 9.0 + bayer) / 9.0
			var col: Color = base.lerp(mist_col, clampf(q_m, 0.0, 0.92))

			# Distant silhouetted gothic spire/rib pillars in the mist
			var rx: int = px % rib_period
			if rx < rib_w or (rx == rib_w and (py % 3) == 0):
				col = col.lerp(spire_col, 0.55)

			img.set_pixel(px, py, col)

	# Hollow Knight inspired carved fossil-spiral medallions in the far wall
	var spiral_step: int = int(roundf(110.0 * DENSITY_LINEAR))
	var spiral_r: int = int(roundf(22.0 * DENSITY_LINEAR))
	var sx: int = int(roundf(54.0 * DENSITY_LINEAR))
	var margin_r: int = int(roundf(40.0 * DENSITY_LINEAR))
	while sx < iw - margin_r:
		var sy: int = int(float(ih) * (0.36 if ((sx / spiral_step) % 2 == 0) else 0.54))
		_draw_fossil_spiral(img, sx, sy, spiral_r, mist_col.lightened(0.08), spire_col)
		sx += spiral_step

	var spr := Sprite2D.new()
	spr.name = &"FarCavern"
	spr.texture = ImageTexture.create_from_image(img)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(sx_scale, sy_scale)
	spr.z_index = -10
	add_child(spr)


func _build_mid_layer() -> void:
	var iw: int = maxi(64, int(roundf(room_size.x / PIXEL_SCALE)))
	var ih: int = maxi(64, int(roundf(room_size.y / PIXEL_SCALE)))
	var sx_scale: float = room_size.x / float(iw)
	var sy_scale: float = room_size.y / float(ih)
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var arch_dark := Color(0.036, 0.046, 0.062, 1.0)
	var arch_rim := Color(0.095, 0.125, 0.165, 1.0)
	var chain_col := Color(0.048, 0.060, 0.078, 1.0)

	# Carved Gothic stone arches spaced across the midground
	var arch_span: int = int(roundf(96.0 * DENSITY_LINEAR))
	var ax: int = int(roundf(24.0 * DENSITY_LINEAR))
	var ax_end: int = iw - int(roundf(32.0 * DENSITY_LINEAR))
	var aw: int = int(roundf(64.0 * DENSITY_LINEAR))
	var arch_top: int = int(roundf((26.0 if theme != &"shaft" else 34.0) * DENSITY_LINEAR))
	var arch_rise: int = int(roundf(24.0 * DENSITY_LINEAR))
	var pillar_start: int = arch_top + int(roundf(22.0 * DENSITY_LINEAR))
	var pillar_end: int = ih - int(roundf(14.0 * DENSITY_LINEAR))
	var pillar_w: int = maxi(7, int(roundf(7.0 * DENSITY_LINEAR)))
	var ring_thick: int = maxi(5, int(roundf(5.0 * DENSITY_LINEAR)))
	while ax < ax_end:
		# Left & right fluted columns with fine 1px highlight edges
		for py in range(pillar_start, pillar_end):
			for dx in range(pillar_w):
				var c: Color = arch_rim if (dx == 0 or dx == pillar_w - 1) else arch_dark
				if ax + dx < iw:
					img.set_pixel(ax + dx, py, c)
				if ax + aw - 1 - dx < iw:
					img.set_pixel(ax + aw - 1 - dx, py, c)
		# Pointed gothic arch ring (higher angular steps for gap-free 3.7x curve)
		var half_w: float = float(aw) * 0.5
		for step_i in range(360):
			var rad: float = float(step_i) * PI / 360.0
			var cx: int = ax + int(roundf(half_w + cos(rad) * half_w))
			var cy: int = arch_top + arch_rise - int(roundf(sin(rad) * float(arch_rise)))
			for th in range(ring_thick):
				var px2: int = clampi(cx, 0, iw - 1)
				var py2: int = clampi(cy + th, 0, ih - 1)
				img.set_pixel(px2, py2, arch_rim if th == 0 else arch_dark)
		ax += arch_span

	# Sagging catenary cables / hanging chains between arches
	var cable_step: int = int(roundf(128.0 * DENSITY_LINEAR))
	var cx0: int = int(roundf(16.0 * DENSITY_LINEAR))
	var c_margin: int = int(roundf(40.0 * DENSITY_LINEAR))
	var rim_dark: Color = arch_rim.darkened(0.3)
	while cx0 < iw - c_margin:
		var span: int = mini(cable_step, iw - int(roundf(16.0 * DENSITY_LINEAR)) - cx0)
		var base_y: int = int(roundf(float(24 + ((cx0 * 13) % 30)) * DENSITY_LINEAR))
		var sag: float = (12.0 + float((cx0 * 7) % 14)) * DENSITY_LINEAR
		for dx in range(span):
			var u: float = float(dx) / maxf(float(span - 1), 1.0)
			var y_c: int = clampi(int(roundf(float(base_y) + 4.0 * sag * u * (1.0 - u))), 0, ih - 1)
			img.set_pixel(cx0 + dx, y_c, chain_col)
			if dx % 3 == 0 and y_c + 1 < ih:
				img.set_pixel(cx0 + dx, y_c + 1, rim_dark)
		cx0 += cable_step

	# Vertical dangling chains from ceiling
	var vchain_x: int = int(roundf(48.0 * DENSITY_LINEAR))
	var vchain_step: int = int(roundf(88.0 * DENSITY_LINEAR))
	var vchain_top: int = int(roundf(12.0 * DENSITY_LINEAR))
	var vchain_rim: Color = arch_rim.darkened(0.25)
	while vchain_x < iw - int(roundf(30.0 * DENSITY_LINEAR)):
		var clen: int = int(roundf(40.0 * DENSITY_LINEAR)) + ((vchain_x * 19) % maxi(int(roundf(48.0 * DENSITY_LINEAR)), ih / 3))
		for py in range(vchain_top, mini(ih - int(roundf(20.0 * DENSITY_LINEAR)), vchain_top + clen)):
			var link_off: int = 1 if (py % 4) < 2 else 0
			img.set_pixel(clampi(vchain_x + link_off, 0, iw - 1), py, chain_col)
			if py % 4 == 0 and vchain_x + 1 < iw:
				img.set_pixel(vchain_x + 1, py, vchain_rim)
		vchain_x += vchain_step

	var spr := Sprite2D.new()
	spr.name = &"MidArchitecture"
	spr.texture = ImageTexture.create_from_image(img)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(sx_scale, sy_scale)
	spr.z_index = -5
	add_child(spr)


func _build_lanterns() -> void:
	var pts: PackedVector2Array = lantern_positions
	if pts.is_empty():
		pts = PackedVector2Array([
			Vector2(room_size.x * 0.25, 110.0),
			Vector2(room_size.x * 0.72, 124.0),
		])

	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.75), Color(1.0, 1.0, 1.0, 0.0)])
	var ltex := GradientTexture2D.new()
	ltex.gradient = grad
	ltex.width = 128
	ltex.height = 128
	ltex.fill = GradientTexture2D.FILL_RADIAL
	ltex.fill_from = Vector2(0.5, 0.5)
	ltex.fill_to = Vector2(0.5, 0.0)

	for i in range(pts.size()):
		var pos: Vector2 = pts[i]
		var spr := Sprite2D.new()
		spr.name = StringName("Lantern_%d" % i)
		spr.texture = LANTERN_TEX
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.position = pos
		spr.scale = Vector2(1.5, 1.5)
		spr.z_index = -3
		add_child(spr)

		var lgt := PointLight2D.new()
		lgt.name = StringName("LanternLight_%d" % i)
		lgt.position = pos + Vector2(0.0, 18.0)
		lgt.color = Color(0.24, 0.90, 0.98, 1.0)
		lgt.energy = 0.62
		lgt.texture = ltex
		lgt.texture_scale = 2.4
		add_child(lgt)
		_lantern_lights.append(lgt)


func _build_spores() -> void:
	var particles := CPUParticles2D.new()
	particles.name = &"DriftingSpores"
	particles.position = room_size * 0.5
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	particles.emission_rect_extents = room_size * 0.48
	particles.amount = clampi(int(room_size.x * room_size.y / 32000.0), 18, 65)
	particles.lifetime = 7.5
	particles.preprocess = 4.0
	particles.gravity = Vector2(4.0, -7.0)
	particles.initial_velocity_min = 4.0
	particles.initial_velocity_max = 16.0
	particles.direction = Vector2(0.2, -1.0)
	particles.spread = 180.0
	particles.scale_amount_min = 1.2
	particles.scale_amount_max = 2.4
	particles.color = Color(0.32, 0.95, 1.0, 0.42)
	particles.z_index = 3
	add_child(particles)


func _build_foreground_frame() -> void:
	var iw: int = maxi(64, int(roundf(room_size.x / PIXEL_SCALE)))
	var ih: int = maxi(64, int(roundf(room_size.y / PIXEL_SCALE)))
	var sx_scale: float = room_size.x / float(iw)
	var sy_scale: float = room_size.y / float(ih)
	var inv_lin: float = 1.0 / DENSITY_LINEAR
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var fg := Color(0.008, 0.010, 0.015, 1.0)
	var vine_period: int = maxi(60, int(roundf(79.0 * DENSITY_LINEAR)))

	# Pitch-black Limbo jagged hanging ceiling stalactites & gnarled roots
	for px in range(iw):
		var nx: float = float(px) * (0.16 * inv_lin)
		var top_hang: int = int(roundf(maxf(0.0, (sin(nx) * 7.0 + sin(nx * 2.8) * 5.0 + cos(nx * 6.4) * 1.4 - 2.0) * DENSITY_LINEAR)))
		for py in range(mini(ih, top_hang)):
			img.set_pixel(px, py, fg)

		# Occasional thin gnarled dangling foreground vine/cable tendrils
		if (px % vine_period) == 11:
			var vlen: int = int(roundf(float(24 + ((px * 13) % 34)) * DENSITY_LINEAR))
			for py in range(mini(ih, vlen)):
				var sway: int = int(roundf(sin(float(py) * (0.22 * inv_lin)) * (2.0 * DENSITY_LINEAR)))
				img.set_pixel(clampi(px + sway, 0, iw - 1), py, fg)

		# Bottom foreground silhouetted debris mounds (Limbo framing)
		var bot_rise: int = int(roundf(maxf(0.0, (cos(nx * 0.9 + 1.2) * 6.0 + sin(nx * 3.1) * 3.0 + cos(nx * 7.2) * 1.0 - 1.5) * DENSITY_LINEAR)))
		for py in range(maxi(0, ih - bot_rise), ih):
			img.set_pixel(px, py, fg)

	var spr := Sprite2D.new()
	spr.name = &"ForegroundSilhouettes"
	spr.texture = ImageTexture.create_from_image(img)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(sx_scale, sy_scale)
	spr.z_index = 6
	add_child(spr)


func _draw_fossil_spiral(img: Image, cx: int, cy: int, max_r: int, rim: Color, shadow: Color) -> void:
	var iw: int = img.get_width()
	var ih: int = img.get_height()
	var steps: int = int(roundf(85.0 * DENSITY_LINEAR))
	for step in range(steps):
		var t: float = float(step) / float(maxi(1, steps - 1))
		var ang: float = t * TAU * 2.2
		var r: float = t * float(max_r)
		var px: int = cx + int(roundf(cos(ang) * r))
		var py: int = cy + int(roundf(sin(ang) * r))
		if px >= 1 and px < iw - 1 and py >= 1 and py < ih - 1:
			img.set_pixel(px, py, rim)
			img.set_pixel(px + 1, py + 1, shadow)


func _bayer4(x: int, y: int) -> float:
	var idx: int = (x & 3) + ((y & 3) << 2)
	const TABLE: Array[float] = [
		0.0, 8.0, 2.0, 10.0,
		12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0,
		15.0, 7.0, 13.0, 5.0,
	]
	return TABLE[idx] / 16.0
