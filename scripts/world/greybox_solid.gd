class_name GreyboxSolid
extends StaticBody2D
## Procedurally sculpts crisp pixel-retro Hollow Knight x Limbo cavern & ruined
## bunker terrain for every child RectangleShape2D (zero flat blocks).

const PIXEL_SCALE: int = 4

@export var palette_preset: StringName = &""
@export var rock_dark: Color = Color(0.031, 0.035, 0.043, 1.0)        # #08090B ossuary stonework
@export var rock_mid: Color = Color(0.059, 0.067, 0.067, 1.0)         # #0F1111 fractured slate
@export var stone_top: Color = Color(0.106, 0.125, 0.118, 1.0)        # #1B201E 2px top-edge rim
@export var stone_highlight: Color = Color(0.173, 0.196, 0.188, 1.0)  # #2C3230 faint sunken-city rim
@export var crack_color: Color = Color(0.016, 0.020, 0.024, 1.0)      # #040506 deep fissure


func _ready() -> void:
	if palette_preset == &"oxblood":
		rock_dark = Color(0.047, 0.024, 0.035, 1.0)       # #0C0609
		rock_mid = Color(0.090, 0.039, 0.059, 1.0)        # #170A0F
		stone_top = Color(0.133, 0.188, 0.169, 1.0)       # #22302B
		stone_highlight = Color(0.196, 0.259, 0.231, 1.0) # #32423B
		crack_color = Color(0.016, 0.012, 0.020, 1.0)     # #040305
	_build_sculpted_meshes()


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

	var cw: int = maxi(4, int(roundf(world_size.x / float(PIXEL_SCALE))))
	var ch: int = maxi(4, int(roundf(world_size.y / float(PIXEL_SCALE))))

	var pad_top: int = 4 if not is_ceiling else 0
	var pad_bot: int = 11 if (is_platform or is_ceiling) else 2
	var pad_side: int = 4

	var iw: int = cw + pad_side * 2
	var ih: int = ch + pad_top + pad_bot
	var img: Image = Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var seed_off: float = float(seed_idx * 37) + center_pos.x * 0.013 + center_pos.y * 0.017

	for px in range(iw):
		var lx: int = px - pad_side
		var nx: float = float(px) * 0.19 + seed_off
		var edge_dist_x: int = mini(lx, cw - 1 - lx)

		# Organic side taper on floating platforms
		if is_platform and (lx < -1 or lx > cw):
			continue

		var top_y: int = pad_top
		if is_ceiling:
			top_y = 0
		elif is_wall:
			top_y = pad_top
		else:
			# Subtle 1px stone unevenness on top edge, keeping collider flush
			var bump: int = 1 if _hash1(float(px) + seed_off) > 0.72 else 0
			top_y = pad_top - bump
			if (is_platform or cw < 120) and edge_dist_x < 3:
				top_y += (3 - edge_dist_x)

		var bot_y: int = pad_top + ch - 1
		if is_platform or is_ceiling:
			# Jagged Hollow-Knight stalactites and eroded hanging rock underside
			var wave: float = (
				sin(nx * 1.15) * 0.45
				+ sin(nx * 2.9 + 1.4) * 0.35
				+ cos(nx * 5.3 + seed_off) * 0.20
			)
			var spike: int = int(roundf(clampf((wave * 0.5 + 0.5) * float(pad_bot), 1.0, float(pad_bot))))
			if is_platform:
				var end_fade: float = clampf(float(edge_dist_x + 2) / 7.0, 0.0, 1.0)
				spike = int(roundf(float(spike) * end_fade))
			bot_y = mini(ih - 1, pad_top + ch - 1 + spike)

		for py in range(top_y, bot_y + 1):
			# Jagged rock edge carving on walls
			if is_wall:
				var ny: float = float(py) * 0.22 + seed_off
				var w_jut: int = int(roundf((sin(ny) * 0.5 + sin(ny * 2.7) * 0.35) * 3.0))
				if lx < w_jut - 1 or lx > cw - 1 - w_jut + 1:
					continue

			var depth_from_top: int = py - top_y
			var col: Color = rock_dark

			if not is_ceiling and not is_wall and depth_from_top <= 3:
				# Chiseled flagstone paving crust with mortar joints
				var slab_seam: bool = ((px + int(seed_off)) % 13) == 0
				if slab_seam and depth_from_top <= 2:
					col = crack_color
				elif depth_from_top == 0:
					col = stone_highlight if _hash1(float(px) * 1.7 + seed_off) > 0.35 else stone_top
				elif depth_from_top == 1:
					col = stone_top
				else:
					col = rock_mid
			elif is_wall and (lx <= 2 or lx >= cw - 3):
				# Cold moonlit vertical cliff rim
				var h_seam: bool = ((py + int(seed_off)) % 9) == 0
				col = crack_color if h_seam else (stone_top if (lx == 0 or lx == cw - 1) else rock_mid)
			else:
				# Interior stratified rock & carved masonry veins
				var strata: float = sin(float(py) * 0.45 + sin(nx * 0.7) * 1.8)
				var grain: float = _hash2(float(px) + seed_off, float(py))
				if strata > 0.55 and grain > 0.45:
					col = rock_mid
				elif grain < 0.08:
					col = crack_color
				elif py == bot_y and (is_platform or is_ceiling):
					col = rock_mid.darkened(0.35)
				else:
					col = rock_dark

			img.set_pixel(px, py, col)

		# Occasional tiny dark Limbo grass/wire/rubble tufts on walkable top
		if not is_wall and not is_ceiling and edge_dist_x > 3:
			var tuft_rng: float = _hash1(float(px) * 3.1 + seed_off)
			if tuft_rng > 0.91 and pad_top >= 3:
				var th: int = 2 if tuft_rng > 0.96 else 1
				for ty in range(1, th + 1):
					img.set_pixel(px, pad_top - ty, stone_top.darkened(0.45))

	var tex: ImageTexture = ImageTexture.create_from_image(img)
	var spr := Sprite2D.new()
	spr.texture = tex
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.centered = false
	spr.scale = Vector2(float(PIXEL_SCALE), float(PIXEL_SCALE))
	var top_left: Vector2 = center_pos - world_size * 0.5
	spr.position = top_left - Vector2(float(pad_side * PIXEL_SCALE), float(pad_top * PIXEL_SCALE))
	return spr


func _hash1(v: float) -> float:
	var s: float = sin(v * 127.1 + 311.7) * 43758.5453
	return s - floorf(s)


func _hash2(x: float, y: float) -> float:
	var s: float = sin(x * 127.1 + y * 311.7) * 43758.5453
	return s - floorf(s)
