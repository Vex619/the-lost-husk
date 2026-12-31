class_name PhantomEnemy
extends CharacterBody2D
## Noclip invisible stalker & shapeshift punishment hunter (5 frames, 112x128, zero gravity).
## Normally invisible during pursuit; Bat Form sonar reveals a faint pulsing translucent
## silhouette. Flashes fully opaque for 3 physics frames when striking at close range.
## Strictly typed GDScript 2.0 with zero coroutines.

enum State {
	PURSUE,
	ATTACK_FLASH,
	STUNNED,
	DEAD,
}

const SONAR_REVEAL_BASE_COLOR: Color = Color(0.55, 0.95, 0.92, 0.42)
const ATTACK_FLASH_MODULATE: Color = Color(1.15, 1.15, 1.2, 1.0)
const ATTACK_TRIGGER_RANGE: float = 74.0
const ATTACK_HIT_RANGE: float = 104.0
const ATTACK_FLASH_DURATION_FRAMES: int = 3
const PROXIMITY_CUE_RANGE: float = 195.0
const PROXIMITY_CUE_COOLDOWN: float = 1.35

@export var max_health: float = 75.0
@export var pursuit_speed: float = 175.0
@export var light_reward: float = 45.0
@export var attack_cooldown: float = 1.6
@export var is_shapeshift_spawned: bool = false

var corpse_type: StringName = &""
var current_state: State = State.PURSUE
var health: float = 75.0

var _attack_cd: float = 0.0
var _prox_cue_cd: float = 0.0
var _audio_cue_count: int = 0
var _flash_frames: int = 0
var _attack_hit_resolved: bool = false
var _sonar_revealed: bool = false
var _sonar_pulse_t: float = 0.0
var _stun_timer: float = 0.0
var _knockback_vel: Vector2 = Vector2.ZERO
var _dead: bool = false
var _player: Node2D = null

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _collider: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	collision_layer = 1
	collision_mask = 0
	health = max_health
	add_to_group(&"phantom_hunter")
	if _sprite != null:
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.hframes = 5
	if _stepper != null:
		_stepper.step_fps = 7.0
		_stepper.jitter_px = 1.6
		_stepper.dissolve_duration = 0.55
		_stepper.set_cycle(PackedInt32Array([0, 1]))
	_apply_visibility()


func _physics_process(delta: float) -> void:
	if _dead:
		return

	_sonar_pulse_t += delta * 6.0
	_attack_cd = maxf(0.0, _attack_cd - delta)
	_prox_cue_cd = maxf(0.0, _prox_cue_cd - delta)

	var player: Node2D = _find_player()

	match current_state:
		State.PURSUE:
			_state_pursue(delta, player)
		State.ATTACK_FLASH:
			_state_attack_flash(player)
		State.STUNNED:
			_state_stunned(delta)
		State.DEAD:
			pass

	if _sprite != null and player != null:
		var dx: float = player.global_position.x - global_position.x
		if absf(dx) > 4.0:
			_sprite.flip_h = dx < 0.0

	if current_state != State.ATTACK_FLASH and _sonar_revealed and _sprite != null:
		var pulse_alpha: float = clampf(0.42 + sin(_sonar_pulse_t) * 0.06, 0.34, 0.50)
		var col := Color(
			SONAR_REVEAL_BASE_COLOR.r,
			SONAR_REVEAL_BASE_COLOR.g,
			SONAR_REVEAL_BASE_COLOR.b,
			pulse_alpha
		)
		_sprite.visible = true
		_sprite.modulate = col
		if _stepper != null:
			_stepper.base_modulate = col

	move_and_slide()


func _state_pursue(delta: float, player: Node2D) -> void:
	_knockback_vel = _knockback_vel.move_toward(Vector2.ZERO, 900.0 * delta)
	if player != null:
		var to_player: Vector2 = player.global_position - global_position
		var dist: float = to_player.length()
		if dist <= ATTACK_TRIGGER_RANGE and _attack_cd <= 0.0:
			trigger_attack_flash_now()
			velocity = _knockback_vel
			return
		if dist <= PROXIMITY_CUE_RANGE and dist > ATTACK_TRIGGER_RANGE and _prox_cue_cd <= 0.0:
			_prox_cue_cd = PROXIMITY_CUE_COOLDOWN
			_play_phantom_cue(&"uncomfortable_beep_pulse", -12.0, 0.68)
		var desired: Vector2 = to_player.normalized() * pursuit_speed if dist > 1.0 else Vector2.ZERO
		velocity = desired + _knockback_vel
	else:
		velocity = _knockback_vel


func _state_attack_flash(player: Node2D) -> void:
	velocity = _knockback_vel
	_knockback_vel = _knockback_vel.move_toward(Vector2.ZERO, 1100.0)

	if _sprite != null:
		_sprite.visible = true
		_sprite.modulate = ATTACK_FLASH_MODULATE
	if _stepper != null:
		_stepper.base_modulate = ATTACK_FLASH_MODULATE

	if _flash_frames == 3:
		_set_locked_frame(2)
	elif _flash_frames == 2:
		_set_locked_frame(3)
		if not _attack_hit_resolved:
			_attack_hit_resolved = true
			_resolve_attack_damage(player)
	else:
		_set_locked_frame(3)

	_flash_frames = maxi(0, _flash_frames - 1)
	if _flash_frames <= 0:
		current_state = State.PURSUE
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1]))
		_apply_visibility()


func _state_stunned(delta: float) -> void:
	_stun_timer -= delta
	_knockback_vel = _knockback_vel.move_toward(Vector2.ZERO, 900.0 * delta)
	velocity = _knockback_vel
	if _stun_timer <= 0.0:
		current_state = State.PURSUE
		if _stepper != null:
			_stepper.set_cycle(PackedInt32Array([0, 1]))
		_apply_visibility()


func trigger_attack_flash_now() -> void:
	if _dead:
		return
	current_state = State.ATTACK_FLASH
	_flash_frames = ATTACK_FLASH_DURATION_FRAMES
	_attack_cd = attack_cooldown
	_attack_hit_resolved = false
	_play_phantom_cue(&"bowed_metal_sting", -7.0, 1.15)
	_set_locked_frame(2)
	if _sprite != null:
		_sprite.visible = true
		_sprite.modulate = ATTACK_FLASH_MODULATE
	if _stepper != null:
		_stepper.base_modulate = ATTACK_FLASH_MODULATE


func set_sonar_revealed(revealed: bool) -> void:
	_sonar_revealed = revealed
	if _dead or _flash_frames > 0:
		return
	_apply_visibility()


func take_damage(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if _stepper != null:
		_stepper.trigger_hit_feedback(4.5, Color(1.35, 0.72, 0.78, 1.0))
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"flesh_impact", -6.0, 0.06)


func apply_knockback(impulse: Vector2) -> void:
	if _dead:
		return
	_knockback_vel = impulse
	velocity = impulse


func apply_stun(duration: float) -> void:
	if _dead or duration <= 0.0:
		return
	_stun_timer = maxf(_stun_timer, duration)
	_flash_frames = 0
	current_state = State.STUNNED
	_apply_visibility()


func is_dead() -> bool:
	return _dead


func is_dissolving() -> bool:
	return _stepper != null and _stepper.is_dissolving()


func is_visible_to_normal_player() -> bool:
	return _flash_frames > 0


func get_flash_frames_remaining() -> int:
	return _flash_frames


func get_audio_cue_count() -> int:
	return _audio_cue_count


func _play_phantom_cue(key: StringName, vol_db: float, pitch: float) -> void:
	_audio_cue_count += 1
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad == null:
		return
	if ad.has_method(&"play_sfx_at"):
		ad.call(&"play_sfx_at", key, global_position, vol_db, 0.04, &"SFX", pitch)
	elif ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", key, vol_db, 0.04, &"SFX", pitch)


func _die() -> void:
	_dead = true
	current_state = State.DEAD
	_flash_frames = 0
	velocity = Vector2.ZERO
	_knockback_vel = Vector2.ZERO
	collision_layer = 0
	collision_mask = 0
	if _collider != null:
		_collider.set_deferred(&"disabled", true)
	if is_in_group(&"phantom_hunter"):
		remove_from_group(&"phantom_hunter")

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if gs.has_method(&"notify_enemy_killed"):
			gs.call(&"notify_enemy_killed", light_reward, &"phantom")
		if gs.has_method(&"notify_phantom_killed"):
			gs.call(&"notify_phantom_killed", is_shapeshift_spawned)
		if gs.has_method(&"emit_combat_impact"):
			gs.call(&"emit_combat_impact", global_position + Vector2(0.0, -48.0), 0.024, 0.012, 0.14, 7.0, 0.045)

	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null and ad.has_method(&"play_sfx"):
		ad.call(&"play_sfx", &"bayer_dissolve", -6.0, 0.06)

	if _sprite != null:
		_sprite.visible = true
		_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_sprite.frame = 4
	if _stepper != null:
		_stepper.base_modulate = Color(1.0, 1.0, 1.0, 1.0)
		_stepper.set_locked_frame(4)
		_stepper.start_dissolve(true)
	else:
		queue_free()


func _resolve_attack_damage(player: Node2D) -> void:
	if player == null or not is_instance_valid(player):
		return
	if global_position.distance_to(player.global_position) > ATTACK_HIT_RANGE:
		return
	if player.has_method(&"is_hurt_invulnerable") and bool(player.call(&"is_hurt_invulnerable")):
		return
	if player.has_method(&"take_heart_damage"):
		player.call(&"take_heart_damage", 1, global_position, 0.0, true)


func _apply_visibility() -> void:
	if _sprite == null:
		return
	if _flash_frames > 0:
		_sprite.visible = true
		_sprite.modulate = ATTACK_FLASH_MODULATE
		if _stepper != null:
			_stepper.base_modulate = ATTACK_FLASH_MODULATE
	elif _sonar_revealed:
		_sprite.visible = true
		_sprite.modulate = SONAR_REVEAL_BASE_COLOR
		if _stepper != null:
			_stepper.base_modulate = SONAR_REVEAL_BASE_COLOR
	else:
		_sprite.visible = false
		_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
		if _stepper != null:
			_stepper.base_modulate = Color(1.0, 1.0, 1.0, 1.0)


func _set_locked_frame(frame_idx: int) -> void:
	if _stepper != null:
		_stepper.set_locked_frame(frame_idx)
	elif _sprite != null:
		_sprite.frame = frame_idx


func _find_player() -> Node2D:
	if _player != null and is_instance_valid(_player):
		return _player
	var parent_node: Node = get_parent()
	if parent_node != null:
		_player = parent_node.get_node_or_null("Player") as Node2D
	if _player == null and is_inside_tree():
		_player = get_tree().get_first_node_in_group(&"player") as Node2D
	return _player
