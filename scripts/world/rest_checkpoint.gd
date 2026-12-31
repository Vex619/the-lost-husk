class_name RestCheckpoint
extends Area2D
## P5 Weeping Fungal Shrine: pauses sanity drain, refills sanity to 100.0,
## and binds respawn checkpoint to this room/spawn.

@export_file("*.tscn") var checkpoint_room_path: String = "res://scenes/rooms/ch01/P5.tscn"
@export var checkpoint_spawn: String = "checkpoint"

var _flicker_phase: float = 0.0
var _player_inside: PlayerFSM = null

@onready var _beacon_light: PointLight2D = get_node_or_null("BeaconLight") as PointLight2D
@onready var _prompt_label: Label = get_node_or_null("Prompt") as Label


func _ready() -> void:
	add_to_group(&"light_checkpoint")
	monitoring = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	if _prompt_label != null:
		_prompt_label.z_index = maxi(_prompt_label.z_index, 5)
		_prompt_label.text = ""


func get_beacon_world_pos() -> Vector2:
	if _beacon_light != null:
		return _beacon_light.global_position
	return global_position + Vector2(0.0, -54.0)


func _process(delta: float) -> void:
	_flicker_phase += delta * 4.8
	if _beacon_light != null:
		if GameState.x_dim_active:
			_beacon_light.energy = 1.05 + 0.12 * sin(_flicker_phase * 0.7)
		else:
			_beacon_light.energy = 0.86 + 0.14 * sin(_flicker_phase) + 0.06 * cos(_flicker_phase * 2.7)


func _on_body_entered(body: Node2D) -> void:
	if not (body is PlayerFSM):
		return
	_player_inside = body as PlayerFSM
	_player_inside.sanity_drain_paused = true
	_player_inside.set_last_safe_position(_player_inside.global_position)
	GameState.exit_x_dim_to_normal()
	GameState.rest_at_checkpoint(checkpoint_room_path, checkpoint_spawn)
	_player_inside.set_sanity(GameState.max_sanity)
	_player_inside.set_hearts(GameState.max_hearts)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"shrine_vigil_chime", -5.0, 0.02)
	if _prompt_label != null:
		_prompt_label.text = "WEEPING SHRINE — HEARTS & LIGHT RESTORED"


func _on_body_exited(body: Node2D) -> void:
	if body != _player_inside:
		return
	_player_inside.sanity_drain_paused = false
	_player_inside = null
	GameState.is_resting = false
	if _prompt_label != null:
		_prompt_label.text = ""
