class_name SavageLaserBeam
extends Area2D
## Deterministic cyclic / sweeping kill-laser gate for Savage Run.
## Telegraphs cleanly before firing a 1-Heart lethal crimson/white beam
## (respects player i-frames and stealth cover if configured).
##
## Strictly typed GDScript 2.0, zero coroutines.

const COL_HOUSING := Color("#161A1D")
const COL_RIM := Color("#7D857B")
const COL_TELEGRAPH := Color("#A63434")
const COL_LASER_OUTER := Color(0.85, 0.14, 0.16, 0.42)
const COL_LASER_CORE := Color(0.98, 0.94, 0.92, 0.95)
const COL_TOXIC := Color("#39FF14")

@export var beam_length: float = 240.0
@export var beam_width: float = 18.0
@export var beam_angle_deg: float = 90.0
@export var cycle_period: float = 2.6
@export var active_window: float = 1.0
@export var telegraph_window: float = 0.55
@export var phase_offset: float = 0.0
@export var sweep_offset: Vector2 = Vector2.ZERO
@export var sweep_speed: float = 1.4
@export var always_active: bool = false
@export var blocked_by_stealth: bool = false

var _phase_time: float = 0.0
var _sweep_time: float = 0.0
var _origin_pos: Vector2 = Vector2.ZERO
var _collider: CollisionShape2D = null
var _overlapping: Array[PlayerFSM] = []


func _ready() -> void:
	_origin_pos = position
	monitoring = true
	monitorable = false
	collision_layer = 0
	collision_mask = 1
	add_to_group(&"savage_laser")
	_ensure_collider()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	queue_redraw()


func _physics_process(delta: float) -> void:
	_phase_time += delta
	if sweep_offset.length_squared() > 1.0:
		_sweep_time += delta * sweep_speed
		position = _origin_pos + sweep_offset * (0.5 + 0.5 * sin(_sweep_time))

	queue_redraw()

	if not is_beam_active():
		return

	var idx: int = _overlapping.size() - 1
	while idx >= 0:
		var p: PlayerFSM = _overlapping[idx]
		if not is_instance_valid(p):
			_overlapping.remove_at(idx)
			idx -= 1
			continue
		if p.current_state != PlayerFSM.State.DEATH:
			if blocked_by_stealth and bool(p.get_meta(&"savage_stealth_hidden", false)):
				idx -= 1
				continue
			if not p.is_hurt_invulnerable():
				p.take_heart_damage(1, global_position, 0.0, true)
		idx -= 1


func is_beam_active() -> bool:
	if always_active:
		return true
	var period: float = maxf(cycle_period, 0.2)
	var t: float = fposmod(_phase_time + phase_offset, period)
	var active_start: float = maxf(period - active_window, 0.0)
	return t >= active_start


func is_beam_telegraphing() -> bool:
	if always_active:
		return false
	var period: float = maxf(cycle_period, 0.2)
	var t: float = fposmod(_phase_time + phase_offset, period)
	var active_start: float = maxf(period - active_window, 0.0)
	var tele_start: float = maxf(active_start - telegraph_window, 0.0)
	return t >= tele_start and t < active_start


func _ensure_collider() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			_collider = child as CollisionShape2D
			return
	_collider = CollisionShape2D.new()
	_collider.name = &"LaserShape"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(beam_length, beam_width)
	_collider.shape = rect
	var dir := Vector2.RIGHT.rotated(deg_to_rad(beam_angle_deg))
	_collider.position = dir * (beam_length * 0.5)
	_collider.rotation = dir.angle()
	add_child(_collider)


func _draw() -> void:
	var dir := Vector2.RIGHT.rotated(deg_to_rad(beam_angle_deg))
	var perp := Vector2(-dir.y, dir.x)
	var end_pt: Vector2 = dir * beam_length
	var active: bool = is_beam_active()
	var tele: bool = is_beam_telegraphing()
	var pulse: float = 0.5 + 0.5 * sin(_phase_time * 28.0)

	# Sculpted industrial emitter housing
	var base_poly := PackedVector2Array([
		perp * -14.0 - dir * 8.0,
		perp * 14.0 - dir * 8.0,
		perp * 10.0 + dir * 10.0,
		perp * -10.0 + dir * 10.0,
	])
	draw_colored_polygon(base_poly, COL_HOUSING)
	draw_polyline(PackedVector2Array([base_poly[0], base_poly[1], base_poly[2], base_poly[3], base_poly[0]]), COL_RIM, 2.0)

	var core_dot: Color = COL_TELEGRAPH if (active or tele) else COL_TOXIC
	draw_circle(dir * 4.0, 4.0, core_dot)

	if active:
		var hw_outer: float = beam_width * (0.55 + 0.12 * pulse)
		var hw_inner: float = maxf(beam_width * 0.22, 3.0)
		var p_outer := PackedVector2Array([
			dir * 10.0 + perp * hw_outer,
			end_pt + perp * hw_outer,
			end_pt - perp * hw_outer,
			dir * 10.0 - perp * hw_outer,
		])
		draw_colored_polygon(p_outer, COL_LASER_OUTER)
		var p_mid := PackedVector2Array([
			dir * 10.0 + perp * (hw_outer * 0.55),
			end_pt + perp * (hw_outer * 0.55),
			end_pt - perp * (hw_outer * 0.55),
			dir * 10.0 - perp * (hw_outer * 0.55),
		])
		draw_colored_polygon(p_mid, Color(0.95, 0.24, 0.22, 0.78))
		draw_line(dir * 10.0, end_pt, COL_LASER_CORE, hw_inner)
		draw_circle(end_pt, 6.0 + 3.0 * pulse, Color(1.0, 0.45, 0.40, 0.75))
	elif tele:
		var tele_a: float = 0.35 + 0.5 * pulse
		draw_line(dir * 10.0, end_pt, Color(COL_TELEGRAPH.r, COL_TELEGRAPH.g, COL_TELEGRAPH.b, tele_a), 2.5)
	else:
		draw_line(dir * 10.0, end_pt, Color(0.35, 0.42, 0.40, 0.14), 1.0)


func _on_body_entered(body: Node2D) -> void:
	if body is PlayerFSM and not _overlapping.has(body as PlayerFSM):
		_overlapping.append(body as PlayerFSM)


func _on_body_exited(body: Node2D) -> void:
	if body is PlayerFSM:
		_overlapping.erase(body as PlayerFSM)
