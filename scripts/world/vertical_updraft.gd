class_name VerticalUpdraft
extends Area2D
## Rising thermal/vent shaft lifting the player (and supercharging Bat Form).
## Origin (0, 0) is the bottom center of the updraft column.
## Strict GDScript 2.0 static typing, zero coroutines.

const TEX_VENT_PATH: String = "res://assets/art/ch01/metroidvania/updraft_vent_sheet.png"
const HFRAMES: int = 4
const ANIM_FPS: float = 8.0
const COL_AIR_SOFT: Color = Color("#9CB8B2")
const COL_AIR_CYAN: Color = Color("#38F5FF")
const COL_GRATE: Color = Color("#46454B")
const COL_GRATE_DARK: Color = Color("#121316")

@export var column_width: float = 96.0
@export var column_height: float = 440.0
@export var lift_acceleration: float = 1650.0
@export var max_upward_speed: float = -460.0
@export var bat_lift_bonus: float = 1.35
@export var required_flag: StringName = &""

var _vent_sprite: Sprite2D = null
var _particles: CPUParticles2D = null
var _has_tex: bool = false
var _anim_time: float = 0.0
var _overlapping_players: Array[Node2D] = []
var _gust_cd: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	monitoring = true
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"mv_updraft")
	_ensure_collider()
	_build_visual()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	if not required_flag.is_empty():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_signal(&"flag_changed"):
			var cb: Callable = Callable(self, &"_on_flag_changed")
			if not gs.is_connected(&"flag_changed", cb):
				gs.connect(&"flag_changed", cb)
	_sync_active_visuals()
	queue_redraw()


func _physics_process(delta: float) -> void:
	_gust_cd = maxf(0.0, _gust_cd - delta)
	var active: bool = is_active()
	if active:
		_anim_time += delta
		if _vent_sprite != null and _has_tex:
			_vent_sprite.frame = int(floorf(_anim_time * ANIM_FPS)) % HFRAMES
		queue_redraw()
	elif _vent_sprite != null and _has_tex:
		_vent_sprite.frame = 0

	if _particles != null:
		_particles.emitting = active

	if not active:
		return

	var idx: int = _overlapping_players.size() - 1
	while idx >= 0:
		var body: Node2D = _overlapping_players[idx]
		if not is_instance_valid(body):
			_overlapping_players.remove_at(idx)
			idx -= 1
			continue
		if body is PlayerFSM and (body as PlayerFSM).current_state == PlayerFSM.State.DEATH:
			idx -= 1
			continue
		var is_bat: bool = body.has_method(&"get_active_form") and StringName(body.call(&"get_active_form")) == &"bat"
		var eff_accel: float = lift_acceleration * (bat_lift_bonus if is_bat else 1.0)
		var eff_max_speed: float = max_upward_speed * (1.15 if is_bat else 1.0)
		if body.has_method(&"apply_updraft_lift"):
			body.call(&"apply_updraft_lift", eff_accel, eff_max_speed, delta)
		elif body is CharacterBody2D:
			var cb: CharacterBody2D = body as CharacterBody2D
			cb.velocity.y = maxf(cb.velocity.y - eff_accel * delta, eff_max_speed)
		if _gust_cd <= 0.0:
			_gust_cd = 1.1
			var ad: Node = get_node_or_null("/root/AudioDirector")
			if ad != null and ad.has_method(&"play_sfx_at"):
				ad.call(&"play_sfx_at", &"mv_updraft_gust", global_position + Vector2(0.0, -96.0), -12.0, 0.06)
		idx -= 1


func is_active() -> bool:
	if required_flag.is_empty():
		return true
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method(&"has_flag"):
		return false
	return bool(gs.call(&"has_flag", required_flag))


func get_lift_velocity_delta(delta: float, is_bat: bool) -> float:
	var mult: float = bat_lift_bonus if is_bat else 1.0
	return lift_acceleration * mult * maxf(delta, 0.0)


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return
	var cs: CollisionShape2D = CollisionShape2D.new()
	cs.name = &"CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(column_width, column_height)
	cs.shape = rect
	cs.position = Vector2(0.0, -column_height * 0.5)
	add_child(cs)


func _build_visual() -> void:
	_vent_sprite = Sprite2D.new()
	_vent_sprite.name = &"VentSprite"
	_vent_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_vent_sprite.position = Vector2(0.0, -32.0)
	if ResourceLoader.exists(TEX_VENT_PATH):
		var tex: Texture2D = load(TEX_VENT_PATH) as Texture2D
		if tex != null:
			_vent_sprite.texture = tex
			_vent_sprite.hframes = HFRAMES
			_vent_sprite.frame = 0
			_has_tex = true
	_vent_sprite.visible = _has_tex
	add_child(_vent_sprite)

	_particles = CPUParticles2D.new()
	_particles.name = &"UpdraftAir"
	_particles.position = Vector2(0.0, -16.0)
	_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_particles.emission_rect_extents = Vector2(maxf(column_width * 0.42, 8.0), 14.0)
	_particles.direction = Vector2.UP
	_particles.spread = 4.0
	_particles.gravity = Vector2.ZERO
	_particles.initial_velocity_min = 240.0
	_particles.initial_velocity_max = 360.0
	_particles.lifetime = clampf(column_height / 300.0, 0.6, 2.8)
	_particles.amount = 28
	_particles.scale_amount_min = 2.0
	_particles.scale_amount_max = 4.0
	_particles.color = Color(COL_AIR_SOFT.r, COL_AIR_SOFT.g, COL_AIR_SOFT.b, 0.52)
	add_child(_particles)


func _draw() -> void:
	var half_w: float = column_width * 0.5
	if not _has_tex:
		draw_rect(Rect2(Vector2(-half_w, -16.0), Vector2(column_width, 16.0)), COL_GRATE)
		var gx: float = -half_w + 8.0
		while gx < half_w - 6.0:
			draw_rect(Rect2(Vector2(roundf(gx), -14.0), Vector2(6.0, 12.0)), COL_GRATE_DARK)
			gx += 14.0

	if not is_active():
		return

	# Crisp vertical pixel air streaks reading clearly on every frame
	var shaft_a: float = 0.08
	draw_rect(Rect2(Vector2(-half_w + 4.0, -column_height), Vector2(column_width - 8.0, column_height)), Color(COL_AIR_CYAN.r, COL_AIR_CYAN.g, COL_AIR_CYAN.b, shaft_a))
	var lanes: int = 5
	for i: int in range(lanes):
		var frac: float = (float(i) + 0.5) / float(lanes)
		var lx: float = roundf(lerpf(-half_w + 10.0, half_w - 10.0, frac))
		var travel: float = fposmod(_anim_time * (230.0 + float(i % 3) * 55.0) + float(i) * 89.0, maxf(column_height, 40.0))
		var streak_h: float = 28.0 + float(i % 2) * 16.0
		var y_bot: float = -travel
		var y_top: float = maxf(y_bot - streak_h, -column_height)
		if y_bot > y_top:
			var col: Color = COL_AIR_CYAN if (i % 2 == 0) else COL_AIR_SOFT
			col.a = clampf((1.0 - travel / maxf(column_height, 1.0)) * 0.52, 0.10, 0.52)
			draw_rect(Rect2(Vector2(lx, roundf(y_top)), Vector2(2.0, roundf(y_bot - y_top))), col)


func _sync_active_visuals() -> void:
	if _particles != null:
		_particles.emitting = is_active()
	queue_redraw()


func _on_flag_changed(flag: StringName, _value: bool) -> void:
	if flag == required_flag:
		_sync_active_visuals()


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM or body.has_method(&"get_active_form"):
		if not _overlapping_players.has(body):
			_overlapping_players.append(body)


func _on_body_exited(body: Node2D) -> void:
	_overlapping_players.erase(body)
