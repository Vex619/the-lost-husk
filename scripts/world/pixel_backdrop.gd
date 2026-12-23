class_name PixelBackdrop
extends Node2D
## Renders a 3-plane Hollow Knight x Limbo pixel-retro environment:
## Far dithered Limbo mist + fossil spirals, Midground gothic bunker arches/chains/lanterns,
## Pitch-black jagged foreground framing silhouettes, and drifting cyan dust spores.

const PIXEL_SCALE: int = 4
const LANTERN_TEX: Texture2D = preload("res://assets/props/hanging_lantern.png")

@export var room_size: Vector2 = Vector2(1440.0, 800.0)
@export var theme: StringName = &"crypt"
@export var mist_centers: PackedVector2Array = PackedVector2Array()
@export var lantern_positions: PackedVector2Array = PackedVector2Array()
@export var tiled_bg_texture: Texture2D = null

var _lantern_lights: Array[PointLight2D] = []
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

	var iw: int = maxi(32, int(roundf(room_size.x / float(PIXEL_SCALE))))
	var ih: int = maxi(32, int(roundf(room_size.y / float(PIXEL_SCALE))))
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var top_cap: int = mini(22, int(float(ih) * 0.16))
	var stub_cap: int = int(float(ih) * 0.16)
	var edge_span: int = maxi(1, int(float(iw) * 0.22))
	var lip_top: int = maxi(0, ih - 18)

	for px in range(iw):
		var edge_dist: int = mini(px, iw - 1 - px)
		var edge_t: float = clampf(1.0 - float(edge_dist) / float(edge_span), 0.0, 1.0)
		var nx: float = float(px) * 0.21
		var jag: float = sin(nx) * 0.45 + sin(nx * 2.7 + 1.3) * 0.35 + cos(nx * 5.1) * 0.20
		var mid_hang: float = 6.0 + (jag * 0.5 + 0.5) * 6.0
		var edge_hang: float = 12.0 + (jag * 0.5 + 0.5) * 10.0
		var top_hang: int = clampi(int(roundf(lerpf(mid_hang, edge_hang, edge_t))), 0, top_cap)

		for py in range(mini(ih, top_hang)):
			var col: Color = c_void
			if py >= top_hang - 1:
				col = c_edge if (px % 5) != 0 else c_mid
			elif py >= top_hang - 3:
				col = c_mid
			elif py >= int(float(top_hang) * 0.45):
				col = c_deep
			img.set_pixel(px, py, col)

		# Sparse corroded rebar stubs hanging from lintels inside top ~16%
		if (px % 47) == 19 or (px % 73) == 9:
			var stub_len: int = 3 + ((px * 11) % 4)
			var stub_end: int = mini(stub_cap, top_hang + stub_len)
			for py in range(top_hang, stub_end):
				var scol: Color = c_edge if py == stub_end - 1 else c_mid
				img.set_pixel(px, py, scol)

		# Foreground lip strictly below walkable floor line (y = room_size.y - 72 .. room_size.y)
		for py in range(lip_top, ih):
			var lcol: Color = c_deep if (py == lip_top and (px % 4) != 0) or (py == lip_top + 1 and (px % 7) == 0) else c_void
			img.set_pixel(px, py, lcol)

	var lintel := Sprite2D.new()
	lintel.name = &"OxbloodForegroundLintel"
	lintel.texture = ImageTexture.create_from_image(img)
	lintel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	lintel.centered = false
	lintel.scale = Vector2(float(PIXEL_SCALE), float(PIXEL_SCALE))
	lintel.z_index = 6
	add_child(lintel)


func _build_far_layer() -> void:
	var iw: int = maxi(32, int(roundf(room_size.x / float(PIXEL_SCALE))))
	var ih: int = maxi(32, int(roundf(room_size.y / float(PIXEL_SCALE))))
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
		mist_px.append(mc / float(PIXEL_SCALE))
	var mist_rad: float = minf(float(iw), float(ih)) * 0.52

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

			# Ordered 4x4 Bayer dithered mist quantization (authentic pixel retro)
			var bayer: float = _bayer4(px, py)
			var q_m: float = floorf(m_val * 7.0 + bayer) / 7.0
			var col: Color = base.lerp(mist_col, clampf(q_m, 0.0, 0.92))

			# Distant silhouetted gothic spire/rib pillars in the mist
			var rib_period: int = 44 if theme == &"shaft" else 56
			var rx: int = px % rib_period
			if rx < 5 or (rx == 5 and (py % 3) == 0):
				col = col.lerp(spire_col, 0.55)

			img.set_pixel(px, py, col)

	# Hollow Knight inspired carved fossil-spiral medallions in the far wall
	var spiral_step: int = 110
	var sx: int = 54
	while sx < iw - 40:
		var sy: int = int(float(ih) * (0.36 if ((sx / spiral_step) % 2 == 0) else 0.54))
		_draw_fossil_spiral(img, sx, sy, 22, mist_col.lightened(0.08), spire_col)
		sx += spiral_step

	var spr := Sprite2D.new()
	spr.name = &"FarCavern"
	spr.texture = ImageTexture.create_from_image(img)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(float(PIXEL_SCALE), float(PIXEL_SCALE))
	spr.z_index = -10
	add_child(spr)


func _build_mid_layer() -> void:
	var iw: int = maxi(32, int(roundf(room_size.x / float(PIXEL_SCALE))))
	var ih: int = maxi(32, int(roundf(room_size.y / float(PIXEL_SCALE))))
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var arch_dark := Color(0.036, 0.046, 0.062, 1.0)
	var arch_rim := Color(0.095, 0.125, 0.165, 1.0)
	var chain_col := Color(0.048, 0.060, 0.078, 1.0)

	# Carved Gothic stone arches spaced across the midground
	var arch_span: int = 96
	var ax: int = 24
	while ax < iw - 32:
		var aw: int = 64
		var arch_top: int = 26 if theme != &"shaft" else 34
		var pillar_w: int = 7
		# Left & right fluted columns
		for py in range(arch_top + 22, ih - 14):
			for dx in range(pillar_w):
				var c: Color = arch_rim if (dx == 0 or dx == pillar_w - 1) else arch_dark
				if ax + dx < iw:
					img.set_pixel(ax + dx, py, c)
				if ax + aw - 1 - dx < iw:
					img.set_pixel(ax + aw - 1 - dx, py, c)
		# Pointed gothic arch ring
		var half_w: float = float(aw) * 0.5
		for deg in range(180):
			var rad: float = float(deg) * PI / 180.0
			var cx: int = ax + int(roundf(half_w + cos(rad) * half_w))
			var cy: int = arch_top + 24 - int(roundf(sin(rad) * 24.0))
			for th in range(5):
				var px2: int = clampi(cx, 0, iw - 1)
				var py2: int = clampi(cy + th, 0, ih - 1)
				img.set_pixel(px2, py2, arch_rim if th == 0 else arch_dark)
		ax += arch_span

	# Sagging catenary cables / hanging chains between arches (curved, never flat bars)
	var cable_step: int = 128
	var cx0: int = 16
	while cx0 < iw - 40:
		var span: int = mini(cable_step, iw - 16 - cx0)
		var base_y: int = 24 + ((cx0 * 13) % 30)
		var sag: float = 12.0 + float((cx0 * 7) % 14)
		for dx in range(span):
			var u: float = float(dx) / maxf(float(span - 1), 1.0)
			var y_c: int = clampi(int(roundf(float(base_y) + 4.0 * sag * u * (1.0 - u))), 0, ih - 1)
			img.set_pixel(cx0 + dx, y_c, chain_col)
			if dx % 3 == 0 and y_c + 1 < ih:
				img.set_pixel(cx0 + dx, y_c + 1, arch_rim.darkened(0.3))
		cx0 += cable_step

	# Vertical dangling chains from ceiling
	var vchain_x: int = 48
	while vchain_x < iw - 30:
		var clen: int = 40 + ((vchain_x * 19) % maxi(48, ih / 3))
		for py in range(12, mini(ih - 20, 12 + clen)):
			var link_off: int = 1 if (py % 4) < 2 else 0
			img.set_pixel(clampi(vchain_x + link_off, 0, iw - 1), py, chain_col)
			if py % 4 == 0 and vchain_x + 1 < iw:
				img.set_pixel(vchain_x + 1, py, arch_rim.darkened(0.25))
		vchain_x += 88

	var spr := Sprite2D.new()
	spr.name = &"MidArchitecture"
	spr.texture = ImageTexture.create_from_image(img)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(float(PIXEL_SCALE), float(PIXEL_SCALE))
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
	particles.scale_amount_min = 2.0
	particles.scale_amount_max = 4.0
	particles.color = Color(0.32, 0.95, 1.0, 0.42)
	particles.z_index = 3
	add_child(particles)


func _build_foreground_frame() -> void:
	var iw: int = maxi(32, int(roundf(room_size.x / float(PIXEL_SCALE))))
	var ih: int = maxi(32, int(roundf(room_size.y / float(PIXEL_SCALE))))
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var fg := Color(0.008, 0.010, 0.015, 1.0)

	# Pitch-black Limbo jagged hanging ceiling stalactites & gnarled roots
	for px in range(iw):
		var nx: float = float(px) * 0.16
		var top_hang: int = int(roundf(maxf(0.0, sin(nx) * 7.0 + sin(nx * 2.8) * 5.0 - 2.0)))
		for py in range(mini(ih, top_hang)):
			img.set_pixel(px, py, fg)

		# Occasional thin gnarled dangling foreground vine/cable tendrils
		if (px % 79) == 11:
			var vlen: int = 24 + ((px * 13) % 34)
			for py in range(mini(ih, vlen)):
				var sway: int = int(roundf(sin(float(py) * 0.22) * 2.0))
				img.set_pixel(clampi(px + sway, 0, iw - 1), py, fg)

		# Bottom foreground silhouetted debris mounds (Limbo framing)
		var bot_rise: int = int(roundf(maxf(0.0, cos(nx * 0.9 + 1.2) * 6.0 + sin(nx * 3.1) * 3.0 - 1.5)))
		for py in range(maxi(0, ih - bot_rise), ih):
			img.set_pixel(px, py, fg)

	var spr := Sprite2D.new()
	spr.name = &"ForegroundSilhouettes"
	spr.texture = ImageTexture.create_from_image(img)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(float(PIXEL_SCALE), float(PIXEL_SCALE))
	spr.z_index = 6
	add_child(spr)


func _draw_fossil_spiral(img: Image, cx: int, cy: int, max_r: int, rim: Color, shadow: Color) -> void:
	var iw: int = img.get_width()
	var ih: int = img.get_height()
	for step in range(85):
		var t: float = float(step) / 84.0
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
