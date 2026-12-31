class_name GriefLantern
extends XDimensionCreature
## False checkpoint lure in X-Dimension (Compendium §3.2, P6).
## Deliberately diverges from RestCheckpoint visual/audio language: inverted
## hanging bulbous sac silhouette, irregular stuttering pulse with dropouts,
## wrong upward-drifting shadow cone, and detuned low hum.
## NEVER joins &"light_checkpoint" or &"x_dim_portal".
## Strictly typed GDScript 2.0, zero coroutines.

enum LanternState {
	LURE_SWAY,
	DRIFT_LURE,
	TELEGRAPH_BURST,
	PULSE_BURST,
	RECOVER,
}

const TELEGRAPH_SEC: float = 0.42
const BURST_SEC: float = 0.24
const RECOVER_SEC: float = 1.25
const HUM_INTERVAL_SEC: float = 2.6
const SHADOW_FILL_COLOR: Color = Color(0.05, 0.06, 0.06, 0.72)
const SHADOW_RIM_COLOR: Color = Color(0.56, 0.62, 0.60, 0.42)
const PULSE_CORE_COLOR: Color = Color(0.92, 0.96, 0.94, 0.90)
const DIVERGENCE_TAGS: PackedStringArray = [
	"irregular_pulse",
	"wrong_shadow",
	"wrong_hum",
	"inverted_sac_silhouette",
]

@export var lure_range_px: float = 340.0
@export var burst_trigger_px: float = 115.0
@export var burst_radius_px: float = 125.0

var lantern_state: LanternState = LanternState.LURE_SWAY

var _pulse_clock: float = 0.0
var _pulse_energy: float = 0.45
var _state_timer: float = 0.0
var _hum_timer: float = 1.1
var _burst_hit_done: bool = false
var _burst_count: int = 0
var _sway_phase: float = 0.0


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	creature_id = &"grief_lantern"
	max_health = 65.0
	move_speed = 95.0
	light_reward = 15.0
	knockback_resistance = 0.25
	activation_cue = &"low_inhale"
	passive_habit = PassiveHabit.SLEEP
	passive_step_fps = 3.5
	hostile_step_fps = 7.5


func _on_creature_ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1, 2, 0, 3]))
	queue_redraw()


func _on_became_hostile() -> void:
	lantern_state = LanternState.DRIFT_LURE
	_state_timer = 0.0
	_burst_hit_done = false
	_hum_timer = 0.35
	_play_wrong_hum()
	queue_redraw()


func _on_became_passive() -> void:
	lantern_state = LanternState.LURE_SWAY
	_state_timer = 0.0
	_burst_hit_done = false
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1, 2, 0, 3]))
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	_tick_common(delta)
	_tick_irregular_pulse(delta)

	if x_mode == XMode.STAGGERED:
		velocity = velocity.move_toward(Vector2.ZERO, 320.0 * delta)
		if _stepper != null:
			_stepper.set_locked_frame(5)
		move_and_slide()
		_enforce_safe_light_boundary(true)
	elif x_mode == XMode.PASSIVE:
		_step_passive(delta)
	elif x_mode == XMode.HOSTILE:
		_step_hostile(delta)

	queue_redraw()


func _tick_irregular_pulse(delta: float) -> void:
	_pulse_clock += delta
	# Jagged multi-harmonic stutter + periodic blackout dropout (distinct from smooth sine RestCheckpoint)
	var h1: float = sin(_pulse_clock * 3.7)
	var h2: float = sin(_pulse_clock * 11.3 + 1.2)
	var bucket: int = int(floorf(_pulse_clock * 4.2)) % 9
	if bucket == 3 or bucket == 7:
		_pulse_energy = 0.08
	elif bucket == 5:
		_pulse_energy = 0.85 if not _is_reduce_flashing() else 0.56
	else:
		var raw: float = 0.36 + 0.24 * h1 + 0.16 * h2
		_pulse_energy = clampf(raw, 0.12, 0.68 if _is_reduce_flashing() else 0.82)

	_hum_timer -= delta
	if _hum_timer <= 0.0:
		_hum_timer = HUM_INTERVAL_SEC if x_mode == XMode.HOSTILE else HUM_INTERVAL_SEC * 1.45
		var pl: PlayerFSM = _find_player()
		if pl != null and is_instance_valid(pl) and global_position.distance_squared_to(pl.global_position) <= 520.0 * 520.0:
			_play_wrong_hum()


func _play_wrong_hum() -> void:
	_play_creature_sfx(&"uncomfortable_beep_pulse", -14.0, 0.62)


func _step_passive(delta: float) -> void:
	_sway_phase += delta * 1.15
	var target: Vector2 = _home_pos + Vector2(sin(_sway_phase) * 18.0, cos(_sway_phase * 0.7) * 8.0)
	velocity = ((target - global_position) * 2.2).limit_length(move_speed * 0.45)
	if _stepper != null:
		if _pulse_energy <= 0.12:
			_stepper.set_locked_frame(2)
		elif _pulse_energy >= 0.72:
			_stepper.set_locked_frame(3)
		else:
			_stepper.set_cycle(PackedInt32Array([0, 1]))
	move_and_slide()
	_enforce_safe_light_boundary(true)


func _step_hostile(delta: float) -> void:
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)
	var dist: float = global_position.distance_to(pl.global_position + Vector2(0.0, -32.0)) if has_pl else INF

	match lantern_state:
		LanternState.LURE_SWAY:
			lantern_state = LanternState.DRIFT_LURE
		LanternState.DRIFT_LURE:
			if has_pl and dist <= lure_range_px:
				var aim: Vector2 = (pl.global_position + Vector2(0.0, -40.0)) - global_position
				var desired: Vector2 = aim.normalized() * move_speed
				velocity = velocity.move_toward(desired, 260.0 * delta)
				if dist <= burst_trigger_px:
					lantern_state = LanternState.TELEGRAPH_BURST
					_state_timer = TELEGRAPH_SEC
					_burst_hit_done = false
					velocity = Vector2.ZERO
					_play_xdim_cue(&"low_inhale", -9.0, 0.72)
					if _stepper != null:
						_stepper.set_locked_frame(4)
						_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, 0.35 if _is_reduce_flashing() else 0.85)
			else:
				_sway_phase += delta * 1.4
				var anchor: Vector2 = _home_pos + Vector2(sin(_sway_phase) * 28.0, cos(_sway_phase * 0.9) * 12.0)
				velocity = ((anchor - global_position) * 2.0).limit_length(move_speed * 0.55)
				if _stepper != null:
					_stepper.set_locked_frame(2 if _pulse_energy <= 0.12 else (3 if _pulse_energy >= 0.72 else 0))
		LanternState.TELEGRAPH_BURST:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 360.0 * delta)
			if _state_timer <= 0.0:
				lantern_state = LanternState.PULSE_BURST
				_state_timer = BURST_SEC
				_burst_hit_done = false
		LanternState.PULSE_BURST:
			_state_timer = maxf(0.0, _state_timer - delta)
			if not _burst_hit_done:
				_burst_hit_done = true
				_burst_count += 1
				_play_creature_sfx(&"uncomfortable_beep_pulse", -7.0, 0.54)
				if has_pl and dist <= burst_radius_px and pl.has_method(&"take_heart_damage"):
					pl.call(&"take_heart_damage", contact_damage_hearts, global_position)
			if _state_timer <= 0.0:
				lantern_state = LanternState.RECOVER
				_state_timer = RECOVER_SEC
				_apply_mode_visuals()
		LanternState.RECOVER:
			_state_timer = maxf(0.0, _state_timer - delta)
			if has_pl:
				var away: Vector2 = (global_position - pl.global_position).normalized()
				velocity = velocity.move_toward(away * move_speed * 0.65, 220.0 * delta)
			else:
				velocity = velocity.move_toward(Vector2.ZERO, 240.0 * delta)
			if _state_timer <= 0.0:
				lantern_state = LanternState.DRIFT_LURE

	move_and_slide()
	_enforce_safe_light_boundary(true)
	_check_player_contact(40.0)


func _draw() -> void:
	if _dead or x_mode == XMode.DEAD:
		return
	# Wrong upward-drifting shadow cone (opposite normal downward gravity shadow)
	var drift: float = sin(_pulse_clock * 2.9) * 8.0
	var shadow_tri := PackedVector2Array([
		Vector2(-10.0, -16.0),
		Vector2(10.0, -16.0),
		Vector2(26.0 + drift, -88.0),
		Vector2(-26.0 + drift, -88.0),
	])
	draw_colored_polygon(shadow_tri, SHADOW_FILL_COLOR)
	draw_line(Vector2(-10.0, -16.0), Vector2(-26.0 + drift, -88.0), SHADOW_RIM_COLOR, 1.2)
	draw_line(Vector2(10.0, -16.0), Vector2(26.0 + drift, -88.0), SHADOW_RIM_COLOR, 1.2)

	# Irregular broken monochrome lure rings (never steady warm beacon glow)
	var halo_r: float = 24.0 + _pulse_energy * 26.0
	var halo_col := Color(PULSE_CORE_COLOR.r, PULSE_CORE_COLOR.g, PULSE_CORE_COLOR.b, _pulse_energy * 0.52)
	draw_arc(Vector2(0.0, 4.0), halo_r, 0.35, 2.45, 12, halo_col, 1.8)
	draw_arc(Vector2(0.0, 4.0), halo_r + 7.0, 3.45, 5.75, 12, halo_col, 1.3)

	if lantern_state == LanternState.TELEGRAPH_BURST:
		var t: float = 1.0 - clampf(_state_timer / TELEGRAPH_SEC, 0.0, 1.0)
		draw_arc(Vector2.ZERO, lerpf(32.0, burst_radius_px, t), 0.0, TAU, 24, PULSE_CORE_COLOR, 2.0)
	elif lantern_state == LanternState.PULSE_BURST:
		draw_arc(Vector2.ZERO, burst_radius_px, 0.0, TAU, 24, PULSE_CORE_COLOR, 3.2)


func is_false_beacon() -> bool:
	return true


func is_irregular_pulse() -> bool:
	return true


func get_current_pulse_energy() -> float:
	return _pulse_energy


func get_visual_divergence_tags() -> PackedStringArray:
	return DIVERGENCE_TAGS


func get_burst_count() -> int:
	return _burst_count
