class_name UnlitChoirBoss
extends XDimensionCreature
## X-Dimension Portal Boss: The Unlit Choir (Compendium §5, §10).
## Recombines Core 5 rules into a souls-hard 3-phase climax WITHOUT replacing
## R12's Hollow Shoebill underground finale:
##   - Dormant/intangible preview while Light > 0 (or after defeat).
##   - Awakens with short_silence intro cue when GameState.x_dim_active == true.
##   - Phase 1 (320..200 HP): moving body sweep, 3 countable vulnerable nodes
##     (pebbles crack/stagger), cyan-parryable Crest Lash.
##   - Phase 2 (200..90 HP): adds temporary light-trail-tracking lash (Wick Leech),
##     crimson-evade non-homing sound-committed slam (Null Hound), and timed
##     detonating shells (Spike Buster).
##   - Phase 3 (<=90 HP): enters repeating 3-beat pattern; interrupting it via
##     cyan parry, pebble hit, or node break exposes the final core (1.6x damage).
##   - Defeat sets GameState.x_dim_boss_dead / x_dim_portal_open and spawns
##     XDimensionPortal restoring 100% Light.
## Strictly typed GDScript 2.0, zero coroutines.

enum BossState {
	DORMANT_PREVIEW,
	INTRO_SILENCE,
	BODY_SWEEP,
	CYAN_LASH_WINDUP,
	CYAN_LASH_ACTIVE,
	TRAIL_LASH,
	SOUND_SLAM_WINDUP,
	SOUND_SLAM_ACTIVE,
	SHELL_VOLLEY,
	REPEATING_PATTERN,
	FINAL_CORE_EXPOSED,
	STAGGERED_BOSS,
	DEAD_BOSS,
}

signal phase_changed(phase: int)
signal pattern_interrupted
signal final_core_exposed
signal portal_spawned(portal: Node2D)
signal defeated

const TITLE_P1: String = "THE UNLIT CHOIR"
const TITLE_P2: String = "THE UNLIT CHOIR -- HARMONIC BREAK"
const TITLE_P3: String = "THE UNLIT CHOIR -- EXPOSED CORE"
const PORTAL_SCENE: PackedScene = preload("res://scenes/world/x_dim_portal.tscn")
const COMBAT_VFX_SCRIPT: Script = preload("res://scripts/systems/combat_vfx.gd")

const RIM_PARRYABLE_COLOR: Color = Color("#38F5FF")
const RIM_UNPARRYABLE_COLOR: Color = Color("#A63434")
const NODE_OUTLINE_COLOR: Color = Color(0.05, 0.06, 0.06, 0.94)
const NODE_CORE_COLOR: Color = Color(0.95, 0.98, 0.96, 0.98)
const CORE_EXPOSED_COL: Color = Color(0.98, 1.0, 0.96, 0.96)

const INTRO_SILENCE_SEC: float = 0.85
const BODY_SWEEP_SEC: float = 2.05
const CYAN_WINDUP_SEC: float = 0.50
const CYAN_ACTIVE_SEC: float = 0.30
const TRAIL_LASH_SEC: float = 0.65
const SLAM_WINDUP_SEC: float = 0.52
const SLAM_ACTIVE_SEC: float = 0.28
const SHELL_VOLLEY_SEC: float = 0.72
const SHELL_FUSE_SEC: float = 1.15
const SHELL_BLAST_RADIUS_PX: float = 96.0
const STAGGER_DURATION_SEC: float = 2.20
const FINAL_CORE_DURATION_SEC: float = 3.80
const FINAL_CORE_DAMAGE_MULT: float = 1.60
const STAGGER_DAMAGE_MULT: float = 1.40
const P2_HP_THRESHOLD: float = 200.0
const P3_HP_THRESHOLD: float = 90.0
const PATTERN_DAMAGE_INTERRUPT: float = 45.0

@export var portal_spawn_pos: Vector2 = Vector2(1300.0, 720.0)
@export var arena_min_x: float = 220.0
@export var arena_max_x: float = 1980.0
@export var arena_floor_y: float = 720.0
@export var max_vulnerable_nodes: int = 3

var boss_state: BossState = BossState.DORMANT_PREVIEW
var boss_phase: int = 1

var _vulnerable_nodes: int = 3
var _state_timer: float = 0.0
var _phase_clock: float = 0.0
var _beat_index: int = 0
var _attack_hit_done: bool = false
var _pattern_dmg_accum: float = 0.0
var _slam_target: Vector2 = Vector2.ZERO
var _trail_target: Vector2 = Vector2.ZERO
var _shells: Array[Dictionary] = []
var _spawned_portal: Node2D = null
var _intro_fired: bool = false
var _repeating_active: bool = false
var _repeating_sub_beat: int = 0


func _init() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	creature_id = &"unlit_choir_boss"
	max_health = 320.0
	move_speed = 210.0
	light_reward = 0.0
	knockback_resistance = 0.75
	contact_damage_hearts = 1
	activation_cue = &"short_silence"
	passive_habit = PassiveHabit.PATROL
	passive_step_fps = 3.5
	hostile_step_fps = 7.5


func _on_creature_ready() -> void:
	add_to_group(&"x_dim_boss")
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	_vulnerable_nodes = maxi(max_vulnerable_nodes, 1)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and bool(gs.get(&"x_dim_boss_dead")):
		_dead = true
		x_mode = XMode.DEAD
		boss_state = BossState.DEAD_BOSS
		visible = false
		if _collider != null:
			_collider.set_deferred(&"disabled", true)
		if bool(gs.get(&"x_dim_portal_open")) and bool(gs.get(&"x_dim_active")):
			spawn_portal()
		return
	var start_xdim: bool = gs != null and bool(gs.get(&"x_dim_active"))
	if start_xdim:
		_enter_intro_silence()
	else:
		_enter_dormant_preview()


func _on_became_hostile() -> void:
	if _dead:
		return
	if boss_state == BossState.DORMANT_PREVIEW:
		_enter_intro_silence()


func _on_became_passive() -> void:
	if _dead:
		return
	_shells.clear()
	_repeating_active = false
	_hide_boss_bar()
	_enter_dormant_preview()


func _enter_dormant_preview() -> void:
	boss_state = BossState.DORMANT_PREVIEW
	modulate.a = 0.28
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	queue_redraw()


func _enter_intro_silence() -> void:
	boss_state = BossState.INTRO_SILENCE
	_state_timer = INTRO_SILENCE_SEC
	_intro_fired = true
	modulate.a = 1.0
	if _collider != null:
		_collider.set_deferred(&"disabled", false)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"trigger_silence"):
		ad.call(&"trigger_silence", 0.65)
	_play_xdim_cue(&"short_silence", -4.0, 1.0)
	_update_boss_bar()
	queue_redraw()


func take_damage(amount: float, from_xdim_blast: bool = false) -> void:
	if _dead or boss_state == BossState.DORMANT_PREVIEW or boss_state == BossState.DEAD_BOSS:
		return
	var eff: float = maxf(amount, 0.0)
	if boss_state == BossState.FINAL_CORE_EXPOSED:
		eff *= FINAL_CORE_DAMAGE_MULT
	elif boss_state == BossState.STAGGERED_BOSS:
		eff *= STAGGER_DAMAGE_MULT
	super.take_damage(eff, from_xdim_blast)
	_update_boss_bar()


func _on_damaged(amount: float, _from_blast: bool) -> void:
	if _dead:
		return
	if boss_state == BossState.REPEATING_PATTERN or _repeating_active:
		_pattern_dmg_accum += amount
		if _pattern_dmg_accum >= PATTERN_DAMAGE_INTERRUPT and boss_state != BossState.FINAL_CORE_EXPOSED:
			_pattern_dmg_accum = 0.0
			_expose_final_core()
			return

	_check_phase_thresholds()


func receive_pebble_hit(_damage: float, _pebble: Node = null) -> bool:
	if _dead or boss_state == BossState.DORMANT_PREVIEW or boss_state == BossState.DEAD_BOSS:
		return false
	if _vulnerable_nodes > 0:
		_vulnerable_nodes -= 1
	_play_xdim_cue(&"segment_rattle", -6.0, 1.18)
	if boss_phase >= 3 and (_repeating_active or boss_state == BossState.REPEATING_PATTERN):
		_expose_final_core()
	elif boss_state != BossState.FINAL_CORE_EXPOSED:
		_enter_staggered()
	queue_redraw()
	return false


func _check_phase_thresholds() -> void:
	if boss_phase == 1 and health <= P2_HP_THRESHOLD:
		boss_phase = 2
		_vulnerable_nodes = maxi(_vulnerable_nodes, 2)
		_beat_index = 0
		_play_xdim_cue(&"segment_rattle", -5.0, 0.90)
		phase_changed.emit(2)
		_update_boss_bar()
	if boss_phase == 2 and health <= P3_HP_THRESHOLD:
		boss_phase = 3
		_vulnerable_nodes = maxi(_vulnerable_nodes, 1)
		_pattern_dmg_accum = 0.0
		_enter_repeating_pattern()
		phase_changed.emit(3)
		_update_boss_bar()


func _enter_repeating_pattern() -> void:
	_repeating_active = true
	_repeating_sub_beat = 0
	boss_state = BossState.REPEATING_PATTERN
	_state_timer = 0.55
	_play_xdim_cue(&"segment_rattle", -5.0, 1.05)
	if _stepper != null:
		_stepper.set_cycle(PackedInt32Array([2, 3, 4]))
	queue_redraw()


func _expose_final_core() -> void:
	_repeating_active = false
	boss_state = BossState.FINAL_CORE_EXPOSED
	_state_timer = FINAL_CORE_DURATION_SEC
	velocity = Vector2.ZERO
	_play_xdim_cue(&"death_rattle", -7.0, 1.10)
	if _stepper != null:
		_stepper.set_locked_frame(5)
		_stepper.set_telegraph_rim(CORE_EXPOSED_COL, 0.45 if _is_reduce_flashing() else 0.95)
	pattern_interrupted.emit()
	final_core_exposed.emit()
	_update_boss_bar()
	queue_redraw()


func _enter_staggered() -> void:
	boss_state = BossState.STAGGERED_BOSS
	_state_timer = STAGGER_DURATION_SEC
	velocity = Vector2.ZERO
	if _stepper != null:
		_stepper.set_locked_frame(5)
		_stepper.set_telegraph_rim(HOSTILE_RIM_COLOR, 0.35 if _is_reduce_flashing() else 0.85)
	pattern_interrupted.emit()
	queue_redraw()


func _on_fatal_damage(_from_xdim_blast: bool) -> void:
	if _dead:
		return
	_dead = true
	x_mode = XMode.DEAD
	boss_state = BossState.DEAD_BOSS
	velocity = Vector2.ZERO
	_shells.clear()
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
	_hide_boss_bar()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"x_dim_boss_dead", true)
		gs.set(&"x_dim_portal_open", true)
		if gs.has_method(&"record_bestiary_kill"):
			gs.call(&"record_bestiary_kill", &"unlit_choir_boss")
	_play_xdim_cue(&"death_rattle", -3.0, 0.92)
	_play_creature_sfx(&"bayer_dissolve", -6.0)
	spawn_portal()
	defeated.emit()
	mode_changed.emit(x_mode)
	if _stepper != null:
		_stepper.start_dissolve(true)
	else:
		queue_free()


func spawn_portal() -> Node2D:
	if _spawned_portal != null and is_instance_valid(_spawned_portal):
		return _spawned_portal
	var room: Node = get_parent()
	if room == null:
		return null
	var portal: Node2D = PORTAL_SCENE.instantiate() as Node2D
	if portal == null:
		return null
	portal.name = &"XDimensionPortal"
	portal.position = Vector2(clampf(portal_spawn_pos.x, arena_min_x, arena_max_x), arena_floor_y)
	if room.is_node_ready():
		room.add_child(portal)
	else:
		room.add_child.call_deferred(portal)
	_spawned_portal = portal
	portal_spawned.emit(portal)
	return portal


func _physics_process(delta: float) -> void:
	if _dead or boss_state == BossState.DEAD_BOSS:
		return
	_tick_common(delta)
	_phase_clock += delta
	_step_shells(delta)

	if boss_state == BossState.DORMANT_PREVIEW:
		var target_d: Vector2 = _home_pos + Vector2(sin(_phase_clock * 0.8) * 90.0, cos(_phase_clock * 0.6) * 20.0)
		velocity = (target_d - global_position) * 2.0
		move_and_slide()
		queue_redraw()
		return

	if boss_state == BossState.INTRO_SILENCE:
		_state_timer = maxf(0.0, _state_timer - delta)
		velocity = Vector2.ZERO
		if _state_timer <= 0.0:
			boss_state = BossState.BODY_SWEEP
			_state_timer = BODY_SWEEP_SEC
			_play_xdim_cue(&"segment_rattle", -6.0, 0.96)
			_update_boss_bar()
		queue_redraw()
		return

	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)

	match boss_state:
		BossState.BODY_SWEEP:
			_state_timer = maxf(0.0, _state_timer - delta)
			var sweep_x: float = lerpf(arena_min_x + 120.0, arena_max_x - 120.0, 0.5 + 0.42 * sin(_phase_clock * 1.15))
			var sweep_y: float = 280.0 + sin(_phase_clock * 2.3) * 78.0
			velocity = ((Vector2(sweep_x, sweep_y) - global_position) * 3.0).limit_length(move_speed)
			if _stepper != null:
				_stepper.set_cycle(PackedInt32Array([0, 1]))
			_check_player_contact(56.0)
			if _state_timer <= 0.0:
				_pick_next_attack()
		BossState.CYAN_LASH_WINDUP:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 400.0 * delta)
			if _state_timer <= 0.0:
				boss_state = BossState.CYAN_LASH_ACTIVE
				_state_timer = CYAN_ACTIVE_SEC
				_attack_hit_done = false
				if _stepper != null:
					_stepper.set_locked_frame(2)
		BossState.CYAN_LASH_ACTIVE:
			_state_timer = maxf(0.0, _state_timer - delta)
			if has_pl and not _attack_hit_done:
				var dist: float = global_position.distance_to(pl.global_position + Vector2(0.0, -32.0))
				if dist <= 185.0:
					_attack_hit_done = true
					if pl.is_parrying:
						pl.on_parry_success(global_position)
						if boss_phase >= 3 and _repeating_active:
							_expose_final_core()
						else:
							_enter_staggered()
						return
					elif pl.has_method(&"take_heart_damage"):
						pl.call(&"take_heart_damage", 1, global_position)
			if _state_timer <= 0.0:
				_finish_attack_step()
		BossState.TRAIL_LASH:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = ((_trail_target - global_position) * 4.5).limit_length(move_speed * 2.1)
			_check_player_contact(56.0)
			if _state_timer <= 0.0:
				_finish_attack_step()
		BossState.SOUND_SLAM_WINDUP:
			_state_timer = maxf(0.0, _state_timer - delta)
			var hover_above: Vector2 = Vector2(_slam_target.x, maxf(170.0, _slam_target.y - 260.0))
			velocity = ((hover_above - global_position) * 3.8).limit_length(move_speed * 1.4)
			if _state_timer <= 0.0:
				boss_state = BossState.SOUND_SLAM_ACTIVE
				_state_timer = SLAM_ACTIVE_SEC
				_attack_hit_done = false
				if _stepper != null:
					_stepper.set_locked_frame(3)
		BossState.SOUND_SLAM_ACTIVE:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = ((_slam_target - global_position) * 8.0).limit_length(move_speed * 3.4)
			if has_pl and not _attack_hit_done and global_position.distance_to(pl.global_position) <= 108.0:
				_attack_hit_done = true
				if pl.has_method(&"take_heart_damage"):
					pl.call(&"take_heart_damage", 2, global_position)
			if _state_timer <= 0.0:
				_play_creature_sfx(&"bulkhead_slam", -6.0)
				_finish_attack_step()
		BossState.SHELL_VOLLEY:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 320.0 * delta)
			if _state_timer <= 0.0:
				_finish_attack_step()
		BossState.REPEATING_PATTERN:
			_state_timer = maxf(0.0, _state_timer - delta)
			if _state_timer <= 0.0:
				_advance_repeating_beat()
		BossState.FINAL_CORE_EXPOSED:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 400.0 * delta)
			if _state_timer <= 0.0:
				_enter_repeating_pattern()
		BossState.STAGGERED_BOSS:
			_state_timer = maxf(0.0, _state_timer - delta)
			velocity = velocity.move_toward(Vector2.ZERO, 400.0 * delta)
			if _state_timer <= 0.0:
				boss_state = BossState.BODY_SWEEP
				_state_timer = BODY_SWEEP_SEC
				_apply_mode_visuals()

	global_position.x = clampf(global_position.x, arena_min_x, arena_max_x)
	move_and_slide()
	queue_redraw()


func _pick_next_attack() -> void:
	_beat_index += 1
	if boss_phase == 1:
		_start_cyan_crest_lash()
	elif boss_phase == 2:
		match _beat_index % 3:
			0:
				_start_trail_lash()
			1:
				_start_sound_slam()
			_:
				_start_shell_volley()
	else:
		_enter_repeating_pattern()


func _advance_repeating_beat() -> void:
	var sub: int = _repeating_sub_beat % 3
	_repeating_sub_beat += 1
	match sub:
		0:
			_start_cyan_crest_lash()
		1:
			_start_sound_slam()
		_:
			_start_shell_volley()


func _finish_attack_step() -> void:
	_apply_mode_visuals()
	if boss_phase >= 3 and _repeating_active:
		boss_state = BossState.REPEATING_PATTERN
		_state_timer = 0.45
	else:
		boss_state = BossState.BODY_SWEEP
		_state_timer = BODY_SWEEP_SEC


func _start_cyan_crest_lash() -> void:
	boss_state = BossState.CYAN_LASH_WINDUP
	_state_timer = CYAN_WINDUP_SEC
	_play_creature_sfx(&"parry_glint_cue", -5.0, 1.0)
	COMBAT_VFX_SCRIPT.call(&"spawn_telegraph_glint", self, Vector2(0.0, -56.0), true, CYAN_WINDUP_SEC, 1.25)
	if _stepper != null:
		_stepper.set_locked_frame(2)
		_stepper.set_telegraph_rim(RIM_PARRYABLE_COLOR, 0.45 if _is_reduce_flashing() else 0.96)


func _start_trail_lash() -> void:
	boss_state = BossState.TRAIL_LASH
	_state_timer = TRAIL_LASH_SEC
	var ltm: LightTrailManager = _get_light_trail_manager()
	var pl: PlayerFSM = _find_player()
	if ltm != null:
		var tr: Dictionary = ltm.get_newest_active_trail()
		if not tr.is_empty():
			_trail_target = tr["start"] as Vector2
		else:
			_trail_target = pl.global_position if pl != null else _home_pos
	else:
		_trail_target = pl.global_position if pl != null else _home_pos
	_play_xdim_cue(&"segment_rattle", -6.0, 1.15)


func _start_sound_slam() -> void:
	boss_state = BossState.SOUND_SLAM_WINDUP
	_state_timer = SLAM_WINDUP_SEC
	var ltm: LightTrailManager = _get_light_trail_manager()
	var pl: PlayerFSM = _find_player()
	if ltm != null:
		var ev: Dictionary = ltm.get_latest_sound_event()
		if not ev.is_empty():
			_slam_target = Vector2((ev["pos"] as Vector2).x, arena_floor_y - 42.0)
		else:
			_slam_target = Vector2(pl.global_position.x if pl != null else _home_pos.x, arena_floor_y - 42.0)
	else:
		_slam_target = Vector2(pl.global_position.x if pl != null else _home_pos.x, arena_floor_y - 42.0)
	_play_creature_sfx(&"unparryable_warn_cue", -5.0, 1.0)
	COMBAT_VFX_SCRIPT.call(&"spawn_telegraph_glint", self, Vector2(0.0, -56.0), false, SLAM_WINDUP_SEC, 1.35)
	if _stepper != null:
		_stepper.set_locked_frame(3)
		_stepper.set_telegraph_rim(RIM_UNPARRYABLE_COLOR, 0.45 if _is_reduce_flashing() else 0.96)


func _start_shell_volley() -> void:
	boss_state = BossState.SHELL_VOLLEY
	_state_timer = SHELL_VOLLEY_SEC
	for side: float in [-1.0, 1.0]:
		var sx: float = clampf(global_position.x + side * 140.0, arena_min_x + 40.0, arena_max_x - 40.0)
		_shells.append({
			"pos": Vector2(sx, arena_floor_y - 26.0),
			"fuse": SHELL_FUSE_SEC,
		})
	_play_xdim_cue(&"death_rattle", -6.0, 1.08)
	if _stepper != null:
		_stepper.set_locked_frame(4)


func _step_shells(delta: float) -> void:
	if _shells.is_empty():
		return
	var pl: PlayerFSM = _find_player()
	var has_pl: bool = pl != null and is_instance_valid(pl)
	var i: int = _shells.size() - 1
	while i >= 0:
		var s: Dictionary = _shells[i]
		var fuse: float = float(s["fuse"]) - delta
		if fuse <= 0.0:
			var p: Vector2 = s["pos"] as Vector2
			_play_creature_sfx(&"bulkhead_slam", -9.0, 1.25)
			if has_pl and pl.global_position.distance_to(p) <= SHELL_BLAST_RADIUS_PX:
				if pl.has_method(&"take_heart_damage"):
					pl.call(&"take_heart_damage", 1, p)
			_shells.remove_at(i)
		else:
			s["fuse"] = fuse
			_shells[i] = s
		i -= 1


func _update_boss_bar() -> void:
	var room: Node = get_parent()
	if room == null or not room.has_method(&"show_boss_health"):
		return
	var title: String = TITLE_P1
	if boss_phase == 2:
		title = TITLE_P2
	elif boss_phase >= 3:
		title = TITLE_P3
	room.call(&"show_boss_health", title, health, max_health)


func _hide_boss_bar() -> void:
	var room: Node = get_parent()
	if room != null and room.has_method(&"hide_boss_health"):
		room.call(&"hide_boss_health")


func _draw() -> void:
	if _dead or boss_state == BossState.DEAD_BOSS:
		return
	# Countable pale vulnerable nodes around rib-crown
	for i: int in range(_vulnerable_nodes):
		var ang: float = PI + (float(i + 1) / float(_vulnerable_nodes + 1)) * PI
		var np := Vector2(cos(ang) * 76.0, sin(ang) * 44.0 - 20.0)
		draw_circle(np, 12.0, NODE_OUTLINE_COLOR)
		draw_circle(np, 8.5, NODE_CORE_COLOR)
		draw_arc(np, 13.5, 0.0, TAU, 16, HOSTILE_RIM_COLOR, 1.6)

	if is_cyan_attack_active():
		draw_arc(Vector2.ZERO, 108.0, -0.9, 0.9, 20, RIM_PARRYABLE_COLOR, 4.0)
		draw_arc(Vector2.ZERO, 108.0, PI - 0.9, PI + 0.9, 20, RIM_PARRYABLE_COLOR, 4.0)
		# Non-color diamond parry reticle (+)
		var rc := Vector2(0.0, -56.0)
		draw_polyline(PackedVector2Array([
			rc + Vector2(0.0, -18.0), rc + Vector2(18.0, 0.0), rc + Vector2(0.0, 18.0), rc + Vector2(-18.0, 0.0), rc + Vector2(0.0, -18.0),
		]), RIM_PARRYABLE_COLOR, 2.5)
		draw_line(rc + Vector2(-24.0, 0.0), rc + Vector2(24.0, 0.0), RIM_PARRYABLE_COLOR, 2.0)
		draw_line(rc + Vector2(0.0, -24.0), rc + Vector2(0.0, 24.0), RIM_PARRYABLE_COLOR, 2.0)
	elif is_crimson_attack_active():
		var sl: Vector2 = _slam_target - global_position
		draw_line(Vector2.ZERO, sl, Color(RIM_UNPARRYABLE_COLOR.r, RIM_UNPARRYABLE_COLOR.g, RIM_UNPARRYABLE_COLOR.b, 0.55), 14.0)
		draw_arc(sl, 76.0, 0.0, TAU, 24, RIM_UNPARRYABLE_COLOR, 3.0)
		# Non-color heavy diagonal X evade cross at impact point
		draw_line(sl + Vector2(-34.0, -34.0), sl + Vector2(34.0, 34.0), RIM_UNPARRYABLE_COLOR, 4.5)
		draw_line(sl + Vector2(-34.0, 34.0), sl + Vector2(34.0, -34.0), RIM_UNPARRYABLE_COLOR, 4.5)
	elif boss_state == BossState.FINAL_CORE_EXPOSED:
		draw_circle(Vector2.ZERO, 24.0, CORE_EXPOSED_COL)
		draw_arc(Vector2.ZERO, 42.0 + sin(_phase_clock * 12.0) * 6.0, 0.0, TAU, 24, CORE_EXPOSED_COL, 3.2)

	for s: Dictionary in _shells:
		var sp: Vector2 = (s["pos"] as Vector2) - global_position
		var frac: float = 1.0 - clampf(float(s["fuse"]) / SHELL_FUSE_SEC, 0.0, 1.0)
		draw_circle(sp, 11.0, NODE_OUTLINE_COLOR)
		draw_circle(sp, 7.5, NODE_CORE_COLOR)
		draw_arc(sp, lerpf(18.0, SHELL_BLAST_RADIUS_PX, frac), 0.0, TAU, 20, RIM_UNPARRYABLE_COLOR, 2.0)


func force_enter_repeating_pattern() -> void:
	boss_phase = 3
	health = minf(health, P3_HP_THRESHOLD)
	_enter_repeating_pattern()
	_update_boss_bar()


func trigger_cyan_parry_interrupt() -> void:
	if boss_phase >= 3 and _repeating_active:
		_expose_final_core()
	else:
		_enter_staggered()


func get_boss_phase() -> int:
	return boss_phase


func get_boss_state() -> int:
	return int(boss_state)


func get_vulnerable_node_count() -> int:
	return _vulnerable_nodes


func is_cyan_attack_active() -> bool:
	return boss_state == BossState.CYAN_LASH_WINDUP or boss_state == BossState.CYAN_LASH_ACTIVE


func is_crimson_attack_active() -> bool:
	return boss_state == BossState.SOUND_SLAM_WINDUP or boss_state == BossState.SOUND_SLAM_ACTIVE


func is_final_core_exposed() -> bool:
	return boss_state == BossState.FINAL_CORE_EXPOSED


func is_repeating_pattern() -> bool:
	return _repeating_active or boss_state == BossState.REPEATING_PATTERN


func get_active_shell_count() -> int:
	return _shells.size()


func get_spawned_portal() -> Node2D:
	return _spawned_portal
