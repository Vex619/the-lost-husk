class_name PlayerFSM
extends CharacterBody2D
## Finite state machine controller for the pixel-retro wanderer protagonist.
##
## Drives all 7 core states (IDLE, RUN, JUMP, FALL, WALL_SLIDE, ATTACK, DEATH)
## with purely melee polearm combat (forward, up, and airborne down-pogo)
## using strict GDScript 2.0 static typing and zero coroutines.

enum State {
	IDLE,
	RUN,
	JUMP,
	FALL,
	WALL_SLIDE,
	ATTACK,
	DEATH,
}

const STATE_ANIMATIONS: Dictionary[State, StringName] = {
	State.IDLE: &"idle",
	State.RUN: &"run",
	State.JUMP: &"jump",
	State.FALL: &"fall",
	State.WALL_SLIDE: &"wall_slide",
	State.ATTACK: &"attack",
	State.DEATH: &"death",
}

const ANIM_STRIPS: Dictionary[StringName, Array] = {
	&"idle": ["res://assets/player/idle.png", 4, 4.5, true],
	&"walk": ["res://assets/player/walk.png", 6, 8.5, true],
	&"run": ["res://assets/player/run.png", 6, 11.5, true],
	&"run_start": ["res://assets/player/run_start.png", 3, 16.0, false],
	&"run_stop": ["res://assets/player/run_stop.png", 3, 14.0, false],
	&"turn": ["res://assets/player/turn.png", 2, 16.0, false],
	&"land": ["res://assets/player/land.png", 2, 15.0, false],
	&"jump": ["res://assets/player/jump.png", 2, 8.0, false],
	&"fall": ["res://assets/player/fall.png", 2, 8.0, true],
	&"wall_slide": ["res://assets/player/wall_slide.png", 2, 6.0, true],
	&"attack": ["res://assets/player/attack.png", 3, 18.0, false],
	&"death": ["res://assets/player/death.png", 3, 7.0, false],
}

const FRAME_SIZE: int = 160
const SURFACE_TYPES: Array[StringName] = [
	&"stone",
	&"tile",
	&"metal_grate",
	&"wet_sludge",
	&"organic_rot",
]
const SURFACE_PUFF_COLORS: Dictionary[StringName, Color] = {
	&"stone": Color("#382936"),
	&"tile": Color("#7D857B"),
	&"metal_grate": Color("#4D4730"),
	&"wet_sludge": Color("#22302B"),
	&"organic_rot": Color("#4A2029"),
}

const ACTION_MOVE_LEFT: StringName = &"move_left"
const ACTION_MOVE_RIGHT: StringName = &"move_right"
const ACTION_MOVE_UP: StringName = &"move_up"
const ACTION_MOVE_DOWN: StringName = &"move_down"
const ACTION_JUMP: StringName = &"jump"
const ACTION_ATTACK: StringName = &"attack"
const ACTION_PEBBLE_THROW: StringName = &"pebble_throw"
const ACTION_HEAL: StringName = &"heal"
const ACTION_PARRY: StringName = &"parry"
const ACTION_CONSUME: StringName = &"consume"
const ACTION_SHAPESHIFT: StringName = &"shapeshift"
const ACTION_ABILITY_CAST: StringName = &"ability_cast"
const ACTION_SLOT_1: StringName = &"slot_1"
const ACTION_SLOT_2: StringName = &"slot_2"

const PEBBLE_SCRIPT: Script = preload("res://scripts/player/pebble_projectile.gd")
const SHAPESHIFT_CONTROLLER_SCRIPT: Script = preload("res://scripts/player/shapeshift_controller.gd")
const ABILITY_CONTROLLER_SCRIPT: Script = preload("res://scripts/player/ability_controller.gd")
const COMBAT_VFX_SCRIPT: Script = preload("res://scripts/systems/combat_vfx.gd")
const ACTOR_RIM_SHADER: Shader = preload("res://shaders/actor_rim_light.gdshader")
const DIEGETIC_ARC_SHADER: Shader = preload("res://shaders/diegetic_arc_hud.gdshader")
const PARRY_WARD_TEX_PATH: String = "res://assets/art/ch01/vfx/parry_ward_sheet.png"

signal state_changed(previous_state: State, new_state: State)
signal sanity_changed(current_sanity: float, max_sanity: float)
signal hearts_changed(current_hearts: int, max_hearts: int)
signal grace_state_changed(active: bool, remaining_sec: float)
signal heal_progress_changed(progress: float, active: bool)
signal parry_state_changed(active: bool)
signal parry_deflected(origin: Vector2, dir: Vector2, is_cyan: bool)
signal pebble_thrown(pebble: Node2D)
signal melee_attack_triggered(slash_direction: Vector2)
signal shard_attack_triggered(facing_direction: float)
signal corpse_consumed(corpse_type: StringName)
signal nearby_corpse_changed(corpse_type: StringName)
signal died

@export_group("Movement")
const COYOTE_TICKS: int = 6
@export var move_speed: float = 340.0
@export var ground_acceleration: float = 1800.0
@export var ground_friction: float = 2000.0
@export var air_acceleration: float = 1200.0
@export var jump_velocity: float = -720.0
@export var wall_slide_speed: float = 90.0
@export var wall_jump_velocity: Vector2 = Vector2(360.0, -680.0)
@export var wall_stick_grace: float = 0.10
@export var wall_coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.10
@export var wall_jump_lock_time: float = 0.09
@export var wall_probe_distance: float = 4.0
@export var max_fall_speed: float = 960.0
@export var corner_correction_px: float = 8.0
@export var float_fall_speed: float = 120.0
@export var float_brake_accel: float = 2600.0
@export var float_horizontal_speed: float = 285.0
@export var float_air_acceleration: float = 1450.0
@export var float_neutral_drag: float = 1750.0

@export_group("Timers")
@export var attack_duration: float = 0.50
@export var attack_cooldown: float = 0.60
@export var default_poison_duration: float = 3.0
@export var safe_position_interval: float = 0.30

@export_group("Sanity")
@export var max_sanity: float = 100.0
@export var passive_sanity_drain: float = 1.25
@export var poison_sanity_drain: float = 5.0
@export var grace_duration: float = 5.0
@export var grace_visual_light: float = 10.0
@export var heal_cost: float = 30.0
@export var heal_channel_time: float = 1.0

@export_group("Combat")
@export var max_hearts: int = 5
@export var attack_damage: float = 35.0
@export var attack_knockback: float = 420.0
@export var melee_reach: float = 58.0
@export var melee_center_y: float = -42.0
@export var hurt_invuln_duration: float = 1.0
@export var knockback_lock_duration: float = 0.18
@export var default_stun_duration: float = 1.5
@export var hurt_knockback_velocity: Vector2 = Vector2(220.0, -220.0)
@export var parry_duration: float = 0.20
@export var parry_cooldown: float = 0.55
@export var attack_buffer_time: float = 0.12
@export var parry_buffer_time: float = 0.12
@export var pebble_buffer_time: float = 0.10
@export var pebble_speed: float = 760.0
@export var pebble_damage: float = 15.0
@export var pebble_cooldown: float = 0.28

@export_group("Visuals")
@export var animated_sprite: AnimatedSprite2D = null
@export var lantern_light: PointLight2D = null

var current_state: State = State.IDLE
var state_elapsed: float = 0.0
var facing_direction: float = 1.0
var hearts: int = 5
var sanity: float = 80.0
var sanity_drain_paused: bool = false
var is_parrying: bool = false
var last_safe_position: Vector2 = Vector2.ZERO
var lantern_energy_scale: float = 1.0
var floor_traction_scale: float = 1.0
var is_floating: bool = false

var _attack_timer: float = 0.0
var _attack_cooldown_timer: float = 0.0
var _poison_timer: float = 0.0
var _snare_timer: float = 0.0
var _snare_speed_scale: float = 1.0
var _stun_timer: float = 0.0
var _knockback_lock_timer: float = 0.0
var _in_grace_phase: bool = false
var _grace_timer: float = 0.0
var _heal_channel_timer: float = 0.0
var _is_healing: bool = false
var _parry_timer: float = 0.0
var _parry_cooldown_timer: float = 0.0
var _pebble_cooldown_timer: float = 0.0
var _shapeshift_controller: Node = null
var _ability_controller: Node = null
var _last_nearby_corpse_type: StringName = &""
var _safe_pos_timer: float = 0.0
var _hurt_invuln_timer: float = 0.0
var _cinematic_grace_timer: float = 0.0
var _hurt_flash_timer: float = 0.0
var _poison_flash_timer: float = 0.0
var _was_hurt_visual: bool = false
var _lantern_phase: float = 0.0
var _jump_buffer_timer: float = 0.0
var _attack_buffer_timer: float = 0.0
var _parry_buffer_timer: float = 0.0
var _pebble_buffer_timer: float = 0.0
var _base_sprite_scale: Vector2 = Vector2(0.725, 0.725)
var _squash_scale: Vector2 = Vector2.ONE
var _wall_coyote_timer: float = 0.0
var _wall_stick_timer: float = 0.0
var _wall_jump_lock_timer: float = 0.0
var _coyote_ticks: int = 0
var _last_wall_normal_x: float = 0.0
var _last_air_vy: float = 0.0
var _trans_anim: StringName = &""
var _trans_timer: float = 0.0
var _last_step_anim: StringName = &""
var _last_step_frame: int = -1
var _puff_canvas: FootPuffCanvas = null
var _ward_visual: ParryWardVisual = null
var _float_visual: CloakFloatVisual = null
var _actor_rim_mat: ShaderMaterial = null
var _float_blend: float = 0.0
var _float_sfx_cd: float = 0.0
var _lantern_spring: SecondOrderDynamics = null
var _squash_spring: SecondOrderDynamics = null
var _bank_spring: SecondOrderDynamics = null


class ParryWardVisual extends Node2D:
	const HFRAMES: int = 4
	const PARRY_FPS: float = 14.0
	const HEAL_FPS: float = 10.0

	var parry_active: bool = false
	var heal_progress: float = 0.0
	var facing: float = 1.0
	var _sprite: Sprite2D = null
	var _arc_rect: ColorRect = null
	var _arc_mat: ShaderMaterial = null
	var _has_tex: bool = false
	var _anim_time: float = 0.0

	func _ready() -> void:
		_sprite = Sprite2D.new()
		_sprite.name = &"ParryWardSprite"
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.position = Vector2(0.0, -40.0)
		_sprite.visible = false
		_try_load_tex()
		add_child(_sprite)

		_arc_rect = ColorRect.new()
		_arc_rect.name = &"DiegeticHealArc"
		_arc_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_arc_rect.position = Vector2(-42.0, -82.0)
		_arc_rect.size = Vector2(84.0, 84.0)
		_arc_rect.color = Color.WHITE
		_arc_rect.visible = false
		_arc_mat = ShaderMaterial.new()
		_arc_mat.shader = DIEGETIC_ARC_SHADER
		_arc_mat.set_shader_parameter(&"inner_radius", 0.36)
		_arc_mat.set_shader_parameter(&"outer_radius", 0.44)
		_arc_mat.set_shader_parameter(&"fill_color", Color(0.220, 0.961, 1.0, 0.92))
		_arc_mat.set_shader_parameter(&"scrim_color", Color(0.016, 0.012, 0.020, 0.40))
		_arc_rect.material = _arc_mat
		add_child(_arc_rect)

	func _try_load_tex() -> void:
		if _has_tex or _sprite == null:
			return
		if ResourceLoader.exists(PARRY_WARD_TEX_PATH):
			var tex: Texture2D = load(PARRY_WARD_TEX_PATH) as Texture2D
			if tex != null:
				_sprite.texture = tex
				_sprite.hframes = HFRAMES
				_has_tex = true

	func tick(delta: float) -> void:
		if parry_active or heal_progress > 0.01:
			_anim_time += delta
			_sync_sprite()

	func set_state(p_parry: bool, p_heal: float, p_facing: float) -> void:
		if parry_active == p_parry and is_equal_approx(heal_progress, p_heal) and facing == p_facing:
			return
		var newly_active: bool = (p_parry and not parry_active) or (p_heal > 0.01 and heal_progress <= 0.01)
		parry_active = p_parry
		heal_progress = p_heal
		facing = p_facing
		if newly_active:
			_anim_time = 0.0
			_try_load_tex()
		_sync_sprite()
		queue_redraw()

	func _sync_sprite() -> void:
		if _arc_rect != null and _arc_mat != null:
			if heal_progress > 0.01:
				_arc_rect.visible = true
				_arc_mat.set_shader_parameter(&"fill_ratio", clampf(heal_progress, 0.0, 1.0))
				_arc_mat.set_shader_parameter(&"arc_alpha", 0.72 + 0.28 * clampf(heal_progress, 0.0, 1.0))
			else:
				_arc_rect.visible = false
		if _sprite == null:
			return
		if not _has_tex:
			_sprite.visible = false
			return
		if parry_active:
			_sprite.visible = true
			_sprite.flip_h = facing < 0.0
			_sprite.position = Vector2(roundf(facing * 14.0), -40.0)
			_sprite.scale = Vector2.ONE
			_sprite.frame = int(floorf(_anim_time * PARRY_FPS)) % 2
			_sprite.modulate = Color.WHITE
		elif heal_progress > 0.01:
			_sprite.visible = true
			_sprite.flip_h = false
			_sprite.position = Vector2(0.0, -40.0)
			var pulse: float = 0.88 + 0.16 * clampf(heal_progress, 0.0, 1.0) + 0.04 * sin(_anim_time * 12.0)
			_sprite.scale = Vector2(pulse, pulse)
			_sprite.frame = 2 + (int(floorf(_anim_time * HEAL_FPS)) % 2)
			_sprite.modulate = Color(1.0, 1.0, 1.0, 0.55 + 0.45 * clampf(heal_progress, 0.0, 1.0))
		else:
			_sprite.visible = false

	func _draw() -> void:
		if _has_tex:
			return
		var center := Vector2(0.0, -40.0)
		if parry_active:
			var ang: float = 0.0 if facing >= 0.0 else PI
			draw_arc(center, 44.0, ang - 1.1, ang + 1.1, 14, Color("#7D857B"), 5.0)
			draw_arc(center, 44.0, ang - 1.0, ang + 1.0, 14, Color("#38F5FF"), 2.0)
		if heal_progress > 0.01:
			draw_arc(center, 34.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(heal_progress, 0.0, 1.0), 20, Color("#38F5FF"), 2.0)


class FootPuffCanvas extends Node2D:
	const MAX_PUFFS: int = 16
	const PUFF_LIFETIME: float = 0.22

	var _puffs: Array[Dictionary] = []

	func spawn(world_pos: Vector2, color: Color, count: int, dir_x: float) -> void:
		for i in range(count):
			if _puffs.size() >= MAX_PUFFS:
				_puffs.remove_at(0)
			var spread_i: float = float(i) - float(count - 1) * 0.5
			var vx: float = dir_x * (18.0 + float(i) * 10.0) + spread_i * 14.0
			var vy: float = -12.0 - float(i % 2) * 14.0
			var px_size: float = 3.0 if (i % 2 == 0) else 2.0
			_puffs.append({
				"pos": world_pos + Vector2(spread_i * 3.0, float(-(i % 2) * 2)),
				"vel": Vector2(vx, vy),
				"size": px_size,
				"life": PUFF_LIFETIME,
				"max_life": PUFF_LIFETIME,
				"color": color,
			})
		queue_redraw()

	func tick(delta: float) -> void:
		if _puffs.is_empty():
			return
		var idx: int = _puffs.size() - 1
		while idx >= 0:
			var p: Dictionary = _puffs[idx]
			var life: float = float(p["life"]) - delta
			if life <= 0.0:
				_puffs.remove_at(idx)
			else:
				var vel: Vector2 = p["vel"] as Vector2
				vel.y += 45.0 * delta
				var pos: Vector2 = (p["pos"] as Vector2) + vel * delta
				p["life"] = life
				p["vel"] = vel
				p["pos"] = pos
				_puffs[idx] = p
			idx -= 1
		queue_redraw()

	func _draw() -> void:
		for p: Dictionary in _puffs:
			var life: float = float(p["life"])
			var max_life: float = maxf(float(p["max_life"]), 0.001)
			var alpha: float = clampf(life / max_life, 0.0, 1.0)
			var col: Color = p["color"] as Color
			col.a = alpha * 0.85
			var pos: Vector2 = (p["pos"] as Vector2) - global_position
			var px_size: float = float(p["size"])
			draw_rect(Rect2(Vector2(roundf(pos.x), roundf(pos.y)), Vector2(px_size, px_size)), col)


class CloakFloatVisual extends Node2D:
	## Pure-math pixel-crisp billowing cloak canopy & ascending updraft air-wisps
	## rendered beneath the wanderer during Space-bar Cloak Float (zero Polygon2D/Line2D).
	const MAX_WISPS: int = 14

	var _blend: float = 0.0
	var _time: float = 0.0
	var _glide_dir_x: float = 0.0
	var _wisp_cd: float = 0.0
	var _wisps: Array[Dictionary] = []

	func tick(delta: float, blend: float, glide_vx: float, origin_world: Vector2) -> void:
		var was_visible: bool = _blend > 0.01 or not _wisps.is_empty()
		_blend = clampf(blend, 0.0, 1.0)
		_glide_dir_x = clampf(glide_vx / 285.0, -1.0, 1.0)
		if _blend > 0.08:
			_time += delta
			_wisp_cd -= delta
			if _wisp_cd <= 0.0:
				_wisp_cd = 0.048
				if _wisps.size() >= MAX_WISPS:
					_wisps.remove_at(0)
				var lane: float = fmod(_time * 37.3 + float(_wisps.size()) * 11.7, 1.0) * 2.0 - 1.0
				_wisps.append({
					"pos": origin_world + Vector2(lane * 26.0, -6.0),
					"vel": Vector2(-_glide_dir_x * 46.0 + lane * 12.0, -68.0 - absf(lane) * 24.0),
					"life": 0.34,
					"max_life": 0.34,
					"w": 2.0,
					"h": 6.0 if absf(lane) < 0.55 else 4.0,
					"cyan": absf(lane) < 0.38,
				})

		var idx: int = _wisps.size() - 1
		while idx >= 0:
			var w: Dictionary = _wisps[idx]
			var life: float = float(w["life"]) - delta
			if life <= 0.0:
				_wisps.remove_at(idx)
			else:
				var vel: Vector2 = w["vel"] as Vector2
				w["pos"] = (w["pos"] as Vector2) + vel * delta
				w["life"] = life
				_wisps[idx] = w
			idx -= 1

		if _blend > 0.01 or not _wisps.is_empty() or was_visible:
			queue_redraw()

	func _draw() -> void:
		if _blend > 0.02:
			# Stepped billowing air cushion arcs under the wanderer's cloak hem
			var q_t: float = floorf(_time * 10.0) / 10.0
			var shift_x: float = -_glide_dir_x * 6.0
			for band: int in range(2):
				var y_off: float = -12.0 + float(band) * 7.0 + sin(q_t * 6.5 + float(band) * 1.9) * 1.5
				var half_span: float = (26.0 - float(band) * 6.0) * (0.75 + 0.25 * _blend)
				var alpha: float = _blend * (0.34 if band == 0 else 0.22)
				var col: Color = Color(0.220, 0.961, 1.0, alpha) if band == 0 else Color(0.490, 0.522, 0.482, alpha)
				var segs: int = 7
				for s: int in range(segs):
					var u: float = (float(s) / float(segs - 1)) * 2.0 - 1.0
					var sx: float = roundf(shift_x + u * half_span)
					var sy: float = roundf(y_off + u * u * 5.0 + sin(q_t * 8.0 + u * 4.0) * 1.2)
					draw_rect(Rect2(Vector2(sx - 2.0, sy), Vector2(4.0, 2.0)), col)

		for w: Dictionary in _wisps:
			var life: float = float(w["life"])
			var max_life: float = maxf(float(w["max_life"]), 0.001)
			var t: float = clampf(life / max_life, 0.0, 1.0)
			var col: Color = Color(0.220, 0.961, 1.0, t * 0.52) if bool(w["cyan"]) else Color(0.490, 0.522, 0.482, t * 0.42)
			var p: Vector2 = (w["pos"] as Vector2) - global_position
			draw_rect(Rect2(Vector2(roundf(p.x), roundf(p.y)), Vector2(float(w["w"]), float(w["h"]))), col)


func _ready() -> void:
	if animated_sprite == null:
		animated_sprite = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if animated_sprite != null:
		_base_sprite_scale = animated_sprite.scale
		_actor_rim_mat = ShaderMaterial.new()
		_actor_rim_mat.shader = ACTOR_RIM_SHADER
		_actor_rim_mat.set_shader_parameter(&"facing_sign", facing_direction)
		_actor_rim_mat.set_shader_parameter(&"float_glow_strength", 0.0)
		animated_sprite.material = _actor_rim_mat
	if lantern_light == null:
		lantern_light = get_node_or_null("LanternLight") as PointLight2D
	if lantern_light != null:
		lantern_light.position = Vector2(-26.0 * facing_direction, -44.0)
	_lantern_spring = SecondOrderDynamics.new(2.4, 0.54, 0.0, Vector3(-26.0 * facing_direction, -44.0, 0.0))
	_squash_spring = SecondOrderDynamics.new(5.2, 0.58, 0.95, Vector3(1.0, 1.0, 0.0))
	_bank_spring = SecondOrderDynamics.new(4.2, 0.68, 0.45, Vector3.ZERO)
	_puff_canvas = FootPuffCanvas.new()
	_puff_canvas.z_index = 2
	add_child(_puff_canvas)
	_float_visual = CloakFloatVisual.new()
	_float_visual.name = &"CloakFloatVisual"
	_float_visual.z_index = 1
	add_child(_float_visual)
	_ward_visual = ParryWardVisual.new()
	_ward_visual.z_index = 5
	add_child(_ward_visual)
	_shapeshift_controller = SHAPESHIFT_CONTROLLER_SCRIPT.new() as Node
	_shapeshift_controller.name = &"ShapeshiftController"
	add_child(_shapeshift_controller)
	_shapeshift_controller.call(&"setup", self)
	_ability_controller = ABILITY_CONTROLLER_SCRIPT.new() as Node
	_ability_controller.name = &"AbilityController"
	add_child(_ability_controller)
	_ability_controller.call(&"setup", self)
	_build_sprite_frames()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		hearts = clampi(int(gs.get(&"hearts")), 0, max_hearts)
		sanity = clampf(float(gs.get(&"sanity")), 0.0, max_sanity)
	else:
		hearts = max_hearts
		sanity = clampf(80.0, 0.0, max_sanity)
	last_safe_position = global_position
	_enter_state(current_state)
	hearts_changed.emit(hearts, max_hearts)
	sanity_changed.emit(sanity, max_sanity)


func _physics_process(delta: float) -> void:
	var gs_dlg: Node = get_node_or_null("/root/GameState")
	if gs_dlg != null and (bool(gs_dlg.get(&"dialogue_active")) or bool(gs_dlg.get(&"cinematic_active"))):
		_cancel_focus_heal()
		velocity.x = 0.0
		if not is_on_floor():
			velocity += get_gravity() * delta
		elif bool(gs_dlg.get(&"cinematic_active")) and current_state != State.IDLE and current_state != State.DEATH:
			transition_to(State.IDLE)
		move_and_slide()
		_update_lantern_light(delta)
		return
	state_elapsed += delta
	_attack_cooldown_timer = maxf(0.0, _attack_cooldown_timer - delta)
	_attack_timer = maxf(0.0, _attack_timer - delta)
	_poison_timer = maxf(0.0, _poison_timer - delta)
	_snare_timer = maxf(0.0, _snare_timer - delta)
	if _snare_timer <= 0.0:
		_snare_speed_scale = 1.0
	_stun_timer = maxf(0.0, _stun_timer - delta)
	_knockback_lock_timer = maxf(0.0, _knockback_lock_timer - delta)
	_parry_cooldown_timer = maxf(0.0, _parry_cooldown_timer - delta)
	_pebble_cooldown_timer = maxf(0.0, _pebble_cooldown_timer - delta)
	if _parry_timer > 0.0:
		_parry_timer = maxf(0.0, _parry_timer - delta)
		if _parry_timer <= 0.0 and is_parrying:
			is_parrying = false
			parry_state_changed.emit(false)
	_hurt_invuln_timer = maxf(0.0, _hurt_invuln_timer - delta)
	_cinematic_grace_timer = maxf(0.0, _cinematic_grace_timer - delta)
	_hurt_flash_timer = maxf(0.0, _hurt_flash_timer - delta)
	_poison_flash_timer = maxf(0.0, _poison_flash_timer - delta)
	if animated_sprite != null:
		if _hurt_flash_timer > 0.0:
			animated_sprite.modulate = Color(1.45, 0.35, 0.35, 1.0)
			_was_hurt_visual = true
		elif _poison_flash_timer > 0.0:
			animated_sprite.modulate = Color(0.55, 1.25, 0.65, 1.0)
			_was_hurt_visual = true
		elif _stun_timer > 0.0:
			animated_sprite.modulate = Color(0.95, 0.95, 0.65, 1.0)
			_was_hurt_visual = true
		elif _hurt_invuln_timer > 0.0:
			animated_sprite.modulate = Color(1.0, 0.85, 0.85, 0.55) if (int(floorf(_hurt_invuln_timer * 16.0)) % 2 == 0) else Color.WHITE
			_was_hurt_visual = true
		elif _was_hurt_visual:
			animated_sprite.modulate = Color.WHITE
			_was_hurt_visual = false
	_float_sfx_cd = maxf(0.0, _float_sfx_cd - delta)
	if is_floating and (current_state != State.FALL or is_on_floor() or is_transformed() or _stun_timer > 0.0 or _knockback_lock_timer > 0.0):
		is_floating = false
	var target_float_blend: float = 1.0 if is_floating else 0.0
	_float_blend = move_toward(_float_blend, target_float_blend, (7.5 if is_floating else 9.0) * delta)
	if _actor_rim_mat != null:
		_actor_rim_mat.set_shader_parameter(&"facing_sign", facing_direction)
		_actor_rim_mat.set_shader_parameter(&"float_glow_strength", _float_blend)
	if _float_visual != null:
		_float_visual.tick(delta, _float_blend, velocity.x, global_position)

	var target_squash: Vector2 = Vector2(1.06, 0.94) if is_floating else Vector2.ONE
	if _squash_spring != null and (_squash_scale != target_squash or _squash_spring.get_velocity().length_squared() > 0.0001):
		_squash_scale = _squash_spring.step_2d(delta, target_squash)
		if target_squash == Vector2.ONE and _squash_scale.distance_to(Vector2.ONE) < 0.005 and _squash_spring.get_velocity().length() < 0.06:
			_squash_scale = Vector2.ONE
			_squash_spring.reset_2d(Vector2.ONE)
		_apply_squash_scale()

	if animated_sprite != null and _bank_spring != null:
		var target_tilt: float = 0.0
		if current_state != State.ATTACK and current_state != State.DEATH and current_state != State.WALL_SLIDE and not is_transformed():
			if is_floating:
				target_tilt = clampf(velocity.x / maxf(float_horizontal_speed, 1.0), -1.0, 1.0) * 0.13
			elif is_on_floor() and absf(velocity.x) > 85.0:
				target_tilt = clampf(velocity.x / maxf(move_speed, 1.0), -1.0, 1.0) * 0.065
		var bank_val: float = _bank_spring.step_scalar(delta, target_tilt)
		if absf(target_tilt) < 0.001 and absf(bank_val) < 0.003 and absf(_bank_spring.get_velocity().x) < 0.02:
			bank_val = 0.0
			_bank_spring.reset_scalar(0.0)
		animated_sprite.rotation = bank_val
	_wall_jump_lock_timer = maxf(0.0, _wall_jump_lock_timer - delta)
	var can_buffer_input: bool = _stun_timer <= 0.0 and _knockback_lock_timer <= 0.0 and current_state != State.DEATH
	if _is_action_just_pressed(ACTION_JUMP) and _stun_timer <= 0.0 and _knockback_lock_timer <= 0.0:
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)
	if _is_action_just_pressed(ACTION_ATTACK) and can_buffer_input:
		_attack_buffer_timer = attack_buffer_time
	else:
		_attack_buffer_timer = maxf(0.0, _attack_buffer_timer - delta)
	if _is_action_just_pressed(ACTION_PARRY) and can_buffer_input:
		_parry_buffer_timer = parry_buffer_time
	else:
		_parry_buffer_timer = maxf(0.0, _parry_buffer_timer - delta)
	if _is_action_just_pressed(ACTION_PEBBLE_THROW) and can_buffer_input:
		_pebble_buffer_timer = pebble_buffer_time
	else:
		_pebble_buffer_timer = maxf(0.0, _pebble_buffer_timer - delta)
	if _trans_timer > 0.0:
		_trans_timer = maxf(0.0, _trans_timer - delta)
		if _trans_timer <= 0.0:
			_trans_anim = &""
			if current_state == State.IDLE:
				_play_state_animation(State.IDLE)
	_update_foot_puffs(delta)
	_update_lantern_light(delta)
	_update_safe_position(delta)

	var was_on_floor: bool = is_on_floor()
	if not was_on_floor:
		_last_air_vy = maxf(_last_air_vy, velocity.y)
		var wx: float = _detect_airborne_wall_normal_x()
		if wx != 0.0:
			_last_wall_normal_x = wx
			_wall_coyote_timer = wall_coyote_time
		else:
			_wall_coyote_timer = maxf(0.0, _wall_coyote_timer - delta)
	else:
		if current_state != State.JUMP:
			_coyote_ticks = COYOTE_TICKS
		_wall_coyote_timer = 0.0
		_last_wall_normal_x = 0.0
		_wall_stick_timer = 0.0
		_wall_jump_lock_timer = 0.0

	if current_state != State.DEATH:
		_update_sanity(delta)

	if _ability_controller != null:
		_ability_controller.call(&"step", delta)
	_update_nearby_corpse()

	if _ward_visual != null:
		_ward_visual.set_state(is_parrying and not is_transformed(), get_heal_progress(), facing_direction)
		_ward_visual.tick(delta)

	if current_state != State.DEATH and _stun_timer <= 0.0 and _knockback_lock_timer <= 0.0 and _shapeshift_controller != null:
		if _is_action_just_pressed(ACTION_SHAPESHIFT):
			_shapeshift_controller.call(&"try_toggle_shapeshift")

	if current_state != State.DEATH and _shapeshift_controller != null:
		if bool(_shapeshift_controller.call(&"step_physics", delta)):
			_coyote_ticks = 0
			_cancel_focus_heal()
			return

	if current_state != State.DEATH and _stun_timer > 0.0:
		_cancel_focus_heal()
		var s_traction: float = maxf(floor_traction_scale, 0.01)
		if not is_on_floor():
			velocity += get_gravity() * delta
		else:
			velocity.x = move_toward(velocity.x, 0.0, ground_friction * s_traction * delta)
		move_and_slide()
		if not was_on_floor and not is_on_floor() and _coyote_ticks > 0:
			_coyote_ticks -= 1
		return

	if current_state != State.DEATH and _knockback_lock_timer <= 0.0:
		if _is_action_just_pressed(ACTION_CONSUME):
			var consumed_type: StringName = try_consume_nearby_corpse()
			if consumed_type.is_empty():
				var rm: Node = get_parent()
				if rm != null and rm.has_method(&"try_open_nearby_dialogue"):
					rm.call(&"try_open_nearby_dialogue")
		if _is_action_just_pressed(ACTION_SLOT_1) and _ability_controller != null:
			_ability_controller.call(&"select_slot", 1)
		if _is_action_just_pressed(ACTION_SLOT_2) and _ability_controller != null:
			_ability_controller.call(&"select_slot", 2)
		if _is_action_just_pressed(ACTION_ABILITY_CAST) and _ability_controller != null:
			_ability_controller.call(&"try_cast_selected")
		if _parry_buffer_timer > 0.0 and _parry_cooldown_timer <= 0.0 and not is_parrying:
			_parry_buffer_timer = 0.0
			_try_start_parry()
		if _pebble_buffer_timer > 0.0 and _pebble_cooldown_timer <= 0.0:
			_pebble_buffer_timer = 0.0
			_try_throw_pebble()
		_update_focus_heal(delta)
	else:
		_cancel_focus_heal()

	match current_state:
		State.IDLE:
			_state_idle(delta)
		State.RUN:
			_state_run(delta)
		State.JUMP:
			_state_jump(delta)
		State.FALL:
			_state_fall(delta)
		State.WALL_SLIDE:
			_state_wall_slide(delta)
		State.ATTACK:
			_state_attack(delta)
		State.DEATH:
			_state_death(delta)

	if current_state == State.JUMP and velocity.y < 0.0 and not is_transformed():
		_try_ceiling_corner_correction(delta)

	move_and_slide()

	if not was_on_floor and not is_on_floor() and _coyote_ticks > 0:
		_coyote_ticks -= 1


func transition_to(next_state: State) -> void:
	if next_state == current_state or current_state == State.DEATH:
		return

	var previous_state: State = current_state
	_exit_state(previous_state)
	current_state = next_state
	state_elapsed = 0.0
	_enter_state(next_state)
	state_changed.emit(previous_state, next_state)


func get_coyote_ticks() -> int:
	return _coyote_ticks


func is_cloak_floating() -> bool:
	return is_floating


func get_float_blend() -> float:
	return _float_blend


func apply_updraft_lift(lift_accel: float, max_up_speed: float, delta: float) -> void:
	if current_state == State.DEATH:
		return
	if is_transformed() and get_active_form() == &"bat":
		velocity.y = maxf(velocity.y - lift_accel * 0.55 * delta, max_up_speed * 1.15)
		return
	if is_transformed():
		return
	velocity.y = maxf(velocity.y - lift_accel * delta, max_up_speed)
	if current_state == State.IDLE or current_state == State.RUN or current_state == State.FALL:
		transition_to(State.JUMP)


func apply_pogo_bounce() -> void:
	if current_state == State.DEATH:
		return
	velocity.y = jump_velocity * 0.85
	_play_jump_sfx()
	if current_state != State.JUMP:
		transition_to(State.JUMP)


func apply_poison(duration: float = -1.0) -> void:
	if current_state == State.DEATH:
		return
	var effective_duration: float = default_poison_duration if duration < 0.0 else duration
	if effective_duration <= 0.0:
		return
	_poison_timer = maxf(_poison_timer, effective_duration)


func apply_snare(duration: float, speed_scale: float = 0.42) -> void:
	if current_state == State.DEATH or duration <= 0.0:
		return
	var clamped_scale: float = clampf(speed_scale, 0.1, 1.0)
	if _snare_timer <= 0.0:
		_snare_speed_scale = clamped_scale
	else:
		_snare_speed_scale = minf(_snare_speed_scale, clamped_scale)
	_snare_timer = maxf(_snare_timer, duration)


func is_snared() -> bool:
	return _snare_timer > 0.0


func restore_sanity(amount: float) -> void:
	if current_state == State.DEATH or amount <= 0.0:
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and bool(gs.get(&"x_dim_active")):
		return
	var updated_sanity: float = clampf(sanity + amount, 0.0, max_sanity)
	if updated_sanity != sanity:
		sanity = updated_sanity
		sanity_changed.emit(sanity, max_sanity)


func set_sanity(value: float) -> void:
	var updated_sanity: float = clampf(value, 0.0, max_sanity)
	sanity = updated_sanity
	if sanity <= 0.0 and current_state != State.DEATH:
		_cancel_focus_heal()
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"set_x_dim_active"):
			gs.call(&"set_x_dim_active", true)
	sanity_changed.emit(sanity, max_sanity)


func get_hearts() -> int:
	return hearts


func set_hearts(value: int) -> void:
	var clamped: int = clampi(value, 0, max_hearts)
	hearts = clamped
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"set_hearts"):
		gs.call(&"set_hearts", hearts)
	hearts_changed.emit(hearts, max_hearts)


func restore_hearts(amount: int) -> void:
	if current_state == State.DEATH or amount <= 0:
		return
	set_hearts(hearts + amount)


func is_in_grace_phase() -> bool:
	return false


func get_grace_time_remaining() -> float:
	return 0.0


func is_in_x_dimension() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and bool(gs.get(&"x_dim_active")):
		return true
	return sanity <= 0.0


func apply_stun(duration: float = -1.0) -> void:
	if current_state == State.DEATH:
		return
	var eff: float = default_stun_duration if duration < 0.0 else duration
	if eff <= 0.0:
		return
	_stun_timer = maxf(_stun_timer, eff)
	_cancel_focus_heal()


func is_stunned() -> bool:
	return _stun_timer > 0.0


func is_healing() -> bool:
	return _is_healing


func get_heal_progress() -> float:
	if not _is_healing or heal_channel_time <= 0.0:
		return 0.0
	return clampf(_heal_channel_timer / heal_channel_time, 0.0, 1.0)


func get_last_safe_position() -> Vector2:
	return last_safe_position


func get_shapeshift_controller() -> Node:
	return _shapeshift_controller


func get_ability_controller() -> Node:
	return _ability_controller


func is_transformed() -> bool:
	return _shapeshift_controller != null and bool(_shapeshift_controller.call(&"is_transformed"))


func get_active_form() -> StringName:
	if _shapeshift_controller == null:
		return &""
	return StringName(_shapeshift_controller.call(&"get_active_form"))


func try_consume_nearby_corpse() -> StringName:
	if current_state == State.DEATH or is_transformed():
		return &""
	var corpse: Node2D = _find_nearby_corpse(92.0)
	if corpse == null or not corpse.has_method(&"consume_corpse"):
		return &""
	var ctype: StringName = StringName(corpse.call(&"consume_corpse"))
	if ctype.is_empty():
		return &""
	var gs: Node = get_node_or_null("/root/GameState")
	var room: Node = get_parent()
	if gs != null and gs.has_method(&"record_consumed_corpse"):
		var res: Dictionary = gs.call(&"record_consumed_corpse", ctype) as Dictionary
		if room != null and room.has_method(&"show_toast"):
			var kind: StringName = StringName(res.get("kind", &""))
			if kind == &"form":
				room.call(&"show_toast", "FORM ASSIMILATED: %s [R]" % String(ctype).to_upper(), 3.0)
			elif kind == &"ability":
				if bool(res.get("unlocked", false)) and int(res.get("count", 0)) == 3:
					var aid: String = String(res.get("id", &"")).replace("_", " ").to_upper()
					room.call(&"show_toast", "ABILITY UNLOCKED: %s [V]" % aid, 3.6)
				else:
					room.call(&"show_toast", "CONSUMED %s (%d/3)" % [String(ctype).to_upper(), int(res.get("count", 0))], 2.4)
	corpse_consumed.emit(ctype)
	_update_nearby_corpse()
	return ctype


func _find_nearby_corpse(max_dist: float) -> Node2D:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var best: Node2D = null
	var best_d: float = max_dist
	for n in tree.get_nodes_in_group(&"consumable_corpse"):
		var c := n as Node2D
		if c == null or not is_instance_valid(c):
			continue
		if c.get_parent() != get_parent():
			continue
		if c.has_method(&"is_corpse") and not bool(c.call(&"is_corpse")):
			continue
		var d: float = global_position.distance_to(c.global_position)
		if d <= best_d:
			best_d = d
			best = c
	return best


func _update_nearby_corpse() -> void:
	var found_type: StringName = &""
	if current_state != State.DEATH and not is_transformed():
		var c: Node2D = _find_nearby_corpse(92.0)
		if c != null:
			found_type = StringName(c.get(&"corpse_type"))
	if found_type != _last_nearby_corpse_type:
		_last_nearby_corpse_type = found_type
		nearby_corpse_changed.emit(found_type)


func set_last_safe_position(pos: Vector2) -> void:
	if not pos.is_finite():
		return
	last_safe_position = pos
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.set(&"last_safe_position", pos)


func get_sanity_ratio() -> float:
	if max_sanity <= 0.0:
		return 0.0
	return clampf(sanity / max_sanity, 0.0, 1.0)


func get_state_animation_name(state: State) -> StringName:
	if STATE_ANIMATIONS.has(state):
		return STATE_ANIMATIONS[state]
	return &"idle"


func get_active_animation() -> StringName:
	if animated_sprite != null:
		return animated_sprite.animation
	if _trans_anim != &"":
		return _trans_anim
	return get_state_animation_name(current_state)


func _build_sprite_frames() -> void:
	if animated_sprite == null:
		return
	if animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation(&"idle"):
		return
	var frames := SpriteFrames.new()
	if frames.has_animation(&"default"):
		frames.remove_animation(&"default")

	for anim_name in ANIM_STRIPS.keys():
		var spec: Array = ANIM_STRIPS[anim_name]
		var tex_path: String = String(spec[0])
		if not ResourceLoader.exists(tex_path):
			continue
		var tex: Texture2D = load(tex_path) as Texture2D
		if tex == null:
			continue
		var count: int = int(spec[1])
		var fps: float = float(spec[2])
		var loop_flag: bool = bool(spec[3])
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, fps)
		frames.set_animation_loop(anim_name, loop_flag)
		for i in range(count):
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(float(i * FRAME_SIZE), 0.0, float(FRAME_SIZE), float(FRAME_SIZE))
			frames.add_frame(anim_name, atlas)

	animated_sprite.sprite_frames = frames
	animated_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _enter_state(state: State) -> void:
	var keep_trans: bool = (
		_trans_timer > 0.0
		and (
			(state == State.IDLE and (_trans_anim == &"run_stop" or _trans_anim == &"land"))
			or (state == State.RUN and (_trans_anim == &"run_start" or _trans_anim == &"land" or _trans_anim == &"turn"))
		)
	)
	if not keep_trans:
		_clear_transition_anim()
		_play_state_animation(state)

	if state == State.JUMP or state == State.WALL_SLIDE or state == State.DEATH:
		_coyote_ticks = 0

	match state:
		State.WALL_SLIDE:
			_wall_stick_timer = 0.0
		State.ATTACK:
			_attack_timer = maxf(attack_duration, 0.0)
			_attack_cooldown_timer = maxf(attack_cooldown, 0.0)
			_trigger_squash(Vector2(1.10, 0.92))
			var slash_dir: Vector2 = _perform_melee_slash()
			melee_attack_triggered.emit(slash_dir)
			shard_attack_triggered.emit(facing_direction)
		State.DEATH:
			velocity.x = 0.0
			died.emit()
		_:
			pass


func _exit_state(state: State) -> void:
	if state == State.ATTACK:
		_attack_timer = 0.0
	elif state == State.RUN:
		_last_step_anim = &""
		_last_step_frame = -1
	elif state == State.FALL:
		is_floating = false


func _play_transition_anim(anim: StringName, dur: float) -> void:
	if animated_sprite == null or animated_sprite.sprite_frames == null:
		return
	if not animated_sprite.sprite_frames.has_animation(anim):
		return
	_trans_anim = anim
	_trans_timer = dur
	animated_sprite.frame = 0
	animated_sprite.play(anim)


func _clear_transition_anim() -> void:
	_trans_anim = &""
	_trans_timer = 0.0


func _play_state_animation(state: State) -> void:
	if animated_sprite == null or animated_sprite.sprite_frames == null:
		return
	var anim_name: StringName = get_state_animation_name(state)
	if animated_sprite.sprite_frames.has_animation(anim_name):
		animated_sprite.play(anim_name)


func grant_cinematic_grace(duration: float = 0.45) -> void:
	_cinematic_grace_timer = maxf(_cinematic_grace_timer, maxf(duration, 0.0))


func _is_cinematic_protected() -> bool:
	if _cinematic_grace_timer > 0.0:
		return true
	var gs: Node = get_node_or_null("/root/GameState")
	return gs != null and bool(gs.get(&"cinematic_active"))


func is_hurt_invulnerable() -> bool:
	return _hurt_invuln_timer > 0.0


func take_heart_damage(heart_damage: int = 1, source_pos: Vector2 = Vector2.INF, stun_duration: float = 0.0, apply_knockback: bool = true) -> void:
	if current_state == State.DEATH or _hurt_invuln_timer > 0.0 or _is_cinematic_protected():
		return
	if is_transformed() and _shapeshift_controller != null:
		_shapeshift_controller.call(&"revert_to_normal", true)
	_cancel_focus_heal()
	if heart_damage > 0:
		set_hearts(hearts - heart_damage)
	_hurt_invuln_timer = hurt_invuln_duration
	_hurt_flash_timer = 0.14
	if hearts <= 0:
		transition_to(State.DEATH)
		return
	if stun_duration > 0.0:
		apply_stun(stun_duration)
	if apply_knockback and source_pos.is_finite():
		var push_dir: float = 1.0 if global_position.x >= source_pos.x else -1.0
		velocity.x = push_dir * hurt_knockback_velocity.x
		velocity.y = minf(velocity.y, hurt_knockback_velocity.y)
		_knockback_lock_timer = knockback_lock_duration
		_wall_jump_lock_timer = 0.0
		_clear_transition_anim()
		if current_state != State.JUMP:
			transition_to(State.JUMP)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if gs.has_method(&"emit_hyperglitch"):
			gs.call(&"emit_hyperglitch", 0.72)
		if gs.has_method(&"emit_combat_impact"):
			gs.call(&"emit_combat_impact", global_position + Vector2(0.0, -36.0), 0.018, 0.014, 0.14, 9.0, 0.0)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -4.0, 0.06)


func apply_poison_hit(duration: float = 3.0) -> void:
	if current_state == State.DEATH or _is_cinematic_protected():
		return
	apply_poison(duration)
	_poison_flash_timer = 0.28
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"eye_wet_blink", -12.0, 0.08)


func on_parry_success(attacker_pos: Vector2 = Vector2.INF) -> void:
	is_parrying = false
	_parry_timer = 0.0
	_parry_cooldown_timer = 0.0
	_hurt_invuln_timer = maxf(_hurt_invuln_timer, 0.35)
	parry_state_changed.emit(false)
	_trigger_squash(Vector2(1.18, 0.88))
	var spark_pos: Vector2 = global_position + Vector2(facing_direction * 30.0, -40.0)
	var parry_dir: Vector2 = Vector2(facing_direction, -0.15).normalized()
	if attacker_pos.is_finite():
		var diff: Vector2 = attacker_pos - spark_pos
		if diff.length_squared() > 4.0:
			parry_dir = diff.normalized()
	if get_parent() != null:
		COMBAT_VFX_SCRIPT.spawn_hit_sparks(get_parent(), spark_pos, &"parry", parry_dir, 1.15)
	parry_deflected.emit(spark_pos, parry_dir, true)
	if is_inside_tree() and get_tree() != null:
		for plate_node: Node in get_tree().get_nodes_in_group(&"resonant_plate"):
			if plate_node != null and is_instance_valid(plate_node) and plate_node.has_method(&"receive_parry_deflection"):
				plate_node.call(&"receive_parry_deflection", spark_pos, parry_dir, true)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"emit_combat_impact"):
		gs.call(&"emit_combat_impact", spark_pos, 0.028, 0.016, 0.18, 12.0, 0.075)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		if ad.has_method(&"play_parry_clang"):
			ad.call(&"play_parry_clang")
		elif ad.has_method(&"play_sfx"):
			ad.call(&"play_sfx", &"gear_tendon_snap", -5.0, 0.04, &"SFX", 1.35)


func apply_melee_recoil(slash_dir: Vector2) -> void:
	if current_state == State.DEATH or _stun_timer > 0.0 or _knockback_lock_timer > 0.0:
		return
	if is_on_floor() and absf(slash_dir.x) > 0.15:
		velocity.x -= slash_dir.x * 85.0


func get_visual_squash_scale() -> Vector2:
	return _squash_scale


func _trigger_squash(target: Vector2) -> void:
	_squash_scale = target
	if _squash_spring != null:
		_squash_spring.reset_2d(target)
	_apply_squash_scale()


func _apply_squash_scale() -> void:
	if animated_sprite != null:
		animated_sprite.scale = Vector2(
			_base_sprite_scale.x * _squash_scale.x,
			_base_sprite_scale.y * _squash_scale.y
		)


func take_heavy_hit(sanity_damage: float, poison_duration: float = 3.0, source_pos: Vector2 = Vector2.INF, heart_damage: int = 1, stun_duration: float = 0.0, apply_knockback: bool = true) -> void:
	if current_state == State.DEATH or _hurt_invuln_timer > 0.0 or _is_cinematic_protected():
		return
	if is_transformed() and _shapeshift_controller != null:
		_shapeshift_controller.call(&"revert_to_normal", true)
	_cancel_focus_heal()
	if sanity_damage > 0.0:
		set_sanity(sanity - sanity_damage)
	if heart_damage > 0:
		set_hearts(hearts - heart_damage)
	if poison_duration > 0.0:
		apply_poison(poison_duration)
	_hurt_invuln_timer = hurt_invuln_duration
	_hurt_flash_timer = 0.14
	if hearts <= 0:
		transition_to(State.DEATH)
		return
	if stun_duration > 0.0:
		apply_stun(stun_duration)
	if apply_knockback and source_pos.is_finite() and current_state != State.DEATH:
		var push_dir: float = 1.0 if global_position.x >= source_pos.x else -1.0
		velocity.x = push_dir * hurt_knockback_velocity.x
		velocity.y = minf(velocity.y, hurt_knockback_velocity.y)
		_knockback_lock_timer = knockback_lock_duration
		_wall_jump_lock_timer = 0.0
		_clear_transition_anim()
		if current_state != State.JUMP:
			transition_to(State.JUMP)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if gs.has_method(&"emit_hyperglitch"):
			gs.call(&"emit_hyperglitch", 0.85)
		if gs.has_method(&"emit_combat_impact"):
			gs.call(&"emit_combat_impact", global_position + Vector2(0.0, -36.0), 0.018, 0.014, 0.16, 9.0, 0.0)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"flesh_impact", -4.0, 0.06)


func _update_lantern_light(delta: float) -> void:
	if lantern_light == null:
		return
	_lantern_phase += delta * 5.2
	var float_lift_y: float = -7.0 * _float_blend
	var target_pos: Vector2 = Vector2(
		-26.0 * facing_direction - clampf(velocity.x * 0.028, -12.0, 12.0),
		-44.0 + float_lift_y - clampf(velocity.y * 0.014, -9.0, 9.0)
	)
	if _lantern_spring != null:
		lantern_light.position = _lantern_spring.step_2d(delta, target_pos)
	else:
		var t: float = 1.0 - exp(-12.0 * delta)
		lantern_light.position = lantern_light.position.lerp(target_pos, t)
	var gs: Node = get_node_or_null("/root/GameState")
	var in_xdim: bool = sanity <= 0.0 or (gs != null and bool(gs.get(&"x_dim_active")))
	if in_xdim:
		lantern_light.energy = 0.0
	else:
		var base_energy: float = 0.82 + 0.12 * sin(_lantern_phase) + 0.05 * cos(_lantern_phase * 2.1)
		lantern_light.energy = base_energy * clampf(lantern_energy_scale, 0.0, 2.0)


func _update_foot_puffs(delta: float) -> void:
	if _puff_canvas != null:
		_puff_canvas.tick(delta)


func _spawn_puff(local_pos: Vector2, surface: StringName, count: int, dir_x: float) -> void:
	if _puff_canvas == null:
		return
	var color: Color = SURFACE_PUFF_COLORS.get(surface, Color("#382936")) as Color
	_puff_canvas.spawn(global_position + local_pos, color, count, dir_x)


func _update_sanity(delta: float) -> void:
	if sanity_drain_paused:
		return
	var drain_rate: float = passive_sanity_drain
	if _poison_timer > 0.0:
		drain_rate += poison_sanity_drain

	var updated_sanity: float = clampf(sanity - drain_rate * delta, 0.0, max_sanity)
	if updated_sanity != sanity:
		sanity = updated_sanity
		sanity_changed.emit(sanity, max_sanity)

	if sanity <= 0.0:
		_cancel_focus_heal()
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method(&"set_x_dim_active"):
			gs.call(&"set_x_dim_active", true)


func _update_safe_position(delta: float) -> void:
	if current_state == State.DEATH or _stun_timer > 0.0 or _hurt_invuln_timer > 0.0:
		return
	if not is_on_floor():
		return
	_safe_pos_timer -= delta
	if _safe_pos_timer <= 0.0:
		_safe_pos_timer = safe_position_interval
		set_last_safe_position(global_position)


func _try_start_parry() -> void:
	if _parry_cooldown_timer > 0.0 or is_parrying or current_state == State.DEATH:
		return
	_cancel_focus_heal()
	is_parrying = true
	_parry_timer = parry_duration
	_parry_cooldown_timer = parry_cooldown
	parry_state_changed.emit(true)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"turn_whip", -18.0, 0.04, &"SFX", 1.3)


func _try_throw_pebble() -> Node2D:
	var origin: Vector2 = global_position + Vector2(0.0, melee_center_y)
	var diff: Vector2 = get_global_mouse_position() - origin
	var aim_dir: Vector2 = diff.normalized() if diff.length_squared() > 4.0 else Vector2(facing_direction, -0.12).normalized()
	return throw_pebble_dir(aim_dir)


func throw_pebble_dir(dir: Vector2) -> Node2D:
	if _pebble_cooldown_timer > 0.0 or current_state == State.DEATH:
		return null
	var gs: Node = get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method(&"consume_pebble") or not bool(gs.call(&"consume_pebble")):
		return null
	var room: Node = get_parent()
	if room == null:
		return null
	_cancel_focus_heal()
	_pebble_cooldown_timer = pebble_cooldown
	var n_dir: Vector2 = dir.normalized() if dir.length_squared() > 0.0001 else Vector2(facing_direction, -0.12).normalized()
	if absf(n_dir.x) > 0.15:
		facing_direction = signf(n_dir.x)
		_apply_sprite_facing()
	var pebble: Area2D = PEBBLE_SCRIPT.new() as Area2D
	pebble.set(&"source_player", self)
	pebble.name = &"ThrownPebble"
	room.add_child(pebble)
	pebble.call(&"launch_outgoing", global_position + Vector2(0.0, melee_center_y) + n_dir * 22.0, n_dir, pebble_speed, pebble_damage)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"jump_swish", -18.0, 0.05, &"SFX", 1.45)
	pebble_thrown.emit(pebble)
	return pebble


func _update_focus_heal(delta: float) -> void:
	var can_channel: bool = (
		current_state == State.IDLE
		and is_on_floor()
		and absf(velocity.x) < 15.0
		and absf(_get_move_input()) < 0.01
		and not _in_grace_phase
		and hearts < max_hearts
		and sanity >= heal_cost
		and _is_action_pressed(ACTION_HEAL)
	)
	if not can_channel:
		_cancel_focus_heal()
		return
	_is_healing = true
	_heal_channel_timer += delta
	heal_progress_changed.emit(get_heal_progress(), true)
	if _heal_channel_timer >= heal_channel_time:
		_heal_channel_timer = 0.0
		_is_healing = false
		set_sanity(sanity - heal_cost)
		restore_hearts(1)
		heal_progress_changed.emit(0.0, false)
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null and ad.has_method(&"play_sfx"):
			ad.call(&"play_sfx", &"shrine_vigil_chime", -14.0, 0.02, &"SFX", 1.25)


func _cancel_focus_heal() -> void:
	if _is_healing or _heal_channel_timer > 0.0:
		_is_healing = false
		_heal_channel_timer = 0.0
		heal_progress_changed.emit(0.0, false)


func _state_idle(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta
		transition_to(State.FALL if velocity.y >= 0.0 else State.JUMP)
		return

	var input_dir: float = 0.0 if _knockback_lock_timer > 0.0 else _get_move_input()
	_update_facing(input_dir)

	if _knockback_lock_timer <= 0.0 and _attack_buffer_timer > 0.0 and _can_attack():
		_attack_buffer_timer = 0.0
		_cancel_focus_heal()
		transition_to(State.ATTACK)
		return

	if _knockback_lock_timer <= 0.0 and _jump_buffer_timer > 0.0:
		_cancel_focus_heal()
		_jump_buffer_timer = 0.0
		_coyote_ticks = 0
		_clear_transition_anim()
		velocity.y = jump_velocity
		_trigger_squash(Vector2(0.88, 1.14))
		_play_jump_sfx()
		transition_to(State.JUMP)
		return

	var traction: float = maxf(floor_traction_scale, 0.01)
	var target_speed: float = _get_effective_move_speed()
	velocity.x = move_toward(velocity.x, 0.0, ground_friction * traction * delta)
	if absf(input_dir) > 0.0:
		var start_run_burst: bool = absf(velocity.x) < 60.0
		if _trans_anim == &"run_stop" or _trans_anim == &"land":
			_clear_transition_anim()
		velocity.x = move_toward(velocity.x, input_dir * target_speed, ground_acceleration * traction * delta)
		transition_to(State.RUN)
		if start_run_burst:
			_play_transition_anim(&"run_start", 0.16)


func _state_run(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta
		transition_to(State.FALL if velocity.y >= 0.0 else State.JUMP)
		return

	var input_dir: float = 0.0 if _knockback_lock_timer > 0.0 else _get_move_input()
	_update_facing(input_dir)

	if _knockback_lock_timer <= 0.0 and _attack_buffer_timer > 0.0 and _can_attack():
		_attack_buffer_timer = 0.0
		_cancel_focus_heal()
		transition_to(State.ATTACK)
		return

	if _knockback_lock_timer <= 0.0 and _jump_buffer_timer > 0.0:
		_cancel_focus_heal()
		_jump_buffer_timer = 0.0
		_coyote_ticks = 0
		_clear_transition_anim()
		velocity.y = jump_velocity
		_trigger_squash(Vector2(0.88, 1.14))
		_play_jump_sfx()
		transition_to(State.JUMP)
		return

	var traction: float = maxf(floor_traction_scale, 0.01)
	var target_speed: float = _get_effective_move_speed()
	if absf(input_dir) > 0.0:
		var is_skid_turn: bool = (velocity.x * input_dir) < -110.0
		if is_skid_turn:
			if _trans_anim != &"turn":
				_play_transition_anim(&"turn", 0.12)
				_play_turn_whip_sfx()
				_spawn_puff(Vector2(-input_dir * 6.0, -2.0), _detect_floor_surface(), 3, -input_dir)
			velocity.x = move_toward(velocity.x, input_dir * target_speed, ground_acceleration * 1.45 * traction * delta)
		else:
			velocity.x = move_toward(velocity.x, input_dir * target_speed, ground_acceleration * traction * delta)
		if animated_sprite != null and animated_sprite.sprite_frames != null and _trans_timer <= 0.0:
			var target_anim: StringName = &"run" if absf(velocity.x) >= move_speed * 0.6 else &"walk"
			if animated_sprite.animation != target_anim and animated_sprite.sprite_frames.has_animation(target_anim):
				animated_sprite.play(target_anim)
		_check_footstep_contact_frame()
	else:
		if absf(velocity.x) > 120.0 and _trans_anim != &"run_stop":
			_play_transition_anim(&"run_stop", 0.18)
			var brake_dir: float = signf(velocity.x)
			_spawn_puff(Vector2(brake_dir * 6.0, -2.0), _detect_floor_surface(), 3, brake_dir)
		velocity.x = move_toward(velocity.x, 0.0, ground_friction * traction * delta)
		if absf(velocity.x) <= 0.01:
			velocity.x = 0.0
			transition_to(State.IDLE)


func _state_jump(delta: float) -> void:
	if _try_wall_jump():
		return

	velocity += get_gravity() * delta

	var input_dir: float = 0.0 if _knockback_lock_timer > 0.0 else _get_move_input()
	_update_facing(input_dir)
	if _knockback_lock_timer <= 0.0 and (_wall_jump_lock_timer <= 0.0 or (input_dir != 0.0 and (input_dir * signf(velocity.x)) > 0.0)):
		velocity.x = move_toward(velocity.x, input_dir * _get_effective_move_speed(), air_acceleration * delta)

	if _is_action_just_released(ACTION_JUMP) and velocity.y < 0.0:
		velocity.y *= 0.5

	if _knockback_lock_timer <= 0.0 and _attack_buffer_timer > 0.0 and _can_attack():
		_attack_buffer_timer = 0.0
		transition_to(State.ATTACK)
		return

	if is_on_floor():
		_on_landed(input_dir)
		return

	if velocity.y >= 0.0:
		transition_to(State.FALL)


func _state_fall(delta: float) -> void:
	if _try_wall_jump():
		return

	if _knockback_lock_timer <= 0.0 and _jump_buffer_timer > 0.0 and _coyote_ticks > 0 and velocity.y >= 0.0 and not is_on_wall_only():
		_cancel_focus_heal()
		is_floating = false
		_jump_buffer_timer = 0.0
		_coyote_ticks = 0
		_clear_transition_anim()
		velocity.y = jump_velocity
		_trigger_squash(Vector2(0.88, 1.14))
		_play_jump_sfx()
		transition_to(State.JUMP)
		return

	var input_dir: float = 0.0 if _knockback_lock_timer > 0.0 else _get_move_input()
	_update_facing(input_dir)

	var wants_float: bool = (
		_knockback_lock_timer <= 0.0
		and _stun_timer <= 0.0
		and _coyote_ticks <= 0
		and velocity.y >= 0.0
		and _is_float_input_held()
	)
	if wants_float:
		if not is_floating:
			is_floating = true
			_on_cloak_float_engaged()
		if velocity.y > float_fall_speed:
			velocity.y = move_toward(velocity.y, float_fall_speed, float_brake_accel * delta)
		else:
			velocity.y = minf(velocity.y + get_gravity().y * 0.28 * delta, float_fall_speed)
		if _wall_jump_lock_timer <= 0.0 or (input_dir != 0.0 and (input_dir * signf(velocity.x)) > 0.0):
			if absf(input_dir) > 0.0:
				var glide_speed: float = float_horizontal_speed * (_snare_speed_scale if _snare_timer > 0.0 else 1.0)
				velocity.x = move_toward(velocity.x, input_dir * glide_speed, float_air_acceleration * delta)
			else:
				# Neutral horizontal input brakes smoothly so the wanderer floats straight down.
				velocity.x = move_toward(velocity.x, 0.0, float_neutral_drag * delta)
	else:
		is_floating = false
		velocity += get_gravity() * delta
		velocity.y = minf(velocity.y, max_fall_speed)
		if _knockback_lock_timer <= 0.0 and (_wall_jump_lock_timer <= 0.0 or (input_dir != 0.0 and (input_dir * signf(velocity.x)) > 0.0)):
			velocity.x = move_toward(velocity.x, input_dir * _get_effective_move_speed(), air_acceleration * delta)

	if _knockback_lock_timer <= 0.0 and _attack_buffer_timer > 0.0 and _can_attack():
		is_floating = false
		_attack_buffer_timer = 0.0
		transition_to(State.ATTACK)
		return

	if is_on_floor():
		is_floating = false
		_on_landed(input_dir)
		return

	if velocity.y > 0.0 and _wall_jump_lock_timer <= 0.0:
		var wall_nx: float = _detect_airborne_wall_normal_x()
		if wall_nx != 0.0 and input_dir != 0.0 and (input_dir * wall_nx) < 0.0:
			is_floating = false
			transition_to(State.WALL_SLIDE)


func _state_wall_slide(delta: float) -> void:
	if is_on_floor():
		_on_landed(_get_move_input())
		return

	if _try_wall_jump():
		return

	var on_wall: bool = is_on_wall_only()
	var wall_normal_x: float = 0.0
	if on_wall:
		wall_normal_x = get_wall_normal().x
	else:
		wall_normal_x = _detect_airborne_wall_normal_x()
		if wall_normal_x == 0.0 or _wall_stick_timer >= wall_stick_grace:
			velocity += get_gravity() * delta
			transition_to(State.FALL)
			return

	var input_dir: float = _get_move_input()

	if _attack_buffer_timer > 0.0 and _can_attack():
		_attack_buffer_timer = 0.0
		facing_direction = 1.0 if wall_normal_x >= 0.0 else -1.0
		_apply_sprite_facing()
		transition_to(State.ATTACK)
		return

	if not on_wall or input_dir == 0.0 or (input_dir * wall_normal_x) > 0.0:
		_wall_stick_timer += delta
		if _wall_stick_timer >= wall_stick_grace:
			velocity += get_gravity() * delta
			transition_to(State.FALL)
			return
	else:
		_wall_stick_timer = 0.0

	if wall_normal_x != 0.0:
		facing_direction = -1.0 if wall_normal_x > 0.0 else 1.0
		_apply_sprite_facing()

	velocity += get_gravity() * delta
	velocity.y = minf(velocity.y, wall_slide_speed)
	velocity.x = -wall_normal_x * 16.0 if (not on_wall and (input_dir * wall_normal_x) < 0.0) else 0.0


func _state_attack(delta: float) -> void:
	var input_dir: float = _get_move_input()
	var target_speed: float = _get_effective_move_speed()
	if not is_on_floor():
		velocity += get_gravity() * delta
		velocity.x = move_toward(velocity.x, input_dir * target_speed, air_acceleration * delta)
	else:
		var traction: float = maxf(floor_traction_scale, 0.01)
		velocity.x = move_toward(velocity.x, input_dir * target_speed * 0.55, ground_friction * 0.65 * traction * delta)

	if _attack_timer <= 0.0:
		if is_on_floor():
			transition_to(State.RUN if absf(input_dir) > 0.0 else State.IDLE)
		elif velocity.y < 0.0:
			transition_to(State.JUMP)
		else:
			transition_to(State.FALL)


func _state_death(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, ground_friction * delta)
	if not is_on_floor():
		velocity += get_gravity() * delta


func _get_effective_move_speed() -> float:
	return move_speed * (_snare_speed_scale if _snare_timer > 0.0 else 1.0)


func _can_attack() -> bool:
	return _attack_cooldown_timer <= 0.0 and current_state != State.DEATH


func _update_facing(input_dir: float) -> void:
	if input_dir > 0.0:
		facing_direction = 1.0
	elif input_dir < 0.0:
		facing_direction = -1.0
	_apply_sprite_facing()


func _apply_sprite_facing() -> void:
	if animated_sprite != null:
		animated_sprite.flip_h = facing_direction < 0.0


func _perform_melee_slash() -> Vector2:
	var origin: Vector2 = global_position + Vector2(0.0, melee_center_y)
	var slash_dir := Vector2(facing_direction, 0.0)
	var use_cursor: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if use_cursor:
		var md: Vector2 = get_global_mouse_position() - origin
		if md.length_squared() > 4.0:
			slash_dir = md.normalized()
	elif not is_on_floor() and _is_action_pressed(ACTION_MOVE_DOWN):
		slash_dir = Vector2.DOWN
	elif _is_action_pressed(ACTION_MOVE_UP):
		slash_dir = Vector2.UP
	else:
		var best_dist_sq: float = 260.0 * 260.0
		var best_dir: Vector2 = Vector2.ZERO
		var room: Node = get_parent()
		if room != null:
			for child in room.get_children():
				if child == self or not (child is Node2D):
					continue
				if not child.has_method(&"take_damage"):
					continue
				if child.has_method(&"is_dead") and bool(child.call(&"is_dead")):
					continue
				if child.has_method(&"is_corpse") and bool(child.call(&"is_corpse")):
					continue
				if child.has_method(&"is_dissolving") and bool(child.call(&"is_dissolving")):
					continue
				var epos: Vector2 = (child as Node2D).global_position + Vector2(0.0, -32.0)
				var delta_v: Vector2 = epos - origin
				var dsq: float = delta_v.length_squared()
				if dsq > 1.0 and dsq <= best_dist_sq:
					best_dist_sq = dsq
					best_dir = delta_v.normalized()
		if best_dir.length_squared() > 0.01:
			slash_dir = best_dir

	if absf(slash_dir.x) > 0.15:
		facing_direction = signf(slash_dir.x)
		_apply_sprite_facing()
	if animated_sprite != null:
		animated_sprite.rotation = 0.0

	var slash := MeleeSlash.new()
	slash.damage = attack_damage
	slash.knockback_speed = attack_knockback
	slash.slash_dir = slash_dir
	slash.source_player = self
	slash.position = Vector2(0.0, melee_center_y) + slash_dir * melee_reach
	add_child(slash)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"melee_slash", -5.0, 0.06)
	return slash_dir


func _try_ceiling_corner_correction(delta: float) -> bool:
	if corner_correction_px <= 0.0 or velocity.y >= 0.0:
		return false
	var up_step := Vector2(0.0, velocity.y * delta)
	if not test_move(global_transform, up_step):
		return false
	var max_px: int = int(ceilf(corner_correction_px))
	var pref_sign: float = signf(velocity.x) if absf(velocity.x) > 5.0 else 0.0
	var candidates: Array[float] = [-1.0, 1.0]
	if pref_sign != 0.0:
		candidates = [pref_sign, -pref_sign]
	for s in range(1, max_px + 1):
		for dir_s: float in candidates:
			var dx: float = dir_s * float(s)
			if not test_move(global_transform, Vector2(dx, 0.0)) and not test_move(global_transform.translated(Vector2(dx, 0.0)), up_step):
				global_position.x += dx
				return true
	return false


func _detect_airborne_wall_normal_x() -> float:
	if is_on_wall_only() and absf(get_wall_normal().x) > 0.1:
		return signf(get_wall_normal().x)
	if not is_on_floor():
		if test_move(global_transform, Vector2(wall_probe_distance, 0.0)):
			return -1.0
		if test_move(global_transform, Vector2(-wall_probe_distance, 0.0)):
			return 1.0
	return 0.0


func _try_wall_jump() -> bool:
	if is_on_floor() or _jump_buffer_timer <= 0.0 or _wall_coyote_timer <= 0.0 or _last_wall_normal_x == 0.0:
		return false
	if current_state == State.JUMP and state_elapsed < 0.05:
		return false
	var jump_dir: float = 1.0 if _last_wall_normal_x > 0.0 else -1.0
	facing_direction = jump_dir
	_apply_sprite_facing()
	velocity = Vector2(jump_dir * wall_jump_velocity.x, wall_jump_velocity.y)
	_jump_buffer_timer = 0.0
	_wall_coyote_timer = 0.0
	_wall_stick_timer = 0.0
	_wall_jump_lock_timer = wall_jump_lock_time
	_clear_transition_anim()
	_trigger_squash(Vector2(0.86, 1.16))
	_play_wall_kick_sfx()
	_spawn_puff(Vector2(-jump_dir * 14.0, -34.0), _detect_floor_surface(), 4, jump_dir)
	if current_state == State.JUMP:
		state_elapsed = 0.0
		if animated_sprite != null:
			animated_sprite.frame = 0
		_play_state_animation(State.JUMP)
	else:
		transition_to(State.JUMP)
	return true


func _on_landed(input_dir: float) -> void:
	var surface: StringName = _detect_floor_surface()
	_play_land_sfx(_last_air_vy, surface)
	if _last_air_vy >= 160.0:
		_trigger_squash(Vector2(1.16, 0.86))
		_play_transition_anim(&"land", 0.10 if absf(input_dir) > 0.0 else 0.14)
		_spawn_puff(Vector2(0.0, -2.0), surface, 5 if _last_air_vy >= 520.0 else 3, 0.0)
	_last_air_vy = 0.0
	transition_to(State.RUN if absf(input_dir) > 0.0 else State.IDLE)


func _check_footstep_contact_frame() -> void:
	if not is_on_floor() or absf(velocity.x) <= 35.0 or animated_sprite == null:
		_last_step_frame = -1
		return
	var cur_anim: StringName = animated_sprite.animation
	if cur_anim == &"walk" or cur_anim == &"run":
		var cur_frame: int = animated_sprite.frame
		if cur_frame == 1 or cur_frame == 4:
			if cur_anim != _last_step_anim or cur_frame != _last_step_frame:
				_last_step_anim = cur_anim
				_last_step_frame = cur_frame
				_emit_footstep()
		else:
			_last_step_frame = -1
	else:
		_last_step_frame = -1


func _emit_footstep() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null:
		return
	var surface: StringName = _detect_floor_surface()
	var speed_ratio: float = clampf(absf(velocity.x) / maxf(move_speed, 1.0), 0.0, 1.0)
	if ad.has_method(&"play_footstep_surface"):
		ad.call(&"play_footstep_surface", surface, speed_ratio)
	elif ad.has_method(&"play_footstep"):
		ad.call(&"play_footstep", surface == &"wet_sludge")
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and StringName(gs.get(&"current_room_id")) == &"P13" and ad.has_method(&"queue_echo_footstep"):
		ad.call(&"queue_echo_footstep", 0.45)
	var ltm: LightTrailManager = LightTrailManager.get_for_node(self)
	if ltm != null:
		ltm.emit_sound_event(global_position, 0.35 + speed_ratio * 0.25, &"footstep")


func _detect_floor_surface() -> StringName:
	if _poison_timer > 0.0:
		return &"wet_sludge"
	for i in range(get_slide_collision_count()):
		var col: KinematicCollision2D = get_slide_collision(i)
		if col == null or col.get_normal().y >= -0.5:
			continue
		var col_obj: Object = col.get_collider()
		if col_obj == null:
			continue
		if col_obj.has_meta(&"surface_type"):
			return StringName(col_obj.get_meta(&"surface_type"))
		if col_obj is Node:
			var col_node: Node = col_obj as Node
			for surface_name: StringName in SURFACE_TYPES:
				if col_node.is_in_group(StringName("surface_" + String(surface_name))):
					return surface_name
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"resolve_room_surface"):
		return StringName(ad.call(&"resolve_room_surface"))
	return &"stone"


func _play_jump_sfx() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_jump"):
		ad.call(&"play_jump")


func _play_wall_kick_sfx() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null:
		return
	if ad.has_method(&"play_wall_kick"):
		ad.call(&"play_wall_kick")
	elif ad.has_method(&"play_jump"):
		ad.call(&"play_jump")


func _play_turn_whip_sfx() -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_turn_whip"):
		ad.call(&"play_turn_whip")


func _play_land_sfx(impact_vy: float, surface: StringName) -> void:
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null:
		return
	if ad.has_method(&"play_land"):
		ad.call(&"play_land", impact_vy, surface)
	elif ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"land_heavy", -15.5, 0.06)


func _on_cloak_float_engaged() -> void:
	_trigger_squash(Vector2(1.10, 0.91))
	_spawn_puff(Vector2(0.0, -8.0), &"tile", 3, 0.0)
	if _float_sfx_cd <= 0.0:
		_float_sfx_cd = 0.35
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null and ad.has_method(&"play_sfx"):
			ad.call(&"play_sfx", &"jump_swish", -19.5, 0.04, &"SFX", 0.78)


func _is_float_input_held() -> bool:
	return Input.is_physical_key_pressed(KEY_SPACE) or _is_action_pressed(ACTION_JUMP)


func _get_move_input() -> float:
	var left: float = 1.0 if _is_action_pressed(ACTION_MOVE_LEFT) else 0.0
	var right: float = 1.0 if _is_action_pressed(ACTION_MOVE_RIGHT) else 0.0
	return right - left


func _is_action_pressed(action: StringName) -> bool:
	if not InputMap.has_action(action):
		return false
	return Input.is_action_pressed(action)


func _is_action_just_pressed(action: StringName) -> bool:
	if not InputMap.has_action(action):
		return false
	return Input.is_action_just_pressed(action)


func _is_action_just_released(action: StringName) -> bool:
	if not InputMap.has_action(action):
		return false
	return Input.is_action_just_released(action)
