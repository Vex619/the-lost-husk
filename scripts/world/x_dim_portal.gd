class_name XDimensionPortal
extends Area2D
## Recovery portal spawned when The Unlit Choir dies (Compendium §5, §10).
## Jumping/entering through exits Zero-Light via GameState.exit_x_dim_to_normal(),
## restoring 100% Light with clean transition VFX and audio.
## Strictly typed GDScript 2.0, zero coroutines.

signal portal_entered
signal portal_closed

const ANIM_FPS: float = 6.5
const HFRAMES: int = 4
const ARM_DELAY_SEC: float = 0.20
const CLOSE_FADE_SEC: float = 0.65
const RING_COL: Color = Color(0.88, 0.98, 0.94, 0.88)
const CORE_GLOW_COL: Color = Color(0.28, 0.96, 0.70, 0.42)

var _elapsed: float = 0.0
var _frame_accum: float = 0.0
var _current_frame: int = 0
var _armed: bool = false
var _consumed: bool = false
var _close_timer: float = 0.0

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _light: PointLight2D = get_node_or_null("PointLight2D") as PointLight2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D


func _ready() -> void:
	add_to_group(&"x_dim_portal")
	monitoring = true
	monitorable = true
	z_index = 2
	body_entered.connect(_on_body_entered)
	queue_redraw()


func _physics_process(delta: float) -> void:
	_elapsed += delta
	_frame_accum += delta * ANIM_FPS
	if _frame_accum >= 1.0:
		var adv: int = int(floorf(_frame_accum))
		_frame_accum -= float(adv)
		_current_frame = (_current_frame + adv) % HFRAMES
		if _sprite != null:
			_sprite.frame = _current_frame

	if _consumed:
		_close_timer = maxf(0.0, _close_timer - delta)
		var alpha: float = clampf(_close_timer / CLOSE_FADE_SEC, 0.0, 1.0)
		modulate.a = alpha
		if _light != null:
			_light.energy = 1.6 * alpha
		if _close_timer <= 0.0:
			portal_closed.emit()
			queue_free()
		queue_redraw()
		return

	if not _armed and _elapsed >= ARM_DELAY_SEC:
		_armed = true

	var reduce_flash: bool = false
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		reduce_flash = bool(gs.get(&"reduce_flashing"))
	if _light != null:
		var pulse_amp: float = 0.08 if reduce_flash else 0.22
		_light.energy = 1.25 + pulse_amp * sin(_elapsed * 3.8)

	if _armed:
		for body: Node2D in get_overlapping_bodies():
			if body is PlayerFSM:
				enter_portal(body)
				return

	queue_redraw()


func _on_body_entered(body: Node2D) -> void:
	if not _armed or _consumed:
		return
	if body is PlayerFSM:
		enter_portal(body)


func enter_portal(player: Node = null) -> bool:
	if _consumed:
		return false
	_consumed = true
	_close_timer = CLOSE_FADE_SEC
	if _collider != null:
		_collider.set_deferred(&"disabled", true)

	var pl: Node = player
	if pl == null and is_inside_tree() and get_tree() != null:
		pl = get_tree().get_first_node_in_group(&"player")

	var gs: Node = get_node_or_null("/root/GameState")
	var max_san: float = 100.0
	if gs != null:
		max_san = float(gs.get(&"max_sanity"))
		if gs.has_method(&"exit_x_dim_to_normal"):
			gs.call(&"exit_x_dim_to_normal")
		gs.set(&"x_dim_portal_open", false)

	if pl != null and is_instance_valid(pl) and pl.has_method(&"set_sanity"):
		pl.call(&"set_sanity", max_san)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"shrine_vigil_chime", -4.0, 0.02)
		ad.call(&"play_sfx", &"mv_cache_unlock", -6.0, 0.03)

	portal_entered.emit()
	queue_redraw()
	return true


func get_beacon_world_pos() -> Vector2:
	return global_position + Vector2(0.0, -64.0)


func is_consumed() -> bool:
	return _consumed


func is_armed() -> bool:
	return _armed


func _draw() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	var reduce_flash: bool = gs != null and bool(gs.get(&"reduce_flashing"))
	var center := Vector2(0.0, -64.0)
	var base_alpha: float = 0.55 if reduce_flash else 0.85
	if _consumed:
		var t: float = 1.0 - clampf(_close_timer / CLOSE_FADE_SEC, 0.0, 1.0)
		draw_arc(center, lerpf(42.0, 168.0, t), 0.0, TAU, 28, Color(RING_COL.r, RING_COL.g, RING_COL.b, (1.0 - t) * base_alpha), 4.0)
		return
	for k: int in range(3):
		var ph: float = fmod(_elapsed * 0.72 + float(k) * 0.33, 1.0)
		var r: float = lerpf(28.0, 74.0, ph)
		var a: float = (1.0 - ph) * base_alpha * 0.65
		draw_arc(center, r, 0.0, TAU, 24, Color(RING_COL.r, RING_COL.g, RING_COL.b, a), 2.0)
	draw_circle(center, 22.0, Color(CORE_GLOW_COL.r, CORE_GLOW_COL.g, CORE_GLOW_COL.b, 0.25))
