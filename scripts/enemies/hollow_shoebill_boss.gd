class_name HollowShoebillBoss
extends CharacterBody2D
## R12 Underground Bunker Final Boss: The Hollow Shoebill (Balaeniceps rex).
## Hybrid Chaos / Hollow Shoebill two-phase coroutine-free FSM (strict GDScript 2.0 static typing):
## - Phase 1 (220 HP): Watching hover (pushback stomp on close approach, provoked by pebble/hit),
##   grounded Chasing duel (pull stomp, parryable wing swing, woven sonic scream & eagle dive),
##   FIFO stored pebble queue, and repeatable <=50% HP 3-glide Aerial Pebble-Return volley
##   (0.5x airborne pebble dmg; interrupted final stomp is parryable -> 3.0s STAGGERED at 1.5x dmg,
##   uninterrupted final stomp is unparryable 2-Heart impact).
## - Transition: Wing-sever finishing move snaps left wing with #A63434 slash arc, permanent
##   SeveredWingDebris on bunker floor, crash-land, texture swap, and full Phase 2 HP refill.
## - Phase 2 (Grounded Broken-Wing, 240 HP): delayed Souls clog-beak guillotine, snap combo,
##   parryable low wing sweep, and Dying Light Demolisher bunker concrete rubble throw
##   (2-slab barrage below 35% HP).

enum State {
	WATCHING,
	STOMP_WINDUP,
	STOMP_IMPACT,
	CHASING,
	WING_WINDUP,
	WING_SWING,
	AIR_GLIDE,
	AIR_DESCENT,
	FINAL_STOMP,
	LANDING_RECOVERY,
	STAGGERED,
	SCREAM_TELEGRAPH,
	SONIC_SCREAM,
	EAGLE_LOCK,
	EAGLE_DIVE,
	DIVE_RECOVER,
	WING_SEVER_FINISHER,
	CRASH_LAND,
	GROUND_STALK,
	BEAK_WINDUP,
	BEAK_GUILLOTINE,
	SNAP_COMBO,
	WING_SWEEP,
	RUBBLE_RIP,
	RUBBLE_THROW,
	RECOVER,
	DEAD,
}

signal state_changed(previous_state: State, new_state: State)
signal phase_two_entered
signal defeated

const TICK_SCENE: PackedScene = preload("res://scenes/enemies/spore_tick.tscn")
const PEBBLE_SCRIPT: GDScript = preload("res://scripts/player/pebble_projectile.gd")
const TEX_PHASE1_PATH: String = "res://assets/art/ch01/enemies/shoebill_phase1_sheet.png"
const TEX_PHASE2_PATH: String = "res://assets/art/ch01/enemies/shoebill_phase2_sheet.png"
const TEX_SEVERED_WING_PATH: String = "res://assets/art/ch01/enemies/shoebill_severed_wing.png"
const COMBAT_VFX_PATH: String = "res://scripts/systems/combat_vfx.gd"
const TEX_RUBBLE_BOULDER_PATH: String = "res://assets/art/ch01/vfx/rubble_boulder_sheet.png"
const TEX_BEAK_SHOCKWAVE_PATH: String = "res://assets/art/ch01/vfx/beak_shockwave_sheet.png"
const TEX_WING_SEVER_ARC_PATH: String = "res://assets/art/ch01/vfx/wing_sever_arc_sheet.png"
const TEX_EAGLE_SHADOW_PATH: String = "res://assets/art/ch01/vfx/eagle_shadow_sheet.png"
const TEX_SONIC_RING_PATH: String = "res://assets/art/ch01/vfx/sonic_ring_sheet.png"
const RIM_PARRYABLE_COLOR: Color = Color("#38F5FF")
const RIM_UNPARRYABLE_COLOR: Color = Color("#A63434")

const TITLE_P1: String = "THE HOLLOW SHOEBILL"
const TITLE_P2: String = "THE HOLLOW SHOEBILL -- BROKEN WING"
const KILL_TOAST: String = "THE HOLLOW SHOEBILL FALLS -- POISON SHARD UNLOCKED."

const FLOOR_Y: float = 800.0
const CEIL_Y: float = 80.0
const LEFT_WALL_X: float = 150.0
const RIGHT_WALL_X: float = 1850.0
const HOVER_MIN_Y: float = 320.0
const HOVER_MAX_Y: float = 440.0
const HOVER_BASE_Y: float = 368.0
const GRAVITY_ACCEL: float = 1400.0
const BOULDER_GRAVITY: float = 920.0

const MAX_ACTIVE_TICKS: int = 2
const TICK_SPAWN_INTERVAL: float = 24.0
const ENRAGE_HP_RATIO: float = 0.35

const WATCH_PUSHBACK_RANGE: float = 260.0
const WATCH_STOMP_COOLDOWN: float = 1.6
const STOMP_PUSHBACK_RADIUS: float = 320.0
const STOMP_PUSHBACK_MIN_Y_ABOVE_FLOOR: float = 170.0
const STOMP_PUSHBACK_VX: float = 620.0
const STOMP_PUSHBACK_VY: float = -210.0
const STOMP_PUSHBACK_WINDUP_TIME: float = 0.38

const STOMP_PULL_TRIGGER_RANGE: float = 420.0
const STOMP_PULL_RADIUS: float = 460.0
const STOMP_PULL_MIN_Y_ABOVE_FLOOR: float = 190.0
const STOMP_PULL_VX: float = 560.0
const STOMP_PULL_VY: float = -150.0
const STOMP_PULL_WINDUP_TIME: float = 0.42
const STOMP_IMPACT_TIME: float = 0.26

const WING_MELEE_RANGE: float = 175.0
const WING_WINDUP_TIME: float = 0.46
const WING_SWING_TIME: float = 0.34
const WING_HIT_OFFSET_X: float = 56.0
const WING_HIT_RADIUS_X: float = 135.0
const WING_HIT_MIN_Y_ABOVE_FLOOR: float = 135.0

const AIR_GLIDE_Y: float = 330.0
const GLIDE_SPEED: float = 500.0
const GLIDE_PASS_DURATION: float = 1.05
const GLIDE_PASS_COUNT: int = 3
const AIR_DESCENT_SPEED: float = 760.0
const AIR_DESCENT_TIMEOUT: float = 1.2
const FINAL_STOMP_TIME: float = 0.22
const FINAL_STOMP_RADIUS_X: float = 185.0
const FINAL_STOMP_MIN_Y_ABOVE_FLOOR: float = 135.0
const LANDING_RECOVERY_TIME: float = 0.55
const AERIAL_COOLDOWN_TIME: float = 8.5
const SPECIAL_COOLDOWN_TIME: float = 9.0

const STAGGER_DURATION: float = 3.0
const WING_SWEEP_STAGGER_DURATION: float = 2.2
const STAGGER_DAMAGE_MULT: float = 1.5
const AIRBORNE_PEBBLE_DAMAGE_MULT: float = 0.5
const DEFAULT_PEBBLE_SPEED: float = 760.0
const MAX_RETURNED_PEBBLES_PER_VOLLEY: int = 4
const STAGGER_TINT: Color = Color(0.76, 0.86, 0.94, 1.0)

@export var stats: EnemyStats = null
@export var max_health_p1: float = 220.0
@export var max_health_p2: float = 240.0
@export var hover_speed: float = 220.0
@export var ground_speed: float = 140.0
@export var aggro_range: float = 1280.0
@export var contact_sanity_damage: float = 18.0
@export var exit_doors: Array[DoorTrigger] = []

var current_state: State = State.WATCHING
var health: float = 220.0
var max_health: float = 220.0
var phase_two: bool = false
var wing_severed: bool = false

var _state_timer: float = 0.0
var _hover_time: float = 0.0
var _facing: float = -1.0
var _hit_cooldown: float = 0.0
var _aggroed: bool = false
var _p1_attack_idx: int = 0
var _p2_attack_idx: int = 0
var _snap_hits_done: int = 0
var _snap_target_hits: int = 2
var _snap_step_timer: float = 0.0
var _dive_target: Vector2 = Vector2(1000.0, FLOOR_Y)
var _dive_lock_elapsed: float = 0.0
var _tick_timer: float = 16.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _player: PlayerFSM = null

var _watch_stomp_cd: float = 0.0
var _stomp_kind: StringName = &"pushback"
var _last_stomp_kind: StringName = &""
var _stomp_resolved: bool = false
var _stomp_start_y: float = HOVER_BASE_Y
var _stomp_windup_duration: float = STOMP_PUSHBACK_WINDUP_TIME
var _next_chase_delay: float = -1.0
var _wing_swing_resolved: bool = false

var _aerial_cooldown: float = 0.0
var _special_cooldown: float = 3.5
var _aerial_interrupted: bool = false
var _glide_index: int = 0
var _glide_dir: float = -1.0
var _glide_pass_elapsed: float = 0.0
var _glide_dir_history: Array[float] = []
var _stored_pebbles: Array[Dictionary] = []
var _glide_throw_schedule: Array[Dictionary] = []
var _returned_pebble_count: int = 0
var _final_stomp_resolved: bool = false

var _stagger_locked: bool = false
var _stagger_pending_duration: float = STAGGER_DURATION

var _sonic_scream_count: int = 0
var _eagle_dive_count: int = 0
var _rubble_throw_count: int = 0

var _scream_hit_player: bool = false
var _guillotine_did_impact: bool = false
var _sweep_hit_player: bool = false
var _rubble_preview: Sprite2D = null
var _rubble_preview_time: float = 0.0
var _eagle_shadow: Sprite2D = null
var _eagle_shadow_time: float = 0.0
var _slash_arc: Sprite2D = null
var _slash_arc_life: float = 0.0
var _wing_debris: Sprite2D = null
var _wing_debris_vel: Vector2 = Vector2.ZERO
var _wing_debris_ang_vel: float = 0.0
var _wing_debris_landed: bool = false

var _active_ticks: Array[Node] = []
var _active_projectiles: Array[Dictionary] = []
var _active_rings: Array[Dictionary] = []

var _vfx_script: Script = null
var _vfx_checked: bool = false
var _vfx_methods: Dictionary = {}

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper
@onready var _core_light: PointLight2D = get_node_or_null("CoreLight") as PointLight2D


func _ready() -> void:
	_rng.seed = 941207
	if stats != null:
		max_health_p1 = stats.max_hp
		if _stepper != null:
			_stepper.step_fps = stats.step_fps

	if GameState.r12_boss_dead:
		_set_doors_locked(false)
		_spawn_severed_wing_debris(true, true)
		queue_free()
		return

	max_health = max_health_p1
	health = max_health_p1
	current_state = State.WATCHING
	global_position.y = clampf(HOVER_BASE_Y, HOVER_MIN_Y, HOVER_MAX_Y)
	_resolve_player()
	if _sprite != null:
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.hframes = 8
		var p1_tex: Texture2D = _load_tex_safe(TEX_PHASE1_PATH)
		if p1_tex != null:
			_sprite.texture = p1_tex
		_sprite.flip_h = _facing < 0.0
	if _stepper != null:
		_stepper.step_fps = stats.step_fps if stats != null else 7.0
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	if _core_light != null:
		_core_light.enabled = false
	_face_player()


func _exit_tree() -> void:
	if _wing_debris != null and is_instance_valid(_wing_debris) and _wing_debris.get_parent() == null and not _wing_debris.is_inside_tree():
		_wing_debris.free()
	_wing_debris = null


func _physics_process(delta: float) -> void:
	_prune_ticks()
	_update_projectiles(delta)
	_update_shockwave_rings(delta)
	_update_slash_arc(delta)
	_update_wing_debris(delta)

	if current_state == State.DEAD:
		return

	_hover_time += delta
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	_watch_stomp_cd = maxf(0.0, _watch_stomp_cd - delta)

	if _aggroed and current_state != State.WING_SEVER_FINISHER and current_state != State.CRASH_LAND:
		_tick_timer -= delta
		if _tick_timer <= 0.0:
			spawn_ticks_now()
			_tick_timer = TICK_SPAWN_INTERVAL
		if not phase_two and not is_in_aerial_sequence():
			_aerial_cooldown = maxf(0.0, _aerial_cooldown - delta)
			_special_cooldown = maxf(0.0, _special_cooldown - delta)

	if _uses_gravity():
		velocity.y += GRAVITY_ACCEL * delta

	match current_state:
		State.WATCHING:
			_state_watching(delta)
		State.STOMP_WINDUP:
			_state_stomp_windup(delta)
		State.STOMP_IMPACT:
			_state_stomp_impact(delta)
		State.CHASING:
			_state_chasing(delta)
		State.WING_WINDUP:
			_state_wing_windup(delta)
		State.WING_SWING:
			_state_wing_swing(delta)
		State.AIR_GLIDE:
			_state_air_glide(delta)
		State.AIR_DESCENT:
			_state_air_descent(delta)
		State.FINAL_STOMP:
			_state_final_stomp(delta)
		State.LANDING_RECOVERY:
			_state_landing_recovery(delta)
		State.STAGGERED:
			_state_staggered(delta)
		State.SCREAM_TELEGRAPH:
			_state_scream_telegraph(delta)
		State.SONIC_SCREAM:
			_state_sonic_scream(delta)
		State.EAGLE_LOCK:
			_state_eagle_lock(delta)
		State.EAGLE_DIVE:
			_state_eagle_dive(delta)
		State.DIVE_RECOVER:
			_state_dive_recover(delta)
		State.WING_SEVER_FINISHER:
			_state_wing_sever_finisher(delta)
		State.CRASH_LAND:
			_state_crash_land(delta)
		State.GROUND_STALK:
			_state_ground_stalk(delta)
		State.BEAK_WINDUP:
			_state_beak_windup(delta)
		State.BEAK_GUILLOTINE:
			_state_beak_guillotine(delta)
		State.SNAP_COMBO:
			_state_snap_combo(delta)
		State.WING_SWEEP:
			_state_wing_sweep(delta)
		State.RUBBLE_RIP:
			_state_rubble_rip(delta)
		State.RUBBLE_THROW:
			_state_rubble_throw(delta)
		State.RECOVER:
			_state_recover(delta)
		State.DEAD:
			pass

	move_and_slide()
	_clamp_arena_bounds()
	_check_player_collision()


func transition_to(next_state: State) -> void:
	if next_state == current_state or current_state == State.DEAD:
		return
	if current_state == State.STAGGERED and _stagger_locked and next_state != State.WING_SEVER_FINISHER and next_state != State.DEAD:
		return
	var prev: State = current_state
	current_state = next_state
	_enter_state(next_state)
	state_changed.emit(prev, next_state)


func receive_pebble_hit(damage: float, pebble: Node2D = null) -> bool:
	if current_state == State.DEAD or current_state == State.WING_SEVER_FINISHER or current_state == State.CRASH_LAND:
		return false
	var spd: float = DEFAULT_PEBBLE_SPEED
	if pebble != null:
		var raw_spd: Variant = pebble.get(&"speed")
		if (typeof(raw_spd) == TYPE_FLOAT or typeof(raw_spd) == TYPE_INT) and float(raw_spd) > 0.0:
			spd = float(raw_spd)
	_stored_pebbles.append({"speed": spd, "damage": damage})
	var was_watching: bool = (current_state == State.WATCHING)
	if not _aggroed:
		_begin_aggro()
	_apply_damage_internal(damage, true)
	if was_watching and current_state != State.WING_SEVER_FINISHER and current_state != State.DEAD:
		transition_to(State.CHASING)
	return true


func take_damage(amount: float) -> void:
	if current_state == State.DEAD or amount <= 0.0:
		return
	if current_state == State.WING_SEVER_FINISHER or current_state == State.CRASH_LAND:
		return

	var was_watching: bool = (current_state == State.WATCHING)
	if not _aggroed:
		_begin_aggro()
	_apply_damage_internal(amount, false)
	if was_watching and current_state != State.WING_SEVER_FINISHER and current_state != State.DEAD:
		transition_to(State.GROUND_STALK if phase_two else State.CHASING)


func _apply_damage_internal(amount: float, is_pebble: bool) -> void:
	if amount <= 0.0:
		return
	var final_damage: float = amount
	if current_state == State.AIR_GLIDE or current_state == State.AIR_DESCENT:
		if is_pebble:
			final_damage *= AIRBORNE_PEBBLE_DAMAGE_MULT
		_mark_aerial_interrupted()
	elif current_state == State.STAGGERED:
		final_damage *= STAGGER_DAMAGE_MULT

	health -= final_damage

	if health <= 0.0:
		health = 0.0
		if not phase_two:
			transition_to(State.WING_SEVER_FINISHER)
		else:
			transition_to(State.DEAD)
		return

	_push_boss_health()
	if _stepper != null:
		_stepper.trigger_hit_feedback(6.5, Color(1.38, 0.56, 0.56, 1.0))
	_play_sfx(&"flesh_impact", -5.0, 0.05)


func is_phase_two() -> bool:
	return phase_two


func is_wing_severed() -> bool:
	return wing_severed


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func get_phase() -> int:
	return 2 if phase_two else 1


func is_watching() -> bool:
	return current_state == State.WATCHING


func is_staggered() -> bool:
	return current_state == State.STAGGERED


func is_in_aerial_sequence() -> bool:
	return (
		current_state == State.AIR_GLIDE
		or current_state == State.AIR_DESCENT
		or current_state == State.FINAL_STOMP
		or current_state == State.LANDING_RECOVERY
	)


func is_aerial_interrupted() -> bool:
	return _aerial_interrupted


func get_stored_pebble_count() -> int:
	return _stored_pebbles.size()


func get_returned_pebble_count() -> int:
	return _returned_pebble_count


func get_glide_index() -> int:
	return _glide_index


func get_glide_direction() -> float:
	return _glide_dir


func get_last_stomp_kind() -> StringName:
	return _last_stomp_kind


func get_active_tick_count() -> int:
	_prune_ticks()
	return _active_ticks.size()


func get_rubble_throw_count() -> int:
	return _rubble_throw_count


func get_sonic_scream_count() -> int:
	return _sonic_scream_count


func get_eagle_dive_count() -> int:
	return _eagle_dive_count


func get_active_projectile_count() -> int:
	_prune_projectiles()
	return _active_projectiles.size()


func spawn_ticks_now() -> void:
	_prune_ticks()
	var room: Node = get_parent()
	if room == null or _active_ticks.size() >= MAX_ACTIVE_TICKS:
		return
	var tick: Node2D = TICK_SCENE.instantiate() as Node2D
	if tick == null:
		return
	var offset_x: float = -120.0 if (_active_ticks.size() % 2) == 0 else 120.0
	tick.position = Vector2(clampf(global_position.x + offset_x, 180.0, 1820.0), FLOOR_Y - 2.0)
	room.add_child(tick)
	_active_ticks.append(tick)


func trigger_sonic_scream_now() -> void:
	if current_state == State.DEAD:
		return
	_begin_aggro()
	_stagger_locked = false
	current_state = State.SONIC_SCREAM
	_enter_state(State.SONIC_SCREAM)


func trigger_eagle_dive_now() -> void:
	if current_state == State.DEAD:
		return
	_begin_aggro()
	_stagger_locked = false
	_resolve_player()
	var tx: float = _player.global_position.x if _player != null else global_position.x - 180.0
	_dive_target = Vector2(clampf(tx, LEFT_WALL_X, RIGHT_WALL_X), FLOOR_Y)
	_spawn_eagle_shadow()
	current_state = State.EAGLE_DIVE
	_enter_state(State.EAGLE_DIVE)


func trigger_rubble_throw_now() -> void:
	if current_state == State.DEAD:
		return
	_begin_aggro()
	_stagger_locked = false
	current_state = State.RUBBLE_THROW
	_enter_state(State.RUBBLE_THROW)


func trigger_aerial_sequence_now() -> void:
	if current_state == State.DEAD or current_state == State.WING_SEVER_FINISHER or current_state == State.CRASH_LAND:
		return
	_begin_aggro()
	_stagger_locked = false
	var prev: State = current_state
	current_state = State.AIR_GLIDE
	_enter_state(State.AIR_GLIDE)
	state_changed.emit(prev, State.AIR_GLIDE)


func trigger_wing_swing_now() -> void:
	if current_state == State.DEAD or current_state == State.WING_SEVER_FINISHER or current_state == State.CRASH_LAND:
		return
	_begin_aggro()
	_stagger_locked = false
	global_position.y = FLOOR_Y
	velocity.y = 0.0
	reset_physics_interpolation()
	var prev: State = current_state
	current_state = State.WING_SWING
	_enter_state(State.WING_SWING)
	state_changed.emit(prev, State.WING_SWING)


func trigger_final_stomp_now(interrupted: bool) -> void:
	if current_state == State.DEAD or current_state == State.WING_SEVER_FINISHER or current_state == State.CRASH_LAND:
		return
	_begin_aggro()
	_stagger_locked = false
	_aerial_interrupted = interrupted
	global_position.y = FLOOR_Y
	velocity = Vector2.ZERO
	reset_physics_interpolation()
	var prev: State = current_state
	current_state = State.FINAL_STOMP
	_enter_state(State.FINAL_STOMP)
	state_changed.emit(prev, State.FINAL_STOMP)
	_resolve_final_stomp()


func _uses_gravity() -> bool:
	if (
		current_state == State.WATCHING
		or current_state == State.STOMP_WINDUP
		or current_state == State.STOMP_IMPACT
		or current_state == State.AIR_GLIDE
		or current_state == State.AIR_DESCENT
		or current_state == State.FINAL_STOMP
		or current_state == State.SCREAM_TELEGRAPH
		or current_state == State.SONIC_SCREAM
		or current_state == State.EAGLE_LOCK
		or current_state == State.EAGLE_DIVE
		or current_state == State.WING_SEVER_FINISHER
		or current_state == State.DEAD
	):
		return false
	return (
		phase_two
		or current_state == State.CHASING
		or current_state == State.WING_WINDUP
		or current_state == State.WING_SWING
		or current_state == State.LANDING_RECOVERY
		or current_state == State.STAGGERED
		or current_state == State.DIVE_RECOVER
		or current_state == State.CRASH_LAND
	)


func _is_enraged() -> bool:
	return phase_two and (health / maxf(max_health_p2, 1.0)) < ENRAGE_HP_RATIO


func _tempo() -> float:
	return 1.18 if _is_enraged() else 1.0


func _base_step_fps() -> float:
	return stats.step_fps if stats != null else 7.0


func _enter_stagger(duration: float = STAGGER_DURATION) -> void:
	if current_state == State.DEAD or current_state == State.WING_SEVER_FINISHER:
		return
	_stagger_locked = false
	_stagger_pending_duration = duration
	transition_to(State.STAGGERED)


func _mark_aerial_interrupted() -> void:
	if _aerial_interrupted:
		return
	_aerial_interrupted = true
	_play_psycho(&"shoebill_sonic_scream", -4.0, 1.12)
	_set_tint(Color(1.50, 0.68, 0.68, 1.0))
	if _stepper != null:
		_stepper.step_fps = _base_step_fps() * 1.45
		_stepper.trigger_hit_feedback(9.0, Color(1.60, 0.78, 0.78, 1.0))
	velocity.x *= 0.65
	_room_trauma(0.45)


func _enter_state(state: State) -> void:
	var is_telegraph_state: bool = (
		state == State.WING_WINDUP
		or state == State.AIR_DESCENT
		or state == State.WING_SWEEP
		or state == State.BEAK_WINDUP
		or state == State.RUBBLE_RIP
	)
	if not is_telegraph_state:
		var clear_glint_now: bool = (
			state != State.WING_SWING
			and state != State.FINAL_STOMP
			and state != State.BEAK_GUILLOTINE
			and state != State.RUBBLE_THROW
		)
		_exit_telegraph_fx(clear_glint_now)
	if state != State.STAGGERED:
		_set_stagger_fx(false)

	match state:
		State.WATCHING:
			velocity = Vector2.ZERO
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.STOMP_WINDUP:
			velocity = Vector2.ZERO
			_face_player()
			_stomp_resolved = false
			_stomp_start_y = global_position.y
			_state_timer = STOMP_PUSHBACK_WINDUP_TIME if _stomp_kind == &"pushback" else STOMP_PULL_WINDUP_TIME
			_stomp_windup_duration = _state_timer
			_set_tint(Color(1.26, 0.80, 0.70, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
		State.STOMP_IMPACT:
			global_position.y = FLOOR_Y
			velocity = Vector2.ZERO
			reset_physics_interpolation()
			_stomp_resolved = false
			_state_timer = STOMP_IMPACT_TIME
			_set_tint(Color(1.16, 0.88, 0.78, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(5)
			_spawn_concrete_chips(global_position + Vector2(0.0, -6.0), 6)
			_play_sfx(&"bulkhead_slam", -4.0, 0.04)
			_room_trauma(0.50)
			if _stomp_kind == &"pushback":
				_watch_stomp_cd = WATCH_STOMP_COOLDOWN
			_resolve_stomp_impact()
		State.CHASING:
			if _next_chase_delay >= 0.0:
				_state_timer = _next_chase_delay
				_next_chase_delay = -1.0
			else:
				_state_timer = 1.10
			_face_player()
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.WING_WINDUP:
			velocity.x = 0.0
			_face_player()
			_state_timer = WING_WINDUP_TIME
			_set_tint(Color(1.30, 0.78, 0.72, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(2)
			_begin_telegraph_fx(Vector2(_facing * 42.0, -138.0), true, WING_WINDUP_TIME, 1.4)
		State.WING_SWING:
			_face_player()
			_wing_swing_resolved = false
			_state_timer = WING_SWING_TIME
			velocity.x = _facing * 240.0
			_set_tint(Color(1.22, 0.86, 0.82, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
			_play_sfx(&"shoebill_bill_clack", -5.0, 0.06)
		State.AIR_GLIDE:
			_aerial_interrupted = false
			_glide_index = 0
			_glide_pass_elapsed = 0.0
			_glide_dir = -1.0
			_glide_dir_history.clear()
			_glide_dir_history.append(_glide_dir)
			_schedule_returned_pebbles()
			_facing = _glide_dir
			if _sprite != null:
				_sprite.flip_h = _facing < 0.0
			_set_tint(Color(1.06, 0.94, 0.94, 1.0))
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_cycle(PackedInt32Array([0, 1]))
			_play_sfx(&"shoebill_bill_clack", -5.0, 0.05)
		State.AIR_DESCENT:
			_state_timer = AIR_DESCENT_TIMEOUT
			_resolve_player()
			var tx: float = _player.global_position.x if _player != null else global_position.x
			_dive_target = Vector2(clampf(tx, LEFT_WALL_X, RIGHT_WALL_X), FLOOR_Y)
			var dir: Vector2 = (_dive_target - global_position).normalized()
			if dir.length_squared() < 0.0001 or dir.y <= 0.1:
				dir = Vector2(0.0, 1.0)
			_facing = 1.0 if dir.x >= 0.0 else -1.0
			if _sprite != null:
				_sprite.flip_h = _facing < 0.0
			velocity = dir * AIR_DESCENT_SPEED
			_set_tint(Color(1.42, 0.72, 0.72, 1.0) if _aerial_interrupted else Color(1.22, 0.80, 0.76, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(5)
			_begin_telegraph_fx(Vector2(_facing * 24.0, -152.0), _aerial_interrupted, 0.55, 1.5)
		State.FINAL_STOMP:
			global_position.y = FLOOR_Y
			velocity = Vector2.ZERO
			reset_physics_interpolation()
			_state_timer = FINAL_STOMP_TIME
			_final_stomp_resolved = false
			_spawn_concrete_chips(global_position + Vector2(0.0, -6.0), 8)
			_play_sfx(&"bulkhead_slam", -2.5, 0.03)
			_room_trauma(0.75 if _aerial_interrupted else 0.90)
			GameState.emit_combat_impact(global_position + Vector2(0.0, -24.0), 0.042, 0.024, 0.16, 14.0, 0.07)
			_set_tint(Color(1.38, 0.70, 0.66, 1.0) if _aerial_interrupted else Color(1.28, 0.56, 0.56, 1.0))
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_locked_frame(5)
		State.LANDING_RECOVERY:
			velocity.x = 0.0
			_state_timer = LANDING_RECOVERY_TIME
			_set_tint(Color(0.86, 0.88, 0.86, 1.0))
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_locked_frame(0)
		State.STAGGERED:
			_stagger_locked = true
			_state_timer = _stagger_pending_duration
			_stagger_pending_duration = STAGGER_DURATION
			velocity.x = 0.0
			_set_tint(STAGGER_TINT)
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_locked_frame(7 if phase_two else 4)
			_set_stagger_fx(true)
		State.SCREAM_TELEGRAPH:
			velocity = Vector2(0.0, -35.0)
			_face_player()
			_state_timer = 0.56
			_set_tint(Color(1.30, 0.72, 0.72, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.SONIC_SCREAM:
			velocity = Vector2.ZERO
			_state_timer = 0.76
			_scream_hit_player = false
			_sonic_scream_count += 1
			_set_tint(Color(1.16, 0.84, 0.84, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
			_spawn_sonic_ring()
			_spawn_sonic_lightning()
			GameState.emit_hyperglitch(0.55)
			_room_trauma(0.65)
			_play_psycho(&"shoebill_sonic_scream", -3.0, _rng.randf_range(0.96, 1.04))
		State.EAGLE_LOCK:
			velocity = Vector2.ZERO
			_face_player()
			_state_timer = 0.62
			_dive_lock_elapsed = 0.0
			var tx: float = _player.global_position.x if _player != null else global_position.x
			_dive_target = Vector2(clampf(tx, LEFT_WALL_X, RIGHT_WALL_X), FLOOR_Y)
			_spawn_eagle_shadow()
			_set_tint(Color(1.26, 0.66, 0.66, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
		State.EAGLE_DIVE:
			_eagle_dive_count += 1
			_state_timer = 1.25
			var dir: Vector2 = (_dive_target - global_position).normalized()
			if dir.length_squared() < 0.01:
				dir = Vector2(0.0, 1.0)
			_facing = 1.0 if dir.x >= 0.0 else -1.0
			if _sprite != null:
				_sprite.flip_h = _facing < 0.0
			velocity = dir * 920.0
			_set_tint(Color(1.28, 0.78, 0.74, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(5)
			_play_sfx(&"shoebill_bill_clack", -5.0, 0.05)
		State.DIVE_RECOVER:
			velocity.x = 0.0
			velocity.y = 0.0
			_clear_eagle_shadow()
			_state_timer = 1.15
			_set_tint(Color(0.86, 0.88, 0.86, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
		State.WING_SEVER_FINISHER:
			_stagger_locked = false
			velocity = Vector2.ZERO
			_clear_combat_hazards()
			wing_severed = true
			_state_timer = 0.62
			_set_tint(Color(1.42, 0.62, 0.62, 1.0))
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_locked_frame(6)
			_spawn_slash_arc()
			_spawn_wing_sever_lightning()
			_spawn_severed_wing_debris(false, false)
			_play_sfx(&"shoebill_wing_sever", -2.0, 0.02)
			GameState.emit_hyperglitch(1.0)
			_room_trauma(1.0)
			var sever_room: Node = get_parent()
			if sever_room != null and sever_room.has_method(&"play_cinematic_moment"):
				sever_room.call(&"play_cinematic_moment", GrandMoments.shoebill_wing_sever(self))
		State.CRASH_LAND:
			_stagger_locked = false
			velocity = Vector2(0.0, maxf(velocity.y, 220.0))
			_state_timer = 1.40
			_set_tint(Color(1.12, 0.76, 0.76, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(7)
		State.GROUND_STALK:
			_state_timer = 0.90 / _tempo()
			_face_player()
			_set_tint(Color(1.0, 1.0, 1.0, 1.0))
			if _stepper != null:
				_stepper.step_fps = _base_step_fps()
				_stepper.set_cycle(PackedInt32Array([0, 1]))
		State.BEAK_WINDUP:
			velocity.x = 0.0
			_face_player()
			var beak_dur: float = 0.68 / _tempo()
			_state_timer = beak_dur
			_guillotine_did_impact = false
			_set_tint(Color(1.28, 0.74, 0.74, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(2)
			_play_sfx(&"shoebill_bill_clack", -7.0, 0.06)
			_begin_telegraph_fx(Vector2(_facing * 52.0, -148.0), false, beak_dur, 1.45)
		State.BEAK_GUILLOTINE:
			_state_timer = 0.42 / _tempo()
			velocity.x = _facing * 260.0 * _tempo()
			_set_tint(Color(1.20, 0.86, 0.84, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(3)
		State.SNAP_COMBO:
			_face_player()
			_snap_hits_done = 0
			_snap_target_hits = 3 if _is_enraged() else 2
			_snap_step_timer = 0.02
			_state_timer = (0.30 * float(_snap_target_hits)) / _tempo() + 0.12
			_set_tint(Color(1.16, 0.86, 0.84, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(4)
		State.WING_SWEEP:
			_face_player()
			_sweep_hit_player = false
			_state_timer = 0.56 / _tempo()
			velocity.x = _facing * 390.0 * _tempo()
			_set_tint(Color(1.08, 0.88, 0.86, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(1)
			_begin_telegraph_fx(Vector2(_facing * 48.0, -110.0), true, 0.36, 1.35)
		State.RUBBLE_RIP:
			velocity.x = 0.0
			_face_player()
			var rip_dur: float = 0.58 / _tempo()
			_state_timer = rip_dur
			_rubble_preview_time = 0.0
			_set_tint(Color(1.14, 0.96, 0.90, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(5)
			_play_sfx(&"shoebill_rubble_rip", -3.0, 0.04)
			_spawn_rubble_preview()
			_spawn_concrete_chips(global_position + Vector2(_facing * 36.0, -8.0), 5)
			_begin_telegraph_fx(Vector2(_facing * 40.0, -64.0), false, rip_dur, 1.35)
		State.RUBBLE_THROW:
			velocity.x = 0.0
			_face_player()
			_clear_rubble_preview()
			_rubble_throw_count += 1
			_state_timer = 0.48 / _tempo()
			_set_tint(Color(1.18, 0.92, 0.86, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(6)
			_spawn_rubble_barrage()
		State.RECOVER:
			velocity.x = 0.0
			_state_timer = 0.78 / _tempo()
			_set_tint(Color(0.84, 0.88, 0.86, 1.0))
			if _stepper != null:
				_stepper.set_locked_frame(0)
		State.DEAD:
			_stagger_locked = false
			velocity = Vector2.ZERO
			if _collider != null:
				_collider.set_deferred(&"disabled", true)
			if _core_light != null:
				_core_light.enabled = false
			_clear_combat_hazards()
			_snap_wing_debris_to_floor()
			_set_doors_locked(false)
			GameState.r12_boss_dead = true
			GameState.unlocked_poison_shard = true
			GameState.refill_sanity()
			var room: Node = get_parent()
			if room != null:
				if room.has_method(&"show_toast"):
					room.call(&"show_toast", KILL_TOAST, 4.2)
				if room.has_method(&"hide_boss_health"):
					room.call(&"hide_boss_health")
				if room.has_method(&"set_dread_override"):
					room.call(&"set_dread_override", 0.30, 0.50)
			_play_sfx(&"bayer_dissolve", -4.0, 0.03)
			_play_sfx(&"bulkhead_slam", -5.0, 0.03)
			defeated.emit()
			if _stepper != null:
				_stepper.clear_combat_shader()
				_stepper.dissolve_duration = 1.15
				_stepper.set_locked_frame(7)
				_stepper.start_dissolve(true)
			else:
				queue_free()


func _state_watching(delta: float) -> void:
	_face_player()
	velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
	var target_y: float = clampf(HOVER_BASE_Y + sin(_hover_time * 1.9) * 18.0, HOVER_MIN_Y, HOVER_MAX_Y)
	velocity.y = clampf((target_y - global_position.y) * 3.5, -520.0, 520.0)
	_resolve_player()
	if _player != null and _watch_stomp_cd <= 0.0:
		if absf(_player.global_position.x - global_position.x) <= WATCH_PUSHBACK_RANGE:
			_stomp_kind = &"pushback"
			_last_stomp_kind = &"pushback"
			transition_to(State.STOMP_WINDUP)


func _state_stomp_windup(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta
	var progress: float = clampf(1.0 - (_state_timer / maxf(_stomp_windup_duration, 0.01)), 0.0, 1.0)
	var want_y: float = FLOOR_Y
	if _stomp_start_y < FLOOR_Y - 10.0:
		want_y = lerpf(_stomp_start_y, FLOOR_Y, progress * progress)
	else:
		want_y = FLOOR_Y - sin(progress * PI) * 58.0
	velocity.y = (want_y - global_position.y) / maxf(delta, 0.001)
	if _state_timer <= 0.0:
		global_position.y = FLOOR_Y
		velocity = Vector2.ZERO
		reset_physics_interpolation()
		transition_to(State.STOMP_IMPACT)


func _state_stomp_impact(delta: float) -> void:
	if absf(global_position.y - FLOOR_Y) > 0.1:
		global_position.y = FLOOR_Y
		reset_physics_interpolation()
	velocity = Vector2.ZERO
	_resolve_stomp_impact()
	_state_timer -= delta
	if _state_timer <= 0.0:
		if _stomp_kind == &"pushback" and not _aggroed:
			transition_to(State.WATCHING)
		else:
			_next_chase_delay = 0.35
			transition_to(State.CHASING)


func _resolve_stomp_impact() -> void:
	if _stomp_resolved:
		return
	_resolve_player()
	if _player == null:
		return
	var dx: float = _player.global_position.x - global_position.x
	var abs_dx: float = absf(dx)
	if _stomp_kind == &"pushback":
		if abs_dx <= STOMP_PUSHBACK_RADIUS and _player.global_position.y >= FLOOR_Y - STOMP_PUSHBACK_MIN_Y_ABOVE_FLOOR:
			_stomp_resolved = true
			var away_dir: float = 1.0 if dx >= 0.0 else -1.0
			_player.velocity.x = away_dir * STOMP_PUSHBACK_VX
			_player.velocity.y = STOMP_PUSHBACK_VY
	else:
		if abs_dx <= STOMP_PULL_RADIUS and _player.global_position.y >= FLOOR_Y - STOMP_PULL_MIN_Y_ABOVE_FLOOR:
			_stomp_resolved = true
			var toward_dir: float = -1.0 if dx >= 0.0 else 1.0
			_player.velocity.x = toward_dir * STOMP_PULL_VX
			_player.velocity.y = STOMP_PULL_VY


func _state_chasing(delta: float) -> void:
	_face_player()
	_resolve_player()
	var abs_dx: float = absf(_player.global_position.x - global_position.x) if _player != null else 200.0
	var move_spd: float = hover_speed if abs_dx > WING_MELEE_RANGE else ground_speed
	velocity.x = _facing * move_spd if abs_dx > 84.0 else move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta

	if (not phase_two) and health <= max_health_p1 * 0.5 and _aerial_cooldown <= 0.0 and _state_timer <= 0.45:
		transition_to(State.AIR_GLIDE)
		return

	if _state_timer <= 0.0:
		if abs_dx <= WING_MELEE_RANGE:
			transition_to(State.WING_WINDUP)
		elif abs_dx <= STOMP_PULL_TRIGGER_RANGE:
			_stomp_kind = &"pull"
			_last_stomp_kind = &"pull"
			transition_to(State.STOMP_WINDUP)
		else:
			if _special_cooldown <= 0.0:
				_special_cooldown = SPECIAL_COOLDOWN_TIME
				var pick: int = _p1_attack_idx % 2
				_p1_attack_idx += 1
				if pick == 0:
					transition_to(State.SCREAM_TELEGRAPH)
				else:
					transition_to(State.EAGLE_LOCK)
			else:
				_stomp_kind = &"pull"
				_last_stomp_kind = &"pull"
				transition_to(State.STOMP_WINDUP)


func _state_wing_windup(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_face_player()
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.WING_SWING)


func _state_wing_swing(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 680.0 * delta)
	_resolve_player()
	if _player != null and not _wing_swing_resolved:
		var hit_x: float = global_position.x + _facing * WING_HIT_OFFSET_X
		if absf(_player.global_position.x - hit_x) <= WING_HIT_RADIUS_X and _player.global_position.y >= FLOOR_Y - WING_HIT_MIN_Y_ABOVE_FLOOR:
			_wing_swing_resolved = true
			if _player.is_parrying:
				_player.on_parry_success(global_position)
				_enter_stagger(STAGGER_DURATION)
				return
			elif not _player.is_hurt_invulnerable():
				_hit_cooldown = 0.75
				_player.take_heart_damage(1, global_position, 0.0, true)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.CHASING)


func _schedule_returned_pebbles() -> void:
	_glide_throw_schedule.clear()
	var popped: Array[Dictionary] = []
	while popped.size() < MAX_RETURNED_PEBBLES_PER_VOLLEY and not _stored_pebbles.is_empty():
		popped.append(_stored_pebbles.pop_front() as Dictionary)
	var n: int = popped.size()
	if n == 0:
		return
	var per_pass_counts: Array[int] = [0, 0, 0]
	var assignments: Array[int] = []
	for i in range(n):
		var p_idx: int = i % GLIDE_PASS_COUNT
		assignments.append(p_idx)
		per_pass_counts[p_idx] += 1
	var per_pass_seen: Array[int] = [0, 0, 0]
	for i in range(n):
		var p_idx: int = assignments[i]
		var slot_count: int = per_pass_counts[p_idx]
		var slot_idx: int = per_pass_seen[p_idx]
		per_pass_seen[p_idx] += 1
		var frac: float = 0.50 if slot_count == 1 else lerpf(0.28, 0.75, float(slot_idx) / float(slot_count - 1))
		_glide_throw_schedule.append({
			"pass_idx": p_idx,
			"trigger_elapsed": frac * GLIDE_PASS_DURATION,
			"speed": float(popped[i].get("speed", DEFAULT_PEBBLE_SPEED)),
			"damage": float(popped[i].get("damage", 15.0)),
			"fired": false,
		})


func _fire_returned_pebble(entry: Dictionary) -> void:
	var room: Node = get_parent()
	if room == null:
		return
	_resolve_player()
	var origin: Vector2 = global_position + Vector2(_glide_dir * 22.0, -90.0)
	var target_pos: Vector2 = (_player.global_position + Vector2(0.0, -34.0)) if _player != null else Vector2(global_position.x, FLOOR_Y - 34.0)
	var aim_dir: Vector2 = (target_pos - origin).normalized()
	if aim_dir.length_squared() < 0.0001:
		aim_dir = Vector2(_glide_dir * 0.25, 0.96).normalized()
	var spd: float = float(entry.get("speed", DEFAULT_PEBBLE_SPEED))
	var pebble: Area2D = PEBBLE_SCRIPT.new() as Area2D
	if pebble == null:
		return
	pebble.set(&"owner_boss", self)
	pebble.name = &"ReturnedPebble"
	room.add_child(pebble)
	pebble.call(&"launch_returned", origin, aim_dir, spd)
	_returned_pebble_count += 1
	_play_sfx(&"shoebill_bill_clack", -7.0, 0.08)


func _state_air_glide(delta: float) -> void:
	_facing = _glide_dir
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0
	velocity.x = _glide_dir * GLIDE_SPEED
	velocity.y = clampf((AIR_GLIDE_Y - global_position.y) * 5.0, -820.0, 680.0)
	_glide_pass_elapsed += delta

	for entry in _glide_throw_schedule:
		if bool(entry.get("fired", false)):
			continue
		if int(entry.get("pass_idx", -1)) == _glide_index and _glide_pass_elapsed >= float(entry.get("trigger_elapsed", 0.0)):
			entry["fired"] = true
			_fire_returned_pebble(entry)

	if _glide_pass_elapsed >= GLIDE_PASS_DURATION:
		for entry in _glide_throw_schedule:
			if bool(entry.get("fired", false)):
				continue
			if int(entry.get("pass_idx", -1)) == _glide_index:
				entry["fired"] = true
				_fire_returned_pebble(entry)
		_glide_index += 1
		_glide_pass_elapsed = 0.0
		if _glide_index >= GLIDE_PASS_COUNT:
			transition_to(State.AIR_DESCENT)
		else:
			_glide_dir = -1.0 if (_glide_index % 2 == 0) else 1.0
			_glide_dir_history.append(_glide_dir)


func _state_air_descent(delta: float) -> void:
	_state_timer -= delta
	if global_position.y >= FLOOR_Y - 4.0 or _state_timer <= 0.0:
		global_position.y = FLOOR_Y
		velocity = Vector2.ZERO
		reset_physics_interpolation()
		transition_to(State.FINAL_STOMP)


func _resolve_final_stomp() -> bool:
	if _final_stomp_resolved:
		return false
	_resolve_player()
	if _player == null:
		return false
	if absf(_player.global_position.x - global_position.x) <= FINAL_STOMP_RADIUS_X and _player.global_position.y >= FLOOR_Y - FINAL_STOMP_MIN_Y_ABOVE_FLOOR:
		_final_stomp_resolved = true
		if _aerial_interrupted:
			if _player.is_parrying:
				_player.on_parry_success(global_position)
				_aerial_cooldown = AERIAL_COOLDOWN_TIME
				_enter_stagger(STAGGER_DURATION)
				return true
			elif not _player.is_hurt_invulnerable():
				_hit_cooldown = 0.85
				_player.take_heart_damage(1, global_position, 0.0, true)
		else:
			if not _player.is_hurt_invulnerable():
				_hit_cooldown = 0.95
				_player.take_heart_damage(2, global_position, 0.20, true)
	return false


func _state_final_stomp(delta: float) -> void:
	if absf(global_position.y - FLOOR_Y) > 0.1:
		global_position.y = FLOOR_Y
		reset_physics_interpolation()
		_notify_arena_machinery(global_position, 320.0)
	velocity = Vector2.ZERO
	if _resolve_final_stomp():
		return
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.LANDING_RECOVERY)


func _state_landing_recovery(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		_aerial_cooldown = AERIAL_COOLDOWN_TIME
		transition_to(State.CHASING)


func _state_staggered(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		_stagger_locked = false
		transition_to(State.GROUND_STALK if phase_two else State.CHASING)


func _state_scream_telegraph(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
	var target_y: float = clampf(HOVER_BASE_Y + 40.0, HOVER_MIN_Y, HOVER_MAX_Y)
	velocity.y = clampf((target_y - global_position.y) * 3.5, -520.0, 120.0)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.SONIC_SCREAM)


func _state_sonic_scream(delta: float) -> void:
	velocity = velocity.move_toward(Vector2.ZERO, 900.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.CHASING)


func _state_eagle_lock(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	velocity.y = clampf((HOVER_BASE_Y - global_position.y) * 5.0, -850.0, 200.0)
	_dive_lock_elapsed += delta
	if _player != null and _dive_lock_elapsed < 0.32:
		_dive_target.x = clampf(_player.global_position.x, LEFT_WALL_X, RIGHT_WALL_X)
		_dive_target.y = FLOOR_Y
	if _eagle_shadow != null and is_instance_valid(_eagle_shadow):
		_eagle_shadow_time += delta
		_eagle_shadow.position = _dive_target
		var s: float = lerpf(1.25, 0.72, clampf(_dive_lock_elapsed / 0.62, 0.0, 1.0))
		_eagle_shadow.scale = Vector2(s, s)
		if _eagle_shadow.hframes >= 4:
			_eagle_shadow.frame = int(floorf(_eagle_shadow_time * 10.0)) % 4
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.EAGLE_DIVE)


func _state_eagle_dive(delta: float) -> void:
	_state_timer -= delta
	if global_position.y >= FLOOR_Y - 4.0 or (is_on_floor() and _state_timer < 1.18) or _state_timer <= 0.0:
		global_position.y = FLOOR_Y
		velocity = Vector2.ZERO
		reset_physics_interpolation()
		_clear_eagle_shadow()
		GameState.emit_combat_impact(global_position + Vector2(0.0, -24.0), 0.036, 0.022, 0.14, 12.0, 0.06)
		_play_sfx(&"bulkhead_slam", -4.0, 0.04)
		_spawn_concrete_chips(global_position + Vector2(0.0, -6.0), 6)
		if _player != null and _hit_cooldown <= 0.0 and not _player.is_hurt_invulnerable():
			if absf(_player.global_position.x - global_position.x) <= 118.0 and _player.global_position.y >= FLOOR_Y - 110.0:
				_hit_cooldown = 0.85
				_player.take_heart_damage(1, global_position, 0.0, true)
		transition_to(State.DIVE_RECOVER)


func _state_dive_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.CHASING)


func _state_wing_sever_finisher(delta: float) -> void:
	velocity = Vector2.ZERO
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.CRASH_LAND)


func _state_crash_land(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
	_state_timer -= delta
	if global_position.y >= FLOOR_Y - 4.0 or is_on_floor() or _state_timer <= 0.0:
		global_position.y = FLOOR_Y
		velocity = Vector2.ZERO
		reset_physics_interpolation()
		GameState.emit_combat_impact(global_position + Vector2(0.0, -28.0), 0.048, 0.028, 0.22, 16.0, 0.09)
		_play_sfx(&"bulkhead_slam", -2.0, 0.03)
		_room_trauma(0.9)
		_spawn_concrete_chips(global_position + Vector2(0.0, -8.0), 8)
		_spawn_crash_land_lightning()
		_notify_arena_machinery(global_position, 360.0)
		_finalize_phase_two_swap()
		transition_to(State.GROUND_STALK)


func _state_ground_stalk(delta: float) -> void:
	if GameState.cinematic_active:
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		_face_player()
		return
	_face_player()
	velocity.x = _facing * ground_speed * _tempo()
	_state_timer -= delta
	if _state_timer <= 0.0:
		var pick: int = _p2_attack_idx % 4
		_p2_attack_idx += 1
		if pick == 0:
			transition_to(State.BEAK_WINDUP)
		elif pick == 1:
			transition_to(State.RUBBLE_RIP)
		elif pick == 2:
			transition_to(State.SNAP_COMBO)
		else:
			transition_to(State.WING_SWEEP)


func _state_beak_windup(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 800.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.BEAK_GUILLOTINE)


func _state_beak_guillotine(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 620.0 * delta)
	_state_timer -= delta
	if not _guillotine_did_impact and _state_timer <= 0.26 / _tempo():
		_guillotine_did_impact = true
		GameState.emit_combat_impact(global_position + Vector2(_facing * 72.0, -16.0), 0.038, 0.022, 0.16, 13.0, 0.07)
		_play_sfx(&"bulkhead_slam", -3.0, 0.04)
		_spawn_ground_waves()
		_notify_arena_machinery(global_position + Vector2(_facing * 72.0, 0.0), 280.0)
		if _player != null and _hit_cooldown <= 0.0 and not _player.is_hurt_invulnerable():
			if absf(_player.global_position.x - (global_position.x + _facing * 70.0)) <= 125.0 and _player.global_position.y >= FLOOR_Y - 120.0:
				_hit_cooldown = 0.90
				_player.take_heart_damage(1, global_position, 0.0, true)
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _notify_arena_machinery(impact_pos: Vector2, radius: float = 280.0) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	for node: Node in get_tree().get_nodes_in_group(&"brittle_conduit"):
		if node != null and is_instance_valid(node) and node.get_parent() == get_parent() and node is Node2D:
			var n2 := node as Node2D
			if n2.global_position.distance_to(impact_pos) <= radius and node.has_method(&"apply_heavy_impact"):
				node.call(&"apply_heavy_impact", &"boss_attack", impact_pos)


func _state_snap_combo(delta: float) -> void:
	_snap_step_timer -= delta
	if _snap_step_timer <= 0.0 and _snap_hits_done < _snap_target_hits:
		_snap_hits_done += 1
		_face_player()
		velocity.x = _facing * 430.0 * _tempo()
		_snap_step_timer = 0.30 / _tempo()
		_play_sfx(&"shoebill_bill_clack", -5.0, 0.06)
		if _player != null and _hit_cooldown <= 0.0 and not _player.is_hurt_invulnerable():
			if absf(_player.global_position.x - (global_position.x + _facing * 64.0)) <= 105.0 and _player.global_position.y >= FLOOR_Y - 135.0:
				_hit_cooldown = 0.55
				_player.take_heart_damage(1, global_position, 0.0, true)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_wing_sweep(delta: float) -> void:
	velocity.x = move_toward(velocity.x, _facing * 260.0 * _tempo(), 450.0 * delta)
	_resolve_player()
	if _player != null and not _sweep_hit_player:
		if absf(_player.global_position.x - global_position.x) <= 132.0 and _player.global_position.y >= FLOOR_Y - 62.0:
			_sweep_hit_player = true
			if _player.is_parrying:
				_player.on_parry_success(global_position)
				_enter_stagger(WING_SWEEP_STAGGER_DURATION)
				return
			elif _hit_cooldown <= 0.0 and not _player.is_hurt_invulnerable():
				_hit_cooldown = 0.85
				_player.take_heart_damage(1, global_position, 0.0, true)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_rubble_rip(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	if _rubble_preview != null and is_instance_valid(_rubble_preview):
		_rubble_preview_time += delta
		var t: float = clampf(1.0 - _state_timer / maxf(0.58 / _tempo(), 0.05), 0.0, 1.0)
		_rubble_preview.position = global_position + Vector2(_facing * lerpf(42.0, 0.0, t), lerpf(-24.0, -196.0, t))
		_rubble_preview.rotation = lerpf(-0.35, 0.22, t)
		if _rubble_preview.hframes >= 4:
			_rubble_preview.frame = clampi(int(floorf(t * 4.0)), 0, 3)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RUBBLE_THROW)


func _state_rubble_throw(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.RECOVER)


func _state_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	_state_timer -= delta
	if _state_timer <= 0.0:
		transition_to(State.GROUND_STALK)


func _finalize_phase_two_swap() -> void:
	if phase_two:
		return
	phase_two = true
	wing_severed = true
	max_health = max_health_p2
	health = max_health_p2
	if _sprite != null:
		var p2_tex: Texture2D = _load_tex_safe(TEX_PHASE2_PATH)
		if p2_tex != null:
			_sprite.texture = p2_tex
		_sprite.hframes = 8
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _core_light != null:
		_core_light.enabled = true
	var room: Node = get_parent()
	if room != null:
		if room.has_method(&"show_boss_title"):
			room.call(&"show_boss_title", TITLE_P2, 3.2)
		if room.has_method(&"show_boss_health"):
			room.call(&"show_boss_health", TITLE_P2, health, max_health)
		if room.has_method(&"set_dread_override"):
			room.call(&"set_dread_override", 0.65, 0.85)
	_play_psycho(&"bowed_metal_sting", -4.0, 0.92)
	phase_two_entered.emit()


func _spawn_sonic_ring() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var ring := Sprite2D.new()
	ring.name = &"SonicScreamRing"
	ring.z_index = 3
	ring.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var tex: Texture2D = _load_tex_safe(TEX_SONIC_RING_PATH)
	ring.texture = tex
	ring.hframes = 4
	ring.frame = 0
	var frame_w: float = float(tex.get_width()) / 4.0 if tex != null and tex.get_width() > 0 else 128.0
	var init_radius: float = 28.0
	var init_scale: float = (init_radius * 2.0) / maxf(frame_w, 1.0)
	ring.scale = Vector2(init_scale, init_scale)
	ring.modulate = Color(1.0, 1.0, 1.0, 0.90)
	ring.position = global_position + Vector2(_facing * 32.0, -140.0)
	room.add_child(ring)
	_active_rings.append({
		"node": ring,
		"radius": init_radius,
		"max_radius": 820.0,
		"speed": 1080.0,
		"frame_w": frame_w,
	})


func _spawn_rubble_preview() -> void:
	_clear_rubble_preview()
	var room: Node = get_parent()
	if room == null:
		return
	var slab := Sprite2D.new()
	slab.name = &"RubblePreview"
	slab.z_index = 3
	slab.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	slab.texture = _load_tex_safe(TEX_RUBBLE_BOULDER_PATH)
	slab.hframes = 4
	slab.frame = 0
	slab.position = global_position + Vector2(_facing * 42.0, -24.0)
	room.add_child(slab)
	_rubble_preview = slab


func _clear_rubble_preview() -> void:
	if _rubble_preview != null and is_instance_valid(_rubble_preview):
		_rubble_preview.queue_free()
	_rubble_preview = null


func _spawn_rubble_barrage() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	_resolve_player()
	var count: int = 2 if _is_enraged() else 1
	var target_base_x: float = _player.global_position.x if _player != null else global_position.x + _facing * 360.0
	var origin: Vector2 = global_position + Vector2(_facing * 20.0, -180.0)
	var boulder_tex: Texture2D = _load_tex_safe(TEX_RUBBLE_BOULDER_PATH)
	for i in range(count):
		var spread_x: float = 0.0 if count == 1 else (-120.0 if i == 0 else 120.0)
		var tx: float = clampf(target_base_x + spread_x, LEFT_WALL_X, RIGHT_WALL_X)
		var flight_t: float = 0.68 if i == 0 else 0.86
		var vx: float = clampf((tx - origin.x) / flight_t, -760.0, 760.0)
		var vy: float = ((FLOOR_Y - 24.0) - origin.y - 0.5 * BOULDER_GRAVITY * flight_t * flight_t) / flight_t
		var boulder := Sprite2D.new()
		boulder.name = &"RubbleBoulder"
		boulder.z_index = 2
		boulder.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		boulder.texture = boulder_tex
		boulder.hframes = 4
		boulder.frame = i % 4
		boulder.position = origin
		room.add_child(boulder)
		_active_projectiles.append({
			"node": boulder,
			"kind": "boulder",
			"vel": Vector2(vx, vy),
			"gravity": BOULDER_GRAVITY,
			"spin": _facing * 4.2,
			"radius": 44.0,
			"damage": 20.0,
			"life": 3.0,
			"max_life": 3.0,
			"anim_time": float(i) * 0.12,
		})
	_play_sfx(&"shoebill_rubble_rip", -4.0, 0.06)


func _spawn_ground_waves() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var wave_tex: Texture2D = _load_tex_safe(TEX_BEAK_SHOCKWAVE_PATH)
	for dir_x in [-1.0, 1.0]:
		var wave := Sprite2D.new()
		wave.name = &"BeakShockwave"
		wave.z_index = 2
		wave.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		wave.texture = wave_tex
		wave.hframes = 4
		wave.frame = 0
		wave.flip_h = dir_x < 0.0
		wave.position = global_position + Vector2(_facing * 64.0 + dir_x * 24.0, -14.0)
		room.add_child(wave)
		_active_projectiles.append({
			"node": wave,
			"kind": "wave",
			"vel": Vector2(dir_x * 380.0, 0.0),
			"gravity": 0.0,
			"spin": 0.0,
			"radius": 32.0,
			"damage": 14.0,
			"life": 0.90,
			"max_life": 0.90,
			"anim_time": 0.0,
		})


func _spawn_eagle_shadow() -> void:
	_clear_eagle_shadow()
	var room: Node = get_parent()
	if room == null:
		return
	var shadow := Sprite2D.new()
	shadow.name = &"EagleTargetShadow"
	shadow.z_index = 1
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shadow.texture = _load_tex_safe(TEX_EAGLE_SHADOW_PATH)
	shadow.hframes = 4
	shadow.frame = 0
	shadow.position = _dive_target
	_eagle_shadow_time = 0.0
	room.add_child(shadow)
	_eagle_shadow = shadow


func _clear_eagle_shadow() -> void:
	if _eagle_shadow != null and is_instance_valid(_eagle_shadow):
		_eagle_shadow.queue_free()
	_eagle_shadow = null


func _spawn_slash_arc() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var arc := Sprite2D.new()
	arc.name = &"WingSeverSlashArc"
	arc.z_index = 4
	arc.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	arc.texture = _load_tex_safe(TEX_WING_SEVER_ARC_PATH)
	arc.hframes = 4
	arc.frame = 0
	arc.position = global_position + Vector2(-38.0, -148.0)
	arc.rotation = -0.58
	room.add_child(arc)
	_slash_arc = arc
	_slash_arc_life = 0.45
	_vfx_call(&"spawn_hit_sparks", [room, global_position + Vector2(-42.0, -148.0), &"ichor", Vector2.LEFT, 1.6])


func _spawn_severed_wing_debris(start_landed: bool, defer_add: bool) -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var existing: Sprite2D = room.get_node_or_null("SeveredWingDebris") as Sprite2D
	if existing != null:
		_wing_debris = existing
		_wing_debris_landed = true
		return
	var wing := Sprite2D.new()
	wing.name = &"SeveredWingDebris"
	wing.z_index = -1
	wing.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var tex: Texture2D = _load_tex_safe(TEX_SEVERED_WING_PATH)
	if tex != null:
		wing.texture = tex
	if start_landed:
		wing.position = Vector2(clampf(global_position.x - 90.0, LEFT_WALL_X, RIGHT_WALL_X), FLOOR_Y - 22.0)
		wing.rotation = 0.14
		_wing_debris_landed = true
		_wing_debris_vel = Vector2.ZERO
		_wing_debris_ang_vel = 0.0
	else:
		wing.position = global_position + Vector2(-56.0, -142.0)
		_wing_debris_landed = false
		_wing_debris_vel = Vector2(-150.0, -180.0)
		_wing_debris_ang_vel = -5.2
	_wing_debris = wing
	if defer_add:
		room.add_child.call_deferred(wing)
	else:
		room.add_child(wing)


func _snap_wing_debris_to_floor() -> void:
	if _wing_debris != null and is_instance_valid(_wing_debris):
		_wing_debris.position.y = FLOOR_Y - 22.0
		_wing_debris.rotation = 0.14
		_wing_debris_landed = true


func _spawn_concrete_chips(origin: Vector2, count: int) -> void:
	var room: Node = get_parent()
	if room == null:
		return
	_vfx_call(&"spawn_debris_burst", [room, origin, count])


func _spawn_sonic_lightning() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var beak: Vector2 = global_position + Vector2(_facing * 32.0, -140.0)
	var offsets: Array[Vector2] = [
		Vector2(_facing * 245.0, -108.0),
		Vector2(_facing * 265.0, 92.0),
		Vector2(-_facing * 215.0, -82.0),
	]
	for off: Vector2 in offsets:
		var tip := Vector2(
			clampf(beak.x + off.x, LEFT_WALL_X - 40.0, RIGHT_WALL_X + 40.0),
			clampf(beak.y + off.y, CEIL_Y + 8.0, FLOOR_Y - 8.0)
		)
		CombatVfx.spawn_lightning_arc(room, beak, tip, Color("#C93636"), Color("#D8E4DE"), 0.34, 3.0, 8)
	CombatVfx.pulse_room_fog_light(room, global_position + Vector2(0.0, -48.0), 0.95, 560.0, Color("#C93636"), 5.5)


func _spawn_wing_sever_lightning() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var wing_pos: Vector2 = global_position + Vector2(-46.0, -144.0)
	var ceil_offsets: PackedFloat32Array = PackedFloat32Array([-210.0, -76.0, 82.0, 204.0])
	var target_offsets: Array[Vector2] = [
		Vector2(-14.0, -10.0),
		Vector2(-4.0, 4.0),
		Vector2(10.0, -6.0),
		Vector2(18.0, 8.0),
	]
	var glow_cols: Array[Color] = [
		Color("#C93636"),
		Color("#38F5FF"),
		Color("#D85A5E"),
		Color("#38F5FF"),
	]
	var core_cols: Array[Color] = [
		Color("#E8F8F4"),
		Color("#E8F8F4"),
		Color("#D8E4DE"),
		Color("#E8F8F4"),
	]
	for i in range(4):
		var start_p := Vector2(
			clampf(wing_pos.x + ceil_offsets[i], LEFT_WALL_X, RIGHT_WALL_X),
			CEIL_Y + 8.0 + float(i % 2) * 12.0
		)
		CombatVfx.spawn_lightning_arc(room, start_p, wing_pos + target_offsets[i], glow_cols[i], core_cols[i], 0.48, 3.0, 8)
	CombatVfx.pulse_room_fog_light(room, global_position + Vector2(0.0, -40.0), 1.15, 680.0, Color("#D85A5E"), 4.2)


func _spawn_crash_land_lightning() -> void:
	var room: Node = get_parent()
	if room == null:
		return
	var left_from: Vector2 = global_position + Vector2(-18.0, -8.0)
	var left_to := Vector2(maxf(LEFT_WALL_X, global_position.x - 240.0), FLOOR_Y - 12.0)
	var right_from: Vector2 = global_position + Vector2(18.0, -8.0)
	var right_to := Vector2(minf(RIGHT_WALL_X, global_position.x + 240.0), FLOOR_Y - 12.0)
	CombatVfx.spawn_lightning_arc(room, left_from, left_to, Color("#7D857B"), Color("#E8F8F4"), 0.32, 3.0, 8)
	CombatVfx.spawn_lightning_arc(room, right_from, right_to, Color("#7D857B"), Color("#E8F8F4"), 0.32, 3.0, 8)
	CombatVfx.pulse_room_fog_light(room, global_position, 0.85, 480.0, Color("#7D857B"), 6.0)


func _update_projectiles(delta: float) -> void:
	if _active_projectiles.is_empty():
		return
	_resolve_player()
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state if get_world_2d() != null else null
	var kept: Array[Dictionary] = []
	for item in _active_projectiles:
		var node: Node2D = item["node"] as Node2D
		var life: float = float(item["life"]) - delta
		if node == null or not is_instance_valid(node) or life <= 0.0:
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		var vel: Vector2 = item["vel"] as Vector2
		vel.y += float(item["gravity"]) * delta
		var kind: String = String(item["kind"])
		var prev_global: Vector2 = node.global_position
		var next_global: Vector2 = prev_global + vel * delta
		var ray_hit_world: bool = false
		if kind == "boulder" and space != null:
			var excl: Array[RID] = [get_rid()]
			if _player != null:
				excl.append(_player.get_rid())
			var q := PhysicsRayQueryParameters2D.create(prev_global, next_global, 1, excl)
			var hit: Dictionary = space.intersect_ray(q)
			if not hit.is_empty():
				node.global_position = hit.get("position", next_global) as Vector2
				ray_hit_world = true
		if not ray_hit_world:
			node.position += vel * delta
		var spin: float = float(item["spin"])
		if spin != 0.0:
			node.rotation += spin * delta
		var anim_time: float = float(item.get("anim_time", 0.0)) + delta
		var sp: Sprite2D = node as Sprite2D
		if sp != null and sp.hframes >= 4:
			if kind == "boulder":
				sp.frame = int(floorf(anim_time * 9.0)) % 4
			elif kind == "wave":
				var max_life: float = float(item.get("max_life", 0.90))
				var prog: float = clampf(1.0 - life / maxf(max_life, 0.01), 0.0, 1.0)
				sp.frame = clampi(int(floorf(prog * 4.0)), 0, 3)
		var hit_wall: bool = node.position.x <= 80.0 or node.position.x >= 1920.0
		var hit_floor: bool = node.position.y >= FLOOR_Y - 12.0
		var should_remove: bool = ray_hit_world or hit_wall or (kind == "boulder" and hit_floor) or (kind == "quill" and hit_floor)
		if should_remove and kind == "boulder":
			_play_sfx(&"bulkhead_slam", -9.0, 0.08)
			_room_trauma(0.45)
			_spawn_concrete_chips(node.position, 4)
			if _player != null and _hit_cooldown <= 0.0 and not _player.is_hurt_invulnerable():
				if node.global_position.distance_to(_player.global_position + Vector2(0.0, -36.0)) <= 78.0:
					_hit_cooldown = 0.85
					_player.take_heart_damage(1, node.global_position, 0.0, true)
		elif _player != null and _hit_cooldown <= 0.0 and not _player.is_hurt_invulnerable():
			if node.global_position.distance_to(_player.global_position + Vector2(0.0, -36.0)) <= float(item["radius"]):
				_hit_cooldown = 0.80
				_player.take_heart_damage(1, node.global_position, 0.0, true)
				if kind != "wave":
					should_remove = true
		if should_remove:
			node.queue_free()
			continue
		item["vel"] = vel
		item["life"] = life
		item["anim_time"] = anim_time
		kept.append(item)
	_active_projectiles = kept


func _update_shockwave_rings(delta: float) -> void:
	if _active_rings.is_empty():
		return
	_resolve_player()
	var kept: Array[Dictionary] = []
	for item in _active_rings:
		var ring: Sprite2D = item["node"] as Sprite2D
		if ring == null or not is_instance_valid(ring):
			continue
		var r: float = float(item["radius"]) + float(item["speed"]) * delta
		var max_r: float = float(item["max_radius"])
		if r >= max_r:
			ring.queue_free()
			continue
		var frame_w: float = float(item.get("frame_w", 128.0))
		var target_scale: float = (r * 2.0) / maxf(frame_w, 1.0)
		ring.scale = Vector2(target_scale, target_scale)
		if ring.hframes >= 4:
			var prog: float = clampf((r - 28.0) / maxf(max_r - 28.0, 1.0), 0.0, 1.0)
			ring.frame = clampi(int(floorf(prog * 4.0)), 0, 3)
		var alpha: float = clampf(1.0 - r / max_r, 0.0, 1.0)
		ring.modulate = Color(1.0, 1.0, 1.0, alpha * 0.90)
		if _player != null and not _scream_hit_player and not _player.is_hurt_invulnerable():
			var d: float = ring.global_position.distance_to(_player.global_position + Vector2(0.0, -36.0))
			if absf(d - r) <= 58.0:
				_scream_hit_player = true
				var push_dir: float = 1.0 if _player.global_position.x >= ring.global_position.x else -1.0
				_player.velocity.x += push_dir * 420.0
				_player.take_heart_damage(1, ring.global_position, 0.0, true)
		item["radius"] = r
		kept.append(item)
	_active_rings = kept


func _update_slash_arc(delta: float) -> void:
	if _slash_arc == null or not is_instance_valid(_slash_arc):
		return
	_slash_arc_life -= delta
	if _slash_arc_life <= 0.0:
		_slash_arc.queue_free()
		_slash_arc = null
	else:
		var prog: float = clampf(1.0 - _slash_arc_life / 0.45, 0.0, 1.0)
		if _slash_arc.hframes >= 4:
			_slash_arc.frame = clampi(int(floorf(prog * 4.0)), 0, 3)
		_slash_arc.modulate.a = clampf(_slash_arc_life / 0.45, 0.0, 1.0)


func _update_wing_debris(delta: float) -> void:
	if _wing_debris_landed or _wing_debris == null or not is_instance_valid(_wing_debris):
		return
	_wing_debris_vel.y += 980.0 * delta
	_wing_debris.position += _wing_debris_vel * delta
	_wing_debris.position.x = clampf(_wing_debris.position.x, LEFT_WALL_X, RIGHT_WALL_X)
	_wing_debris.rotation += _wing_debris_ang_vel * delta
	if _wing_debris.position.y >= FLOOR_Y - 22.0:
		_wing_debris.position.y = FLOOR_Y - 22.0
		_wing_debris.rotation = 0.14
		_wing_debris_vel = Vector2.ZERO
		_wing_debris_ang_vel = 0.0
		_wing_debris_landed = true


func _clear_combat_hazards() -> void:
	_clear_eagle_shadow()
	_clear_rubble_preview()
	for item in _active_projectiles:
		var node: Node = item["node"] as Node
		if node != null and is_instance_valid(node):
			node.queue_free()
	_active_projectiles.clear()
	for item in _active_rings:
		var ring: Node = item["node"] as Node
		if ring != null and is_instance_valid(ring):
			ring.queue_free()
	_active_rings.clear()


func _clamp_arena_bounds() -> void:
	global_position.x = clampf(global_position.x, LEFT_WALL_X, RIGHT_WALL_X)
	if not _uses_gravity():
		global_position.y = clampf(global_position.y, CEIL_Y + 120.0, FLOOR_Y)
	elif global_position.y > FLOOR_Y:
		global_position.y = FLOOR_Y
		velocity.y = minf(velocity.y, 0.0)


func _begin_aggro() -> void:
	if _aggroed:
		return
	_aggroed = true
	_set_doors_locked(true)
	_play_psycho(&"bowed_metal_sting", -5.0, 1.0)
	_play_sfx(&"shoebill_bill_clack", -5.0, 0.04)
	var room: Node = get_parent()
	if room != null:
		if room.has_method(&"show_boss_title"):
			room.call(&"show_boss_title", TITLE_P2 if phase_two else TITLE_P1, 3.2)
		_push_boss_health()


func _push_boss_health() -> void:
	var room: Node = get_parent()
	if room != null and room.has_method(&"show_boss_health"):
		room.call(&"show_boss_health", TITLE_P2 if phase_two else TITLE_P1, health, max_health)


func _set_doors_locked(locked: bool) -> void:
	for door in exit_doors:
		if door != null:
			door.set_temporarily_locked(locked)


func _resolve_player() -> void:
	if _player == null and get_parent() != null:
		_player = get_parent().get_node_or_null("Player") as PlayerFSM


func _face_player() -> void:
	_resolve_player()
	if _player == null:
		return
	_facing = 1.0 if _player.global_position.x >= global_position.x else -1.0
	if _sprite != null:
		_sprite.flip_h = _facing < 0.0


func _set_tint(col: Color) -> void:
	if _stepper != null:
		_stepper.base_modulate = col
	if _sprite != null:
		_sprite.modulate = col


func _prune_ticks() -> void:
	var kept: Array[Node] = []
	for t in _active_ticks:
		if t != null and is_instance_valid(t) and not t.is_queued_for_deletion():
			if int(t.get(&"current_state")) != 3:
				kept.append(t)
	_active_ticks = kept


func _prune_projectiles() -> void:
	var kept: Array[Dictionary] = []
	for item in _active_projectiles:
		var n: Node = item["node"] as Node
		if n != null and is_instance_valid(n) and not n.is_queued_for_deletion():
			kept.append(item)
	_active_projectiles = kept


func _check_player_collision() -> void:
	if (
		_hit_cooldown > 0.0
		or current_state == State.WATCHING
		or current_state == State.STOMP_WINDUP
		or current_state == State.STOMP_IMPACT
		or current_state == State.WING_SWING
		or current_state == State.FINAL_STOMP
		or current_state == State.STAGGERED
		or current_state == State.WING_SEVER_FINISHER
		or current_state == State.CRASH_LAND
		or current_state == State.DEAD
	):
		return
	var target: PlayerFSM = null
	for i in range(get_slide_collision_count()):
		var col: Object = get_slide_collision(i).get_collider()
		if col is PlayerFSM:
			target = col as PlayerFSM
			break
	if target == null:
		_resolve_player()
		if _player != null and absf(_player.global_position.x - global_position.x) <= 72.0 and _player.global_position.y >= global_position.y - 188.0 and _player.global_position.y - 72.0 <= global_position.y + 4.0:
			target = _player
	if target != null and not target.is_hurt_invulnerable():
		_player = target
		_hit_cooldown = 0.90
		_player.take_heart_damage(1, global_position, 0.0, true)


func _room_trauma(amount: float) -> void:
	var room: Node = get_parent()
	if room != null and room.has_method(&"add_camera_trauma"):
		room.call(&"add_camera_trauma", amount)


func _play_sfx(key: StringName, vol_db: float, jitter: float) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", key, vol_db, jitter)


func _play_psycho(key: StringName, vol_db: float, pitch: float) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_psycho", key, vol_db, pitch)


func _load_tex_safe(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _begin_telegraph_fx(local_offset: Vector2, is_parryable: bool, duration: float, scale_mult: float) -> void:
	_vfx_call(&"spawn_telegraph_glint", [self, local_offset, is_parryable, duration, scale_mult])
	if _stepper != null:
		_stepper.set_telegraph_rim(
			RIM_PARRYABLE_COLOR if is_parryable else RIM_UNPARRYABLE_COLOR,
			0.88 if is_parryable else 0.90
		)
	if is_parryable:
		_play_ad_method(&"play_parry_glint")
	else:
		_play_ad_method(&"play_unparryable_warn")


func _exit_telegraph_fx(clear_glint: bool) -> void:
	if _stepper != null:
		_stepper.set_telegraph_rim(Color.WHITE, 0.0)
	if clear_glint:
		var glint: Node = get_node_or_null("TelegraphGlint")
		if glint != null:
			glint.queue_free()


func _set_stagger_fx(active: bool) -> void:
	if active:
		_vfx_call(&"set_stagger_halo", [self, true, Vector2(0.0, -210.0), 1.35])
		if _stepper != null:
			_stepper.set_stagger_visual(true)
	else:
		if get_node_or_null("StaggerHalo") != null:
			_vfx_call(&"set_stagger_halo", [self, false, Vector2(0.0, -210.0), 1.35])
		if _stepper != null:
			_stepper.set_stagger_visual(false)


func _play_ad_method(method_name: StringName) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(method_name):
		ad.call(method_name)


func _get_vfx_script() -> Script:
	if not _vfx_checked:
		_vfx_checked = true
		if ResourceLoader.exists(COMBAT_VFX_PATH):
			_vfx_script = load(COMBAT_VFX_PATH) as Script
			if _vfx_script != null:
				for m in _vfx_script.get_script_method_list():
					var m_name: String = String(m.get("name", ""))
					if not m_name.is_empty():
						_vfx_methods[StringName(m_name)] = true
	return _vfx_script


func _vfx_call(method_name: StringName, args: Array) -> Variant:
	var vfx: Script = _get_vfx_script()
	if vfx == null or not _vfx_methods.has(method_name):
		return null
	return vfx.callv(method_name, args)
