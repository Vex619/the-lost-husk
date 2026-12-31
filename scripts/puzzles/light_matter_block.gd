class_name LightMatterBlock
extends StaticBody2D
## Light-as-matter bone wall (Closure rule): solid inside active Light or combat
## trail illumination, intangible in darkness. Bat sonar outlines true state
## using non-color geometry (X crosshatch = solid, hollow diamond = intangible).
## Strictly typed GDScript 2.0, zero coroutines.

signal solidity_changed(solid: bool)
signal sonar_outlined_changed(outlined: bool)

const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_BONE: Color = Color(0.70, 0.75, 0.72, 1.0)
const COL_BONE_LIGHT: Color = Color(0.88, 0.92, 0.89, 1.0)
const COL_SLATE: Color = Color(0.24, 0.28, 0.27, 1.0)
const COL_SONAR: Color = Color(0.22, 0.96, 1.0, 0.95)
const COL_GHOST: Color = Color(0.55, 0.62, 0.60, 0.48)

@export var block_size: Vector2 = Vector2(112.0, 28.0)
@export var sonar_reveal_radius: float = 420.0
@export var trail_threshold: float = 0.14
@export var show_water_ripples: bool = false
@export var require_dark_to_pass: bool = false

var _collider: CollisionShape2D = null
var _is_solid: bool = true
var _sonar_outlined: bool = false
var _sonar_hold_timer: float = 0.0
var _illumination_override: int = -1  # -1 auto, 0 forced dark, 1 forced lit
var _anim_time: float = 0.0
var _xdir_cache: XDimensionDirector = null
var _ltm_cache: LightTrailManager = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 1
	collision_mask = 0
	add_to_group(&"light_matter_block")
	add_to_group(&"sound_object")
	_ensure_collider()
	_is_solid = _compute_lit()
	_apply_collider_state(_is_solid)
	queue_redraw()


func _physics_process(delta: float) -> void:
	_anim_time += delta
	var prev_solid: bool = _is_solid
	_is_solid = _compute_lit()
	if _is_solid != prev_solid:
		_apply_collider_state(_is_solid)
		_play_toggle_sfx(_is_solid)
		solidity_changed.emit(_is_solid)
		queue_redraw()

	var player: Node2D = _find_player()
	var bat_near: bool = false
	if player != null and player.has_method(&"get_active_form"):
		if StringName(player.call(&"get_active_form")) == &"bat":
			if player.global_position.distance_to(global_position) <= sonar_reveal_radius:
				bat_near = true

	if bat_near:
		if not _sonar_outlined:
			_sonar_outlined = true
			_play_sonar_sfx()
			sonar_outlined_changed.emit(true)
		_sonar_hold_timer = 1.6
	elif _sonar_hold_timer > 0.0:
		_sonar_hold_timer = maxf(0.0, _sonar_hold_timer - delta)
		if _sonar_hold_timer <= 0.0 and _sonar_outlined:
			_sonar_outlined = false
			sonar_outlined_changed.emit(false)

	if show_water_ripples or _sonar_outlined:
		queue_redraw()


func is_solid() -> bool:
	return _is_solid


func is_sonar_outlined() -> bool:
	return _sonar_outlined


func ping_sonar() -> void:
	var was_outlined: bool = _sonar_outlined
	_sonar_outlined = true
	_sonar_hold_timer = 1.6
	if not was_outlined:
		_play_sonar_sfx()
		sonar_outlined_changed.emit(true)
	queue_redraw()


func set_illumination_override(val: int) -> void:
	_illumination_override = val
	force_evaluate()


func force_evaluate() -> bool:
	var prev: bool = _is_solid
	_is_solid = _compute_lit()
	_apply_collider_state(_is_solid)
	if _is_solid != prev:
		solidity_changed.emit(_is_solid)
	queue_redraw()
	return _is_solid


func _compute_lit() -> bool:
	var lit: bool = false
	var gs: Node = get_node_or_null("/root/GameState")
	var x_dim_on: bool = gs != null and bool(gs.get(&"x_dim_active"))
	if _illumination_override == 1:
		lit = true
	elif _illumination_override == 0:
		lit = false
	elif require_dark_to_pass:
		# X-Dimension-only secret gate: sealed while Light > 0, intangible at Zero-Light.
		return not x_dim_on
	else:
		if not x_dim_on:
			var xdir: XDimensionDirector = _get_xdir()
			if xdir != null:
				lit = xdir.is_inside_safe_light(global_position)
			else:
				var pl: Node2D = _find_player()
				if pl != null and gs != null and float(pl.get(&"sanity")) > 0.0:
					var rad: float = maxf(float(gs.get(&"light_radius_px")), 0.0)
					var center: Vector2 = pl.global_position + Vector2(0.0, -40.0)
					lit = rad > 0.0 and global_position.distance_squared_to(center) <= rad * rad
		if not lit:
			var ltm: LightTrailManager = _get_ltm()
			if ltm != null and ltm.get_trail_illumination_at(global_position) >= trail_threshold:
				lit = true
	return (not lit) if require_dark_to_pass else lit


func _apply_collider_state(solid: bool) -> void:
	collision_layer = 1 if solid else 0
	if _collider != null:
		_collider.set_deferred(&"disabled", not solid)
		_collider.disabled = not solid


func _ensure_collider() -> void:
	var existing: Node = get_node_or_null("CollisionShape2D")
	if existing is CollisionShape2D:
		_collider = existing as CollisionShape2D
		return
	_collider = CollisionShape2D.new()
	_collider.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = block_size
	_collider.shape = rect
	add_child(_collider)


func _get_xdir() -> XDimensionDirector:
	if _xdir_cache != null and is_instance_valid(_xdir_cache):
		return _xdir_cache
	var cur: Node = get_parent()
	while cur != null:
		if cur.has_method(&"get_x_dimension_director"):
			var d: Variant = cur.call(&"get_x_dimension_director")
			if d is XDimensionDirector:
				_xdir_cache = d as XDimensionDirector
				return _xdir_cache
		var ch: Node = cur.get_node_or_null("XDimensionDirector")
		if ch is XDimensionDirector:
			_xdir_cache = ch as XDimensionDirector
			return _xdir_cache
		cur = cur.get_parent()
	return null


func _get_ltm() -> LightTrailManager:
	if _ltm_cache != null and is_instance_valid(_ltm_cache):
		return _ltm_cache
	_ltm_cache = LightTrailManager.get_for_node(self)
	return _ltm_cache


func _find_player() -> Node2D:
	var p: Node = get_parent()
	if p != null:
		var cand: Node2D = p.get_node_or_null("Player") as Node2D
		if cand != null:
			return cand
	if is_inside_tree() and get_tree() != null:
		return get_tree().get_first_node_in_group(&"player") as Node2D
	return null


func _play_toggle_sfx(solid: bool) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"step_stone_01" if solid else &"stone_scrape", global_position, -12.0, 0.05)


func _play_sonar_sfx() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"mv_sonar_echo", global_position, -10.0, 0.04)


func _draw() -> void:
	var hw: float = block_size.x * 0.5
	var hh: float = block_size.y * 0.5
	var r := Rect2(Vector2(-hw, -hh), block_size)

	if _is_solid:
		draw_rect(r.grow(1.0), COL_OUTLINE)
		draw_rect(r, COL_SLATE)
		draw_rect(Rect2(Vector2(-hw + 2.0, -hh + 2.0), Vector2(block_size.x - 4.0, 5.0)), COL_BONE_LIGHT)
		draw_rect(Rect2(Vector2(-hw + 2.0, hh - 5.0), Vector2(block_size.x - 4.0, 3.0)), COL_BONE)
		# Ribbed bone structural bars (non-color solid silhouette cue)
		var x: float = -hw + 14.0
		while x < hw - 10.0:
			draw_rect(Rect2(Vector2(roundf(x), -hh + 6.0), Vector2(4.0, block_size.y - 11.0)), COL_BONE)
			x += 22.0
		# Thick corner brackets
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var cx: float = sx * hw
				var cy: float = sy * hh
				draw_line(Vector2(cx, cy), Vector2(cx - sx * 10.0, cy), COL_BONE_LIGHT, 2.0)
				draw_line(Vector2(cx, cy), Vector2(cx, cy - sy * 8.0), COL_BONE_LIGHT, 2.0)
		if show_water_ripples:
			var rip_t: float = fposmod(_anim_time * 0.85, 1.0)
			var rip_a: float = (1.0 - rip_t) * 0.65
			draw_arc(Vector2(0.0, hh + 6.0), 14.0 + rip_t * 36.0, 0.15, PI - 0.15, 18, Color(0.75, 0.86, 0.84, rip_a), 2.0)
	else:
		# Dashed hollow outline + open chevron gap ticks (non-color intangible cue)
		var step: float = 14.0
		var tx: float = -hw
		while tx < hw:
			var seg_end: float = minf(tx + 7.0, hw)
			draw_line(Vector2(tx, -hh), Vector2(seg_end, -hh), COL_GHOST, 2.0)
			draw_line(Vector2(tx, hh), Vector2(seg_end, hh), COL_GHOST, 2.0)
			tx += step
		var ty: float = -hh
		while ty < hh:
			var seg_y: float = minf(ty + 6.0, hh)
			draw_line(Vector2(-hw, ty), Vector2(-hw, seg_y), COL_GHOST, 2.0)
			draw_line(Vector2(hw, ty), Vector2(hw, seg_y), COL_GHOST, 2.0)
			ty += step
		draw_line(Vector2(-10.0, -4.0), Vector2(0.0, 4.0), COL_GHOST, 1.5)
		draw_line(Vector2(0.0, 4.0), Vector2(10.0, -4.0), COL_GHOST, 1.5)
		if show_water_ripples:
			var drift: float = fposmod(_anim_time * 1.1, 1.0) * 10.0
			draw_line(Vector2(-24.0, hh + 6.0 + drift), Vector2(-10.0, hh + 6.0 + drift), COL_GHOST, 1.5)
			draw_line(Vector2(10.0, hh + 6.0 + drift), Vector2(24.0, hh + 6.0 + drift), COL_GHOST, 1.5)

	if _sonar_outlined:
		var pulse_a: float = 0.65 + 0.30 * sin(_anim_time * 6.0)
		var sc := Color(COL_SONAR.r, COL_SONAR.g, COL_SONAR.b, pulse_a)
		draw_rect(r.grow(3.0), sc, false, 2.0)
		if _is_solid:
			# Distinct X crosshatch glyph = TRUE SOLID
			draw_line(Vector2(-8.0, -8.0), Vector2(8.0, 8.0), sc, 2.0)
			draw_line(Vector2(-8.0, 8.0), Vector2(8.0, -8.0), sc, 2.0)
		else:
			# Distinct hollow diamond glyph = TRUE INTANGIBLE
			var d := PackedVector2Array([
				Vector2(0.0, -9.0),
				Vector2(9.0, 0.0),
				Vector2(0.0, 9.0),
				Vector2(-9.0, 0.0),
			])
			draw_polyline(PackedVector2Array([d[0], d[1], d[2], d[3], d[0]]), sc, 2.0)
