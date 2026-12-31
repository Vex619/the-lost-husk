class_name GreyboxSolid
extends StaticBody2D
## Procedurally sculpts crisp high-density pixel-retro Hollow Knight x Limbo cavern
## & ruined bunker terrain for every child RectangleShape2D (zero flat blocks).
## Upgraded to 3.7x pixels per unit area (sqrt(3.7) linear density) with fine 1px stonework.

const DENSITY_AREA_MULT: float = 3.7
const DENSITY_LINEAR: float = 1.9235384
const PIXEL_SCALE: float = 4.0 / DENSITY_LINEAR
const TERRAIN_STORY_SHADER: Shader = preload("res://shaders/terrain_surface_storytelling.gdshader")

var _shared_terrain_mat: ShaderMaterial = null

@export var palette_preset: StringName = &""
@export var rock_dark: Color = Color(0.031, 0.035, 0.043, 1.0)        # #08090B ossuary stonework
@export var rock_mid: Color = Color(0.059, 0.067, 0.067, 1.0)         # #0F1111 fractured slate
@export var stone_top: Color = Color(0.106, 0.125, 0.118, 1.0)        # #1B201E top-edge rim
@export var stone_highlight: Color = Color(0.173, 0.196, 0.188, 1.0)  # #2C3230 faint sunken-city rim
@export var crack_color: Color = Color(0.016, 0.020, 0.024, 1.0)      # #040506 deep fissure


func _ready() -> void:
	if palette_preset == &"oxblood":
		rock_dark = Color(0.047, 0.024, 0.035, 1.0)       # #0C0609
		rock_mid = Color(0.090, 0.039, 0.059, 1.0)        # #170A0F
		stone_top = Color(0.133, 0.188, 0.169, 1.0)       # #22302B
		stone_highlight = Color(0.196, 0.259, 0.231, 1.0) # #32423B
		crack_color = Color(0.016, 0.012, 0.020, 1.0)     # #040305
	_build_shared_terrain_material()
	_build_sculpted_meshes()


func _build_shared_terrain_material() -> void:
	_shared_terrain_mat = ShaderMaterial.new()
	_shared_terrain_mat.shader = TERRAIN_STORY_SHADER
	var wet_y: float = 720.0
	var damp_str: float = 0.44
	var rim_col: Color = Color(0.490, 0.522, 0.482, 1.0)
	var parent_node: Node = get_parent()
	if parent_node != null:
		var atmo: Node = parent_node.get_node_or_null("BunkerAtmosphere")
		if atmo != null:
			var wy: float = float(atmo.get(&"wet_floor_world_y"))
			if wy > 0.0:
				wet_y = wy
		var pb: Node = parent_node.get_node_or_null("PixelBackdrop")
		if pb != null:
			var th: StringName = StringName(pb.get(&"theme"))
			match th:
				&"ice_glacier":
					rim_col = Color(0.62, 0.80, 0.86, 1.0)
					damp_str = 0.30
				&"blood_moon_sky":
					rim_col = Color(0.62, 0.34, 0.36, 1.0)
					damp_str = 0.26
				&"lake_water":
					rim_col = Color(0.42, 0.68, 0.66, 1.0)
					damp_str = 0.56
				_:
					pass
	_shared_terrain_mat.set_shader_parameter(&"wet_floor_y", wet_y)
	_shared_terrain_mat.set_shader_parameter(&"damp_strength", damp_str)
	_shared_terrain_mat.set_shader_parameter(&"rim_tint", rim_col)


func _build_sculpted_meshes() -> void:
	for existing in get_children():
		if existing.name.begins_with("Sculpt_"):
			existing.queue_free()

	var idx: int = 0
	for child in get_children():
		if not (child is CollisionShape2D):
			continue
		var cs: CollisionShape2D = child as CollisionShape2D
		if not (cs.shape is RectangleShape2D):
			continue
		var rect_shape: RectangleShape2D = cs.shape as RectangleShape2D
		var spr: Sprite2D = _create_sculpted_sprite(cs.position, rect_shape.size, idx)
		spr.name = StringName("Sculpt_%d" % idx)
		add_child(spr)
		idx += 1


func _create_sculpted_sprite(center_pos: Vector2, world_size: Vector2, seed_idx: int) -> Sprite2D:
	var is_ceiling: bool = center_pos.y <= 90.0 and world_size.x > world_size.y
	var is_wall: bool = world_size.y >= world_size.x * 1.15
	var is_platform: bool = (not is_wall) and (not is_ceiling) and world_size.y <= 110.0 and world_size.x < 1200.0

	var cw: int = maxi(8, int(roundf(world_size.x / PIXEL_SCALE)))
	var ch: int = maxi(8, int(roundf(world_size.y / PIXEL_SCALE)))
	var sx: float = world_size.x / float(cw)
	var sy: float = world_size.y / float(ch)

	var pad_top: int = int(roundf(4.0 * DENSITY_LINEAR)) if not is_ceiling else 0
	var pad_bot: int = int(roundf((11.0 if (is_platform or is_ceiling) else 2.0) * DENSITY_LINEAR))
	var pad_side: int = int(roundf(4.0 * DENSITY_LINEAR))

	var iw: int = cw + pad_side * 2
	var ih: int = ch + pad_top + pad_bot
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var seed_off: float = float(seed_idx * 37) + center_pos.x * 0.013 + center_pos.y * 0.017
	var inv_lin: float = 1.0 / DENSITY_LINEAR
	var slab_period: int = maxi(10, int(roundf(13.0 * DENSITY_LINEAR)))
	var wall_seam_period: int = maxi(8, int(roundf(9.0 * DENSITY_LINEAR)))
	var crust_depth: int = maxi(5, int(roundf(3.0 * DENSITY_LINEAR)))
	var rim_w: int = maxi(4, int(roundf(2.0 * DENSITY_LINEAR)))
	var taper_span: int = maxi(4, int(roundf(3.0 * DENSITY_LINEAR)))
	var end_fade_span: float = 7.0 * DENSITY_LINEAR
	var side_margin: int = maxi(2, int(roundf(1.0 * DENSITY_LINEAR)))
	var tuft_edge: int = maxi(5, int(roundf(3.0 * DENSITY_LINEAR)))
	var fine_rock_shade: Color = rock_mid.darkened(0.35)
	var tuft_col: Color = stone_top.darkened(0.45)

	for px in range(iw):
		var lx: int = px - pad_side
		var nx: float = float(px) * (0.19 * inv_lin) + seed_off
		var edge_dist_x: int = mini(lx, cw - 1 - lx)

		# Organic side taper on floating platforms
		if is_platform and (lx < -side_margin or lx > cw + side_margin - 1):
			continue

		var top_y: int = pad_top
		if is_ceiling:
			top_y = 0
		elif is_wall:
			top_y = pad_top
		else:
			# Fine 1-2px chiseled stone unevenness on top edge, keeping collider flush
			var h_coarse: float = _hash1(floorf(float(px) * inv_lin) + seed_off)
			var h_fine: float = _hash1(float(px) * 1.13 + seed_off * 1.7)
			var bump: int = (2 if h_coarse > 0.72 else 0) + (1 if h_fine > 0.78 else 0)
			top_y = maxi(0, pad_top - bump)
			if (is_platform or cw < int(roundf(120.0 * DENSITY_LINEAR))) and edge_dist_x < taper_span:
				top_y += (taper_span - edge_dist_x)

		var bot_y: int = pad_top + ch - 1
		if is_platform or is_ceiling:
			# Jagged Hollow-Knight stalactites with fine sub-pixel serration
			var wave: float = (
				sin(nx * 1.15) * 0.42
				+ sin(nx * 2.9 + 1.4) * 0.32
				+ cos(nx * 5.3 + seed_off) * 0.16
				+ sin(nx * 9.7 + seed_off * 2.1) * 0.10
			)
			var spike: int = int(roundf(clampf((wave * 0.5 + 0.5) * float(pad_bot), 1.0, float(pad_bot))))
			if is_platform:
				var end_fade: float = clampf(float(edge_dist_x + side_margin * 2) / end_fade_span, 0.0, 1.0)
				spike = int(roundf(float(spike) * end_fade))
			bot_y = mini(ih - 1, pad_top + ch - 1 + spike)

		for py in range(top_y, bot_y + 1):
			# Jagged rock edge carving on walls
			if is_wall:
				var ny: float = float(py) * (0.22 * inv_lin) + seed_off
				var w_jut: int = int(roundf((sin(ny) * 0.46 + sin(ny * 2.7) * 0.34 + cos(ny * 5.8) * 0.20) * (3.0 * DENSITY_LINEAR)))
				if lx < w_jut - side_margin or lx > cw - 1 - w_jut + side_margin:
					continue

			var depth_from_top: int = py - top_y
			var col: Color = rock_dark

			if not is_ceiling and not is_wall and depth_from_top <= crust_depth:
				# Chiseled flagstone paving crust with crisp 1px mortar joints & bevel
				var slab_mod: int = (px + int(seed_off)) % slab_period
				var slab_seam: bool = slab_mod == 0
				var bevel_edge: bool = slab_mod == 1 or slab_mod == slab_period - 1
				if slab_seam and depth_from_top <= crust_depth - 1:
					col = crack_color
				elif depth_from_top == 0:
					col = stone_highlight if _hash1(float(px) * 1.7 + seed_off) > 0.32 else stone_top
				elif depth_from_top == 1:
					col = stone_highlight if (bevel_edge and _hash1(float(px) + float(py)) > 0.5) else stone_top
				elif depth_from_top <= 3:
					col = stone_top if _hash2(float(px), float(py)) > 0.68 else rock_mid
				else:
					col = crack_color if (depth_from_top == crust_depth and _hash1(float(px) * 2.3) > 0.76) else rock_mid
			elif is_wall and (lx <= rim_w or lx >= cw - 1 - rim_w):
				# Cold moonlit vertical cliff rim with crisp 1px masonry courses
				var h_seam: bool = ((py + int(seed_off)) % wall_seam_period) == 0
				var outer_edge: bool = lx <= 1 or lx >= cw - 2
				col = crack_color if h_seam else (stone_top if outer_edge else rock_mid)
			else:
				# Interior stratified rock & fine carved masonry veins
				var strata: float = sin(float(py) * (0.45 * inv_lin) + sin(nx * 0.7) * 1.8)
				var micro_strata: float = sin(float(py) * 0.95 + float(px) * 0.14 + seed_off)
				var grain: float = _hash2(float(px) + seed_off, float(py))
				if strata > 0.52 and grain > 0.42:
					col = rock_mid
				elif micro_strata > 0.86 and grain > 0.65:
					col = rock_mid
				elif grain < 0.065:
					col = crack_color
				elif py >= bot_y - 1 and (is_platform or is_ceiling):
					col = fine_rock_shade
				else:
					col = rock_dark

			img.set_pixel(px, py, col)

		# Fine Limbo grass/wire/rubble tufts on walkable top
		if not is_wall and not is_ceiling and edge_dist_x > tuft_edge:
			var tuft_rng: float = _hash1(float(px) * 3.1 + seed_off)
			if tuft_rng > 0.935 and pad_top >= 5:
				var th: int = 4 if tuft_rng > 0.978 else (3 if tuft_rng > 0.955 else 2)
				for ty in range(1, mini(pad_top, th + 1)):
					img.set_pixel(px, pad_top - ty, tuft_col)

	var tex: ImageTexture = ImageTexture.create_from_image(img)
	var spr := Sprite2D.new()
	spr.texture = tex
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(sx, sy)
	if _shared_terrain_mat != null:
		spr.material = _shared_terrain_mat
	var top_left: Vector2 = center_pos - world_size * 0.5
	spr.position = top_left - Vector2(float(pad_side) * sx, float(pad_top) * sy)
	return spr


func _hash1(v: float) -> float:
	var s: float = sin(v * 127.1 + 311.7) * 43758.5453
	return s - floorf(s)


func _hash2(x: float, y: float) -> float:
	var s: float = sin(x * 127.1 + y * 311.7) * 43758.5453
	return s - floorf(s)
