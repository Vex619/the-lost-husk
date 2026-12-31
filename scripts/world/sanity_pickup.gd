class_name SanityPickup
extends Area2D
## Rare exploration/gear sanity reward persisted by pickup_id (and optional flag).

@export var pickup_id: String = ""
@export var pickup_flag: StringName = &""
@export var sanity_amount: float = 40.0
@export var required_flag: StringName = &""

var _bob_phase: float = 0.0
var _base_y: float = 0.0

@onready var _visual: Node2D = get_node_or_null("Visual") as Node2D
@onready var _light: PointLight2D = get_node_or_null("Visual/VesselLight") as PointLight2D


func _ready() -> void:
	if _is_already_taken():
		queue_free()
		return

	if _visual != null:
		_base_y = _visual.position.y

	body_entered.connect(_on_body_entered)
	if not required_flag.is_empty() and not GameState.has_flag(required_flag):
		_set_available(false)
		if not GameState.flag_changed.is_connected(_on_flag_changed):
			GameState.flag_changed.connect(_on_flag_changed)
	else:
		_set_available(true)


func _process(delta: float) -> void:
	if not visible or _visual == null:
		return
	if GameState.x_dim_active:
		if _light != null:
			_light.energy = 0.12
		return
	_bob_phase += delta * 2.8
	_visual.position.y = _base_y + sin(_bob_phase) * 4.5
	if _light != null:
		_light.energy = 0.62 + 0.20 * sin(_bob_phase * 1.4)


func _is_already_taken() -> bool:
	if not pickup_id.is_empty() and GameState.is_pickup_taken(pickup_id):
		return true
	if not pickup_flag.is_empty() and GameState.has_flag(pickup_flag):
		return true
	return false


func _set_available(available: bool) -> void:
	visible = available
	monitoring = available


func _on_flag_changed(flag: StringName, value: bool) -> void:
	if flag == required_flag and value:
		_set_available(true)


func _on_body_entered(body: Node2D) -> void:
	if not (body is PlayerFSM):
		return
	if GameState.x_dim_active:
		return
	var player: PlayerFSM = body as PlayerFSM
	if not pickup_id.is_empty():
		GameState.mark_pickup_taken(pickup_id)
	if not pickup_flag.is_empty():
		GameState.set_flag(pickup_flag, true)
	player.restore_sanity(sanity_amount)
	var ad: Node = get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.call(&"play_sfx", &"pickup_vial_clink", -5.0, 0.04)
	queue_free()
