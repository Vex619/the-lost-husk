class_name CalcifiedParasite
extends CharacterBody2D
## Creaks-rule parasite: crawls freely along its horizontal track outside Light,
## calcifies inside active Light or combat trail into an inert pushable and
## standable counterweight block.
## Strictly typed GDScript 2.0, zero coroutines.

signal calcify_state_changed(calcified: bool)

const COL_OUTLINE: Color = Color(0.03, 0.03, 0.04, 1.0)
const COL_CALC_BODY: Color = Color(0.58, 0.63, 0.60, 1.0)
const COL_CALC_TOP: Color = Color(0.86, 0.90, 0.87, 1.0)
const COL_LIVE_BODY: Color = Color(0.28, 0.34, 0.32, 1.0)
const COL_LIVE_PALE: Color = Color(0.76, 0.82, 0.78, 1.0)

@export var body_size: Vector2 = Vector2(52.0, 44.0)
@export var crawl_speed: float = 78.0
@export var track_half_span: float = 120.0
@export var calcified_weight: float = 1.0
@export var push_speed: float = 135.0
@export var trail_threshold: float = 0.14

var _home_pos: Vector2 = Vector2.ZERO
var _calcified: bool = false
var _crawl_dir: float = 1.0
var _anim_time: float = 0.0
var _illumination_override: int = -1
var _xdir_cache: XDimensionDirector = null
var _ltm_cache: LightTrailManager = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	collision_layer = 1
	collision_mask = 1
	add_to_group(&"calcified_parasite")
	add_to_group(&"puzzle_weight")
	_home_pos = global_position
	_ensure_collider()
	_calcified = _compute_lit()
	queue_redraw()


func _physics_process(delta: float) -> void:
	_anim_time += delta
	var prev: bool = _calcified
	_calcified = _compute_lit()
	if _calcified != prev:
		_play_calcify_sfx(_calcified)
		calcify_state_changed.emit(_calcified)
		queue_redraw()

	if not is_on_floor():
		velocity.y = minf(velocity.y + get_gravity().y * delta, 900.0)
	else:
		velocity.y = 0.0

	if _calcified:
		velocity.x = move_toward(velocity.x, 0.0, 800.0 * delta)
		_handle_player_push(delta)
	else:
		var min_x: float = _home_pos.x - track_half_span
		var max_x: float = _home_pos.x + track_half_span
		if global_position.x <= min_x:
			_crawl_dir = 1.0
		elif global_position.x >= max_x:
			_crawl_dir = -1.0
		velocity.x = _crawl_dir * crawl_speed
		queue_redraw()

	move_and_slide()
	global_position.x = clampf(global_position.x, _home_pos.x - track_half_span, _home_pos.x + track_half_span)


func is_calcified() -> bool:
	return _calcified


func get_weight_units() -> float:
	return calcified_weight if _calcified else 0.0


func push_horizontal(dx: float) -> void:
	if not _calcified:
		return
	global_position.x = clampf(global_position.x + dx, _home_pos.x - track_half_span, _home_pos.x + track_half_span)
	queue_redraw()


func set_illumination_override(val: int) -> void:
	_illumination_override = val
	force_evaluate()


func force_evaluate() -> bool:
	var prev: bool = _calcified
	_calcified = _compute_lit()
	if _calcified != prev:
		calcify_state_changed.emit(_calcified)
	queue_redraw()
	return _calcified


func _handle_player_push(delta: float) -> void:
	var pl: Node2D = _find_player()
	if pl == null or not is_instance_valid(pl):
		return
	var dy: float = absf(pl.global_position.y - global_position.y)
	if dy > body_size.y + 18.0:
		return
	var dx: float = global_position.x - pl.global_position.x
	var touch_dist: float = body_size.x * 0.5 + 28.0
	if absf(dx) > touch_dist or absf(dx) < 8.0:
		return
	var pv: Variant = pl.get(&"velocity")
	if pv is Vector2:
		var pvel: Vector2 = pv as Vector2
		if absf(pvel.x) > 35.0 and pvel.x * dx > 0.0:
			push_horizontal(signf(dx) * push_speed * delta)


func _compute_lit() -> bool:
	if _illumination_override == 1:
		return true
	if _illumination_override == 0:
		return false
	var gs: Node = get_node_or_null("/root/GameState")
	var x_dim_on: bool = gs != null and bool(gs.get(&"x_dim_active"))
	if not x_dim_on:
		var xdir: XDimensionDirector = _get_xdir()
		if xdir != null and xdir.is_inside_safe_light(global_position):
			return true
		var pl: Node2D = _find_player()
		if pl != null and gs != null and float(pl.get(&"sanity")) > 0.0:
			var rad: float = maxf(float(gs.get(&"light_radius_px")), 0.0)
			if rad > 0.0 and global_position.distance_squared_to(pl.global_position + Vector2(0.0, -40.0)) <= rad * rad:
				return true
	var ltm: LightTrailManager = _get_ltm()
	if ltm != null and ltm.get_trail_illumination_at(global_position) >= trail_threshold:
		return true
	return false


func _ensure_collider() -> void:
	for ch: Node in get_children():
		if ch is CollisionShape2D:
			return
	var cs := CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = body_size
	cs.shape = rect
	cs.position = Vector2(0.0, -body_size.y * 0.5)
	add_child(cs)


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


func _play_calcify_sfx(calcified: bool) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", &"stone_scrape" if calcified else &"step_rot_01", global_position, -10.0, 0.05)


func _draw() -> void:
	var hw: float = body_size.x * 0.5
	var h: float = body_size.y
	if _calcified:
		# Inert flat-topped calcified counterweight block with stone brackets & weight chevron
		var r := Rect2(Vector2(-hw, -h), body_size)
		draw_rect(r.grow(1.0), COL_OUTLINE)
		draw_rect(r, COL_CALC_BODY)
		draw_rect(Rect2(Vector2(-hw + 2.0, -h + 2.0), Vector2(body_size.x - 4.0, 6.0)), COL_CALC_TOP)
		# Fracture cross-lines
		draw_line(Vector2(-hw + 8.0, -h + 10.0), Vector2(-2.0, -h + 22.0), COL_OUTLINE, 1.5)
		draw_line(Vector2(hw - 10.0, -h + 14.0), Vector2(6.0, -8.0), COL_OUTLINE, 1.5)
		# Downward weight chevron (non-color counterweight icon)
		draw_line(Vector2(-9.0, -h * 0.52), Vector2(0.0, -h * 0.30), COL_CALC_TOP, 2.5)
		draw_line(Vector2(0.0, -h * 0.30), Vector2(9.0, -h * 0.52), COL_CALC_TOP, 2.5)
		draw_line(Vector2(-10.0, -h * 0.22), Vector2(10.0, -h * 0.22), COL_CALC_TOP, 2.0)
	else:
		# Living wriggling parasite silhouette (clearly rounded & animated vs. square block)
		var wiggle: float = sin(_anim_time * 10.0) * 3.0
		var body_r := Rect2(Vector2(-hw + 3.0, -h * 0.68 + wiggle * 0.4), Vector2(body_size.x - 6.0, h * 0.48))
		draw_rect(body_r.grow(1.0), COL_OUTLINE)
		draw_rect(body_r, COL_LIVE_BODY)
		draw_rect(Rect2(Vector2(-hw + 7.0, -h * 0.62 + wiggle * 0.4), Vector2(10.0, 4.0)), COL_LIVE_PALE)
		draw_rect(Rect2(Vector2(4.0, -h * 0.62 - wiggle * 0.3), Vector2(10.0, 4.0)), COL_LIVE_PALE)
		for i: int in range(4):
			var lx: float = -hw + 10.0 + float(i) * 10.5
			var phase: float = sin(_anim_time * 12.0 + float(i) * 1.4) * 4.0
			draw_line(Vector2(lx, -h * 0.22), Vector2(lx + phase, 0.0), COL_LIVE_PALE, 2.0)
