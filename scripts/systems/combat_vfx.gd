class_name CombatVfx
extends RefCounted
## Reusable pixel-art combat VFX helper for sparks, telegraph glints, stagger halos, and debris.
## Strict GDScript 2.0 static typing, zero coroutines, safe runtime texture loading.

const HIT_SPARKS_PATH: String = "res://assets/art/ch01/vfx/hit_sparks_sheet.png"
const TELEGRAPH_GLINT_PATH: String = "res://assets/art/ch01/vfx/telegraph_glint_sheet.png"
const STAGGER_HALO_PATH: String = "res://assets/art/ch01/vfx/stagger_halo_sheet.png"
const DEBRIS_CHIPS_PATH: String = "res://assets/art/ch01/vfx/debris_chips_sheet.png"

const HIT_SPARKS_HFRAMES: int = 12
const TELEGRAPH_GLINT_HFRAMES: int = 8
const STAGGER_HALO_HFRAMES: int = 4
const DEBRIS_CHIPS_HFRAMES: int = 4

const TELEGRAPH_NAME: StringName = &"TelegraphGlint"
const STAGGER_HALO_NAME: StringName = &"StaggerHalo"


class HitSparkBurst extends Node2D:
	const SPRITE_FPS: float = 18.0
	const FLECK_GRAVITY: float = 520.0
	const FLECK_COUNT: int = 6

	var _sprite: Sprite2D = null
	var _base_frame: int = 0
	var _elapsed: float = 0.0
	var _sprite_duration: float = 4.0 / SPRITE_FPS
	var _flecks: Array[Dictionary] = []
	var _dir: Vector2 = Vector2.RIGHT
	var _palette: Array[Color] = []
	var _has_tex: bool = false

	func setup(tex: Texture2D, base_frame: int, dir: Vector2, scale_mult: float, palette: Array[Color]) -> void:
		z_index = 9
		_base_frame = base_frame
		_dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector2.RIGHT
		_palette = palette
		_has_tex = tex != null

		_sprite = Sprite2D.new()
		_sprite.name = &"SparkSprite"
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = HIT_SPARKS_HFRAMES
			_sprite.frame = _base_frame
		_sprite.rotation = _dir.angle()
		_sprite.scale = Vector2(scale_mult, scale_mult)
		add_child(_sprite)

		var base_ang: float = _dir.angle()
		for i in range(FLECK_COUNT):
			var spread: float = lerpf(-0.68, 0.68, float(i) / float(maxi(FLECK_COUNT - 1, 1)))
			var jitter: float = randf_range(-0.14, 0.14)
			var ang: float = base_ang + spread + jitter
			var spd: float = randf_range(135.0, 275.0) * clampf(scale_mult, 0.6, 1.5)
			var max_life: float = randf_range(0.24, 0.38)
			var col: Color = _palette[i % _palette.size()] if not _palette.is_empty() else Color("#D8E4DE")
			_flecks.append({
				"pos": Vector2.ZERO,
				"vel": Vector2.from_angle(ang) * spd,
				"size": 3.0 if (i % 2 == 0) else 2.0,
				"life": max_life,
				"max_life": max_life,
				"color": col,
			})
		queue_redraw()

	func _process(delta: float) -> void:
		_elapsed += delta
		if _sprite != null and _has_tex:
			if _elapsed < _sprite_duration:
				var frame_off: int = mini(int(_elapsed * SPRITE_FPS), 3)
				_sprite.frame = _base_frame + frame_off
			else:
				_sprite.visible = false

		var any_alive: bool = _has_tex and _elapsed < _sprite_duration
		var idx: int = _flecks.size() - 1
		while idx >= 0:
			var f: Dictionary = _flecks[idx]
			var life: float = float(f["life"]) - delta
			if life <= 0.0:
				_flecks.remove_at(idx)
			else:
				var vel: Vector2 = f["vel"] as Vector2
				vel.y += FLECK_GRAVITY * delta
				var pos: Vector2 = (f["pos"] as Vector2) + vel * delta
				f["life"] = life
				f["vel"] = vel
				f["pos"] = pos
				_flecks[idx] = f
				any_alive = true
			idx -= 1

		queue_redraw()
		if not any_alive and _elapsed >= _sprite_duration:
			queue_free()

	func _draw() -> void:
		if not _has_tex and _elapsed < _sprite_duration:
			var t: float = 1.0 - clampf(_elapsed / _sprite_duration, 0.0, 1.0)
			var c: Color = _palette[0] if not _palette.is_empty() else Color("#D8E4DE")
			c.a = t
			var r: float = roundf(8.0 + (1.0 - t) * 14.0)
			draw_rect(Rect2(Vector2(-r, -1.0), Vector2(r * 2.0, 2.0)), c)
			draw_rect(Rect2(Vector2(-1.0, -r), Vector2(2.0, r * 2.0)), c)
		for f: Dictionary in _flecks:
			var life: float = float(f["life"])
			var max_life: float = maxf(float(f["max_life"]), 0.001)
			var col: Color = f["color"] as Color
			col.a = clampf(life / max_life, 0.0, 1.0)
			var pos: Vector2 = f["pos"] as Vector2
			var sz: float = float(f["size"])
			draw_rect(Rect2(Vector2(roundf(pos.x), roundf(pos.y)), Vector2(sz, sz)), col)


class TelegraphGlintNode extends Node2D:
	var _sprite: Sprite2D = null
	var _base_frame: int = 0
	var _is_parryable: bool = true
	var _elapsed: float = 0.0
	var _duration: float = 0.42
	var _base_scale: float = 1.0
	var _has_tex: bool = false

	func setup(tex: Texture2D, local_offset: Vector2, is_parryable: bool, duration: float, scale_mult: float) -> void:
		position = Vector2(roundf(local_offset.x), roundf(local_offset.y))
		z_index = 10
		_is_parryable = is_parryable
		_base_frame = 0 if is_parryable else 4
		_duration = maxf(duration, 0.08)
		_base_scale = maxf(scale_mult, 0.25)
		_has_tex = tex != null
		set_meta(&"parryable", is_parryable)

		_sprite = Sprite2D.new()
		_sprite.name = &"GlintSprite"
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = TELEGRAPH_GLINT_HFRAMES
			_sprite.frame = _base_frame
		_sprite.scale = Vector2(_base_scale * 1.18, _base_scale * 1.18)
		add_child(_sprite)
		queue_redraw()

	func _process(delta: float) -> void:
		_elapsed += delta
		if _elapsed >= _duration:
			queue_free()
			return
		var ratio: float = clampf(_elapsed / _duration, 0.0, 0.999)
		var pulse: float = 1.18 - 0.22 * sin(ratio * PI)
		if ratio > 0.72:
			pulse *= lerpf(1.0, 0.65, (ratio - 0.72) / 0.28)
		if _sprite != null:
			if _has_tex:
				_sprite.frame = _base_frame + mini(int(ratio * 4.0), 3)
			_sprite.scale = Vector2(_base_scale * pulse, _base_scale * pulse)
		if not _has_tex:
			queue_redraw()

	func _draw() -> void:
		if _has_tex:
			return
		var ratio: float = clampf(_elapsed / _duration, 0.0, 1.0)
		var col: Color = Color("#38F5FF") if _is_parryable else Color("#A63434")
		col.a = 1.0 - ratio * 0.5
		var arm: float = roundf((12.0 + 6.0 * sin(ratio * PI)) * _base_scale)
		draw_rect(Rect2(Vector2(-arm, -2.0), Vector2(arm * 2.0, 4.0)), col)
		draw_rect(Rect2(Vector2(-2.0, -arm), Vector2(4.0, arm * 2.0)), col)


class StaggerHaloNode extends Node2D:
	const LOOP_FPS: float = 8.0

	var _sprite: Sprite2D = null
	var _base_offset: Vector2 = Vector2(0.0, -110.0)
	var _phase: float = 0.0
	var _has_tex: bool = false

	func setup(tex: Texture2D, local_offset: Vector2, scale_mult: float) -> void:
		z_index = 8
		_base_offset = local_offset
		position = Vector2(roundf(local_offset.x), roundf(local_offset.y))
		_has_tex = tex != null

		_sprite = Sprite2D.new()
		_sprite.name = &"HaloSprite"
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = STAGGER_HALO_HFRAMES
			_sprite.frame = 0
		_sprite.scale = Vector2(scale_mult, scale_mult)
		add_child(_sprite)
		queue_redraw()

	func update_placement(tex: Texture2D, local_offset: Vector2, scale_mult: float) -> void:
		_base_offset = local_offset
		if _sprite != null:
			if tex != null and not _has_tex:
				_sprite.texture = tex
				_sprite.hframes = STAGGER_HALO_HFRAMES
				_has_tex = true
			_sprite.scale = Vector2(scale_mult, scale_mult)

	func _process(delta: float) -> void:
		_phase += delta
		var hover_y: float = roundf(sin(_phase * 4.5) * 2.0)
		position = Vector2(roundf(_base_offset.x), roundf(_base_offset.y) + hover_y)
		if _sprite != null and _has_tex:
			_sprite.frame = int(floorf(_phase * LOOP_FPS)) % STAGGER_HALO_HFRAMES
		else:
			queue_redraw()

	func _draw() -> void:
		if _has_tex:
			return
		var col := Color("#38F5FF")
		for i in range(4):
			var ang: float = _phase * 3.2 + float(i) * (TAU * 0.25)
			var px: float = roundf(cos(ang) * 22.0)
			var py: float = roundf(sin(ang) * 6.0)
			draw_rect(Rect2(Vector2(px - 2.0, py - 2.0), Vector2(4.0, 4.0)), col)


class DebrisChipNode extends Node2D:
	const GRAVITY_ACCEL: float = 900.0

	var _sprite: Sprite2D = null
	var _vel: Vector2 = Vector2.ZERO
	var _spin_speed: float = 0.0
	var _life: float = 0.65
	var _max_life: float = 0.65
	var _tint: Color = Color.WHITE
	var _has_tex: bool = false

	func setup(tex: Texture2D, world_pos: Vector2, frame_idx: int, color_tint: Color) -> void:
		global_position = world_pos + Vector2(randf_range(-14.0, 14.0), randf_range(-8.0, 6.0))
		z_index = 7
		_vel = Vector2(randf_range(-190.0, 190.0), randf_range(-370.0, -140.0))
		_spin_speed = randf_range(-10.0, 10.0)
		_max_life = randf_range(0.55, 0.85)
		_life = _max_life
		_tint = color_tint
		_has_tex = tex != null

		_sprite = Sprite2D.new()
		_sprite.name = &"ChipSprite"
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.modulate = color_tint
		if tex != null:
			_sprite.texture = tex
			_sprite.hframes = DEBRIS_CHIPS_HFRAMES
			_sprite.frame = clampi(frame_idx, 0, DEBRIS_CHIPS_HFRAMES - 1)
		add_child(_sprite)
		queue_redraw()

	func _process(delta: float) -> void:
		_life -= delta
		if _life <= 0.0:
			queue_free()
			return
		_vel.y += GRAVITY_ACCEL * delta
		global_position += _vel * delta
		if _sprite != null:
			_sprite.rotation += _spin_speed * delta
			var fade_ratio: float = clampf(_life / (_max_life * 0.40), 0.0, 1.0)
			_sprite.modulate = Color(_tint.r, _tint.g, _tint.b, _tint.a * fade_ratio)
		if not _has_tex:
			queue_redraw()

	func _draw() -> void:
		if _has_tex:
			return
		var fade_ratio: float = clampf(_life / (_max_life * 0.40), 0.0, 1.0)
		var col := Color("#6D6A62") * _tint
		col.a = fade_ratio
		draw_rect(Rect2(Vector2(-3.0, -3.0), Vector2(6.0, 6.0)), col)


static func spawn_hit_sparks(
	parent: Node,
	world_pos: Vector2,
	kind: StringName = &"ichor",
	dir: Vector2 = Vector2.RIGHT,
	scale_mult: float = 1.0
) -> Node2D:
	if parent == null:
		return null
	var base_frame: int = 0
	var palette: Array[Color] = [Color("#A63434"), Color("#692125"), Color("#9A9484")]
	match kind:
		&"parry":
			base_frame = 4
			palette = [Color("#38F5FF"), Color("#D8E4DE"), Color("#9A9484")]
		&"concrete":
			base_frame = 8
			palette = [Color("#9A9484"), Color("#6D6A62"), Color("#46454B")]
		_:
			base_frame = 0
	var burst := HitSparkBurst.new()
	burst.name = &"HitSparks"
	burst.global_position = Vector2(roundf(world_pos.x), roundf(world_pos.y))
	parent.add_child(burst)
	burst.setup(_load_tex(HIT_SPARKS_PATH), base_frame, dir, scale_mult, palette)
	return burst


static func spawn_telegraph_glint(
	anchor: Node2D,
	local_offset: Vector2,
	is_parryable: bool,
	duration: float = 0.42,
	scale_mult: float = 1.0
) -> Node2D:
	if anchor == null:
		return null
	var existing: Node = anchor.get_node_or_null(NodePath(TELEGRAPH_NAME))
	if existing != null:
		existing.name = &"TelegraphGlintOld"
		existing.queue_free()
	var glint := TelegraphGlintNode.new()
	glint.name = TELEGRAPH_NAME
	anchor.add_child(glint)
	glint.setup(_load_tex(TELEGRAPH_GLINT_PATH), local_offset, is_parryable, duration, scale_mult)
	return glint


static func set_stagger_halo(
	anchor: Node2D,
	active: bool,
	local_offset: Vector2 = Vector2(0.0, -110.0),
	scale_mult: float = 1.0
) -> Node2D:
	if anchor == null:
		return null
	var existing: Node = anchor.get_node_or_null(NodePath(STAGGER_HALO_NAME))
	if not active:
		if existing != null:
			existing.queue_free()
		return null
	var tex: Texture2D = _load_tex(STAGGER_HALO_PATH)
	if existing is StaggerHaloNode:
		var halo_existing: StaggerHaloNode = existing as StaggerHaloNode
		halo_existing.update_placement(tex, local_offset, scale_mult)
		return halo_existing
	if existing != null:
		existing.name = &"StaggerHaloOld"
		existing.queue_free()
	var halo := StaggerHaloNode.new()
	halo.name = STAGGER_HALO_NAME
	anchor.add_child(halo)
	halo.setup(tex, local_offset, scale_mult)
	return halo


static func spawn_debris_burst(
	parent: Node,
	world_pos: Vector2,
	count: int = 6,
	color_tint: Color = Color.WHITE
) -> void:
	if parent == null or count <= 0:
		return
	var tex: Texture2D = _load_tex(DEBRIS_CHIPS_PATH)
	for i in range(count):
		var chip := DebrisChipNode.new()
		chip.name = &"DebrisChip"
		parent.add_child(chip)
		chip.setup(tex, world_pos, i % DEBRIS_CHIPS_HFRAMES, color_tint)


static func _load_tex(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D
