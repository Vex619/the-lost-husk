class_name PeripheralAnomaly
extends Node2D
## Peripheral pixel anomaly supporting two ambient horror modes:
## - RETRACT_ON_WATCH: idles on frames 0..hframes-2, snaps to frame hframes-1 when player nears.
## - RARE_DART: stays hidden between randomized intervals, darts +dart_distance across screen.

enum Mode { RETRACT_ON_WATCH, RARE_DART }

@export var mode: Mode = Mode.RETRACT_ON_WATCH
@export var texture: Texture2D = null
@export var hframes: int = 4
@export var step_fps: float = 6.0
@export var watch_distance: float = 240.0
@export var dart_distance: float = 180.0
@export var dart_speed: float = 220.0
@export var dart_interval_min: float = 10.0
@export var dart_interval_max: float = 20.0
@export var seed_offset: int = 1

var _sprite: Sprite2D = null
var _player: Node2D = null
var _home_pos: Vector2 = Vector2.ZERO
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _retracted: bool = false
var _darting: bool = false
var _dart_timer: float = 0.0
var _dart_travel: float = 0.0
var _frame_accum: float = 0.0
var _frame_idx: int = 0


func _ready() -> void:
	_home_pos = position
	_rng.seed = seed_offset

	_sprite = Sprite2D.new()
	_sprite.name = &"AnomalySprite"
	_sprite.texture = texture
	_sprite.hframes = maxi(1, hframes)
	_sprite.frame = 0
	_sprite.centered = true
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_sprite)

	_resolve_player()

	if mode == Mode.RARE_DART:
		visible = false
		_darting = false
		_dart_timer = _next_dart_interval()
	else:
		visible = true
		_retracted = false


func _process(delta: float) -> void:
	if _sprite == null:
		return
	var safe_hframes: int = maxi(1, hframes)
	if mode == Mode.RETRACT_ON_WATCH:
		_process_retract(delta, safe_hframes)
	else:
		_process_dart(delta, safe_hframes)


func is_retracted() -> bool:
	return _retracted


func is_darting() -> bool:
	return _darting


func trigger_dart_now() -> void:
	if _sprite == null:
		return
	position = _home_pos
	visible = true
	_darting = true
	_dart_travel = 0.0
	_frame_idx = 0
	_frame_accum = 0.0
	_sprite.frame = 0


func _process_retract(delta: float, safe_hframes: int) -> void:
	if _player == null or not is_instance_valid(_player):
		_resolve_player()
	var dist: float = INF
	if _player != null:
		dist = global_position.distance_to(_player.global_position)
	visible = true
	if dist <= watch_distance:
		_retracted = true
		_frame_idx = safe_hframes - 1
		_sprite.frame = _frame_idx
		return
	_retracted = false
	var idle_count: int = maxi(1, safe_hframes - 1)
	if idle_count <= 1 or step_fps <= 0.0:
		_sprite.frame = 0
		return
	_advance_frame(delta, idle_count)


func _process_dart(delta: float, safe_hframes: int) -> void:
	if not _darting:
		_dart_timer -= delta
		if _dart_timer <= 0.0:
			trigger_dart_now()
		return
	var dist_total: float = absf(dart_distance)
	var dir: float = 1.0 if dart_distance >= 0.0 else -1.0
	var speed: float = maxf(dart_speed, 1.0)
	var step_x: float = minf(speed * delta, maxf(0.0, dist_total - _dart_travel))
	position.x += dir * step_x
	_dart_travel += step_x
	if safe_hframes > 1 and step_fps > 0.0:
		_advance_frame(delta, safe_hframes)
	if _dart_travel >= dist_total:
		_darting = false
		visible = false
		position = _home_pos
		_dart_timer = _next_dart_interval()


func _advance_frame(delta: float, frame_count: int) -> void:
	_frame_accum += delta
	var step_dur: float = 1.0 / step_fps
	if _frame_accum >= step_dur:
		_frame_accum = fmod(_frame_accum, step_dur)
		_frame_idx = (_frame_idx + 1) % frame_count
		_sprite.frame = _frame_idx


func _next_dart_interval() -> float:
	var lo: float = maxf(0.05, minf(dart_interval_min, dart_interval_max))
	var hi: float = maxf(lo, maxf(dart_interval_min, dart_interval_max))
	return _rng.randf_range(lo, hi)


func _resolve_player() -> void:
	var parent_node: Node = get_parent()
	if parent_node != null:
		_player = parent_node.get_node_or_null("Player") as Node2D
