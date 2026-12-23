class_name WatchingEye
extends Node2D
## Uncanny hand-drawn tracking/blinking eye embeddable in masonry cracks,
## peeling frescoes, fungal pods, or framed lab oil paintings.
## 100% delta-driven, zero coroutines.

const SCLERA_TEX: Texture2D = preload("res://assets/art/ch01/eyes/eye_sclera.png")
const PUPIL_TEX: Texture2D = preload("res://assets/art/ch01/eyes/eye_pupil.png")
const LIDS_TEX: Texture2D = preload("res://assets/art/ch01/eyes/eye_lids_sheet.png")

@export var eye_seed: int = 1
@export var track_range: float = 420.0
@export var flinch_radius: float = 110.0
@export var flinch_shut_duration: float = 2.2
@export var track_radius_x: float = 13.0
@export var track_radius_y: float = 6.5
@export var unblinking: bool = false

var _rng := RandomNumberGenerator.new()
var _blink_cooldown: float = 4.5
var _blink_timer: float = 0.0
var _double_blink_pending: bool = false
var _shut_timer: float = 0.0
var _reopen_timer: float = 0.0
var _saccade_timer: float = 0.0
var _saccade_offset: Vector2 = Vector2.ZERO
var _pupil_offset: Vector2 = Vector2.ZERO
var _cached_player: Node2D = null
var _proximity_held: bool = false

@onready var _sclera: Sprite2D = get_node_or_null("Sclera") as Sprite2D
@onready var _pupil: Sprite2D = get_node_or_null("Pupil") as Sprite2D
@onready var _lids: Sprite2D = get_node_or_null("Eyelids") as Sprite2D
@onready var _sensor: Area2D = get_node_or_null("FlinchSensor") as Area2D


func _ready() -> void:
	_rng.seed = int(eye_seed) * 2654435761 + int(global_position.x * 13.0) + int(global_position.y * 7.0) + 19
	_blink_cooldown = _rng.randf_range(3.5, 9.0)
	_ensure_sprites()
	if _sensor != null and not _sensor.area_entered.is_connected(_on_sensor_area_entered):
		_sensor.area_entered.connect(_on_sensor_area_entered)
	_apply_visuals()


func _process(delta: float) -> void:
	var player: Node2D = _find_player()
	var sanity_val: float = _get_sanity()
	var diff_to_player: Vector2 = Vector2.ZERO
	var dist_to_player: float = INF
	if player != null:
		diff_to_player = player.global_position + Vector2(0.0, -40.0) - global_position
		dist_to_player = diff_to_player.length()

	if _shut_timer > 0.0:
		_shut_timer = maxf(0.0, _shut_timer - delta)
		if _shut_timer <= 0.0:
			if player != null and dist_to_player < flinch_radius * 1.35:
				_proximity_held = true
			else:
				_proximity_held = false
				_reopen_timer = 0.38
		_apply_visuals()
		return

	if _proximity_held:
		if player == null or dist_to_player >= flinch_radius * 1.35:
			_proximity_held = false
			_reopen_timer = 0.38
		else:
			_apply_visuals()
			return

	if _reopen_timer > 0.0:
		_reopen_timer = maxf(0.0, _reopen_timer - delta)

	# Proximity flinch when player crowds the eye
	var target_offset: Vector2 = Vector2.ZERO
	if player != null:
		if dist_to_player < flinch_radius:
			trigger_flinch()
			return
		if dist_to_player <= track_range and dist_to_player > 0.001:
			var dir: Vector2 = diff_to_player / dist_to_player
			var weight: float = clampf(dist_to_player / 180.0, 0.25, 1.0)
			target_offset = Vector2(dir.x * track_radius_x * weight, dir.y * track_radius_y * weight)

	# Nervous micro-saccade twitching when sanity < 50.0
	if sanity_val < 50.0:
		_saccade_timer -= delta
		if _saccade_timer <= 0.0:
			_saccade_timer = _rng.randf_range(0.14, 0.55)
			var twitch_scale: float = clampf((50.0 - sanity_val) / 50.0, 0.2, 1.0)
			_saccade_offset = Vector2(
				_rng.randf_range(-2.6, 2.6) * twitch_scale,
				_rng.randf_range(-1.4, 1.4) * twitch_scale
			)
	else:
		_saccade_offset = Vector2.ZERO

	var desired: Vector2 = target_offset + _saccade_offset
	# Clamp strictly inside sclera ellipse
	var norm := Vector2(desired.x / maxf(track_radius_x, 0.01), desired.y / maxf(track_radius_y, 0.01))
	if norm.length() > 1.0:
		norm = norm.normalized()
		desired = Vector2(norm.x * track_radius_x, norm.y * track_radius_y)

	_pupil_offset = _pupil_offset.lerp(desired, clampf(delta * 10.0, 0.0, 1.0))

	# Asynchronous blink timer (3.5s - 9.0s) + eerie double-blink when sanity < 40.0
	if unblinking:
		_blink_timer = 0.0
		_double_blink_pending = false
	elif _blink_timer > 0.0:
		_blink_timer = maxf(0.0, _blink_timer - delta)
		if _blink_timer <= 0.0:
			if _double_blink_pending:
				_double_blink_pending = false
				_blink_cooldown = 0.22
			else:
				_blink_cooldown = _rng.randf_range(3.5, 9.0)
	else:
		_blink_cooldown -= delta
		if _blink_cooldown <= 0.0:
			_blink_timer = 0.22
			if player != null and global_position.distance_to(player.global_position) <= 180.0:
				var ad: Node = get_node_or_null("/root/AudioDirector")
				if ad != null:
					ad.call(&"play_eye_blink")
			if sanity_val < 40.0 and not _double_blink_pending and _rng.randf() < 0.45:
				_double_blink_pending = true

	_apply_visuals()


func trigger_flinch() -> void:
	_shut_timer = flinch_shut_duration
	_reopen_timer = 0.0
	_blink_timer = 0.0
	_double_blink_pending = false
	var player: Node2D = _find_player()
	if player != null and global_position.distance_to(player.global_position) <= 180.0:
		var ad: Node = get_node_or_null("/root/AudioDirector")
		if ad != null:
			ad.call(&"play_eye_blink")
	_apply_visuals()


func is_shut() -> bool:
	return _shut_timer > 0.0 or _proximity_held


func get_pupil_offset() -> Vector2:
	return _pupil_offset


func get_lid_frame() -> int:
	if _lids == null:
		return 0
	return _lids.frame


func _ensure_sprites() -> void:
	if _sclera == null:
		_sclera = Sprite2D.new()
		_sclera.name = &"Sclera"
		_sclera.texture = SCLERA_TEX
		add_child(_sclera)
	if _pupil == null:
		_pupil = Sprite2D.new()
		_pupil.name = &"Pupil"
		_pupil.texture = PUPIL_TEX
		add_child(_pupil)
	if _lids == null:
		_lids = Sprite2D.new()
		_lids.name = &"Eyelids"
		_lids.texture = LIDS_TEX
		_lids.hframes = 3
		add_child(_lids)


func _apply_visuals() -> void:
	var lid_frame: int = 0
	if _shut_timer > 0.0 or _proximity_held:
		lid_frame = 2
	elif _reopen_timer > 0.0:
		lid_frame = 1
	elif _blink_timer > 0.0:
		lid_frame = 2 if (_blink_timer > 0.06 and _blink_timer < 0.16) else 1

	if _lids != null:
		_lids.frame = lid_frame
	if _pupil != null:
		_pupil.visible = (lid_frame < 2)
		_pupil.position = _pupil_offset


func _find_player() -> Node2D:
	if _cached_player != null and is_instance_valid(_cached_player):
		return _cached_player
	var cur: Node = get_parent()
	while cur != null:
		var candidate: Node2D = cur.get_node_or_null("Player") as Node2D
		if candidate != null:
			_cached_player = candidate
			return _cached_player
		cur = cur.get_parent()
	return null


func _get_sanity() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return float(gs.get("sanity"))
	return 100.0


func _on_sensor_area_entered(area: Area2D) -> void:
	if area is ShardProjectile or area is MeleeSlash:
		trigger_flinch()
