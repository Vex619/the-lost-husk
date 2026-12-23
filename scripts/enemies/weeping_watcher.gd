class_name WeepingWatcher
extends Node2D
## Peripheral dread entity standing motionless in the midground (z_index = -1).
## Deals ZERO damage and grants ZERO sanity. Tracks player with 4-FPS subtle head tilt;
## snaps to unhinged-jaw frame for 0.14s and Bayer-dissolves when approached (< 260px) or attacked.

enum State {
	DORMANT,
	WATCHING,
	JAW_SNAP,
	DISSOLVING,
}

@export var trigger_distance: float = 260.0
@export var snap_duration: float = 0.14
@export var sanity_manifest_threshold: float = 70.0
@export var seed_offset: int = 0
@export var always_manifest: bool = false

var current_state: State = State.WATCHING
var _snap_timer: float = 0.0
var _tilt_accum: float = 0.0
var _manifested_by_seed: bool = false

@onready var _sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
@onready var _stepper: UncannyStepper = get_node_or_null("UncannyStepper") as UncannyStepper
@onready var _sensor: Area2D = get_node_or_null("WatchSensor") as Area2D


func _ready() -> void:
	z_index = -1
	var h: int = absi((seed_offset * 31 + int(position.x) * 7 + int(position.y) * 13)) % 3
	_manifested_by_seed = always_manifest or (h != 0)
	if _stepper != null:
		_stepper.step_fps = 4.0
		_stepper.set_cycle(PackedInt32Array([0, 1, 2]))
	if _sensor != null and not _sensor.area_entered.is_connected(_on_sensor_area_entered):
		_sensor.area_entered.connect(_on_sensor_area_entered)
	_refresh_manifest_state()


func _process(delta: float) -> void:
	if current_state == State.DISSOLVING:
		return

	if current_state == State.JAW_SNAP:
		_snap_timer -= delta
		if _snap_timer <= 0.0:
			current_state = State.DISSOLVING
			var ad: Node = get_node_or_null("/root/AudioDirector")
			if ad != null:
				ad.call(&"play_sfx", &"bayer_dissolve", -7.0, 0.05)
			if _stepper != null:
				_stepper.start_dissolve(true)
			else:
				queue_free()
		return

	_refresh_manifest_state()
	if current_state == State.DORMANT:
		return

	var player: Node2D = _find_player()
	if player == null:
		return

	var diff: Vector2 = player.global_position - global_position
	var dist: float = diff.length()

	# Subtle 4-FPS quantized head-tilt / facing toward player
	_tilt_accum += delta
	if _tilt_accum >= 0.25:
		_tilt_accum = fmod(_tilt_accum, 0.25)
		if _sprite != null:
			_sprite.flip_h = diff.x < 0.0
			var tilt_dir: float = clampf(diff.x / 360.0, -1.0, 1.0)
			_sprite.rotation = tilt_dir * 0.055

	if dist < trigger_distance:
		trigger_vanish()


func take_damage(_amount: float) -> void:
	# Deals 0 damage back and awards 0 sanity; simply snaps jaw and vanishes.
	trigger_vanish()


func trigger_vanish() -> void:
	if current_state == State.JAW_SNAP or current_state == State.DISSOLVING:
		return
	visible = true
	current_state = State.JAW_SNAP
	_snap_timer = snap_duration
	if _sprite != null:
		_sprite.rotation = 0.0
	if _stepper != null:
		_stepper.set_locked_frame(3)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.has_method(&"emit_hyperglitch"):
		gs.call(&"emit_hyperglitch", 0.45)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"trigger_silence", 3.0)


func is_dissolving() -> bool:
	return current_state == State.DISSOLVING or (_stepper != null and _stepper.is_dissolving())


func is_active_manifest() -> bool:
	return current_state != State.DORMANT


func _refresh_manifest_state() -> void:
	var sanity_val: float = _get_sanity()
	var should_show: bool = (sanity_val < sanity_manifest_threshold) or _manifested_by_seed
	if should_show:
		visible = true
		if current_state == State.DORMANT:
			current_state = State.WATCHING
	else:
		visible = false
		current_state = State.DORMANT


func _on_sensor_area_entered(area: Area2D) -> void:
	if current_state == State.DORMANT or area == null:
		return
	var scr: Script = area.get_script() as Script
	if scr == null:
		return
	var gname: StringName = scr.get_global_name()
	if gname == &"ShardProjectile" or gname == &"MeleeSlash":
		trigger_vanish()


func _find_player() -> Node2D:
	var cur: Node = get_parent()
	while cur != null:
		var p: Node2D = cur.get_node_or_null("Player") as Node2D
		if p != null:
			return p
		cur = cur.get_parent()
	return null


func _get_sanity() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return float(gs.get(&"sanity"))
	return 100.0
